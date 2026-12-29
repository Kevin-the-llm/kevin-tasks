// Bringing in lists from Google Tasks.
import 'package:flutter/foundation.dart';

import '../platform/google_access.dart';
import 'tasks_api.dart';
import 'tasks_data.dart';

/// One of the person's lists at Google.
class GoogleList {
  const GoogleList({required this.googleId, required this.title});

  factory GoogleList.fromJson(Map<String, Object?> json) =>
      GoogleList(googleId: json['google_id'] as String, title: json['title'] as String);

  final String googleId;
  final String title;
}

/// What the import of a list did.
class GoogleImportReport {
  const GoogleImportReport({
    required this.addedCount,
    required this.knownCount,
    required this.toCheck,
  });

  factory GoogleImportReport.fromJson(Map<String, Object?> json) => GoogleImportReport(
    addedCount: json['added_count'] as int,
    knownCount: json['known_count'] as int,
    toCheck: (json['to_check'] as List).cast<String>().toList(),
  );

  final int addedCount;

  /// Those that were here before.
  final int knownCount;

  /// The ids of tasks that may have had a time or a repeat at Google.
  final List<String> toCheck;
}

/// One import. Tells its listeners how far it is.
class GoogleImport extends ChangeNotifier {
  GoogleImport(this.data, this.access);

  final TasksData data;
  final GoogleAccess access;

  /// The lists at Google. Null until Google has answered.
  List<GoogleList>? lists;

  /// The Google ids of the lists that the person wants. All, to begin with.
  final chosenIds = <String>{};

  /// The list that comes in now. Null when none does.
  GoogleList? current;

  /// The lists that are in.
  final _reports = <String, GoogleImportReport>{};

  String _token = '';
  bool _isClosed = false;

  int get addedCount => _sum((report) => report.addedCount);

  int get knownCount => _sum((report) => report.knownCount);

  /// How much of the import is done, from 0 to 1.
  double get share => chosenIds.isEmpty ? 0 : _doneCount() / chosenIds.length;

  bool get isDone => chosenIds.isNotEmpty && _doneCount() == chosenIds.length;

  /// After a break the person can untick a list that is in already.
  int _doneCount() => chosenIds.where(_reports.containsKey).length;

  int _sum(int Function(GoogleImportReport report) count) {
    var total = 0;
    for (final report in _reports.values) {
      total += count(report);
    }
    return total;
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }

  void _notify() {
    if (!_isClosed) notifyListeners();
  }

  void choose(GoogleList list, {required bool isChosen}) {
    if (isChosen) {
      chosenIds.add(list.googleId);
    } else {
      chosenIds.remove(list.googleId);
    }
    _notify();
  }

  /// Asks Google for the lists. Returns false when the person said no there.
  Future<bool> findLists() async {
    final token = await _findToken();
    if (token == null) return false;
    _token = token;
    final found = await _withToken(data.api.googleLists);
    lists = found;
    chosenIds.addAll([for (final list in found) list.googleId]);
    _notify();
    return true;
  }

  /// Brings in the chosen lists, one after another. After an error it can be called
  /// again, and goes on where it stopped.
  Future<void> run() async {
    try {
      for (final list in lists!) {
        if (!chosenIds.contains(list.googleId) || _reports.containsKey(list.googleId)) continue;
        current = list;
        _notify();
        final report = await _withToken((token) => data.api.importGoogleList(token, list.googleId));
        _reports[list.googleId] = report;
        await data.addToCheck(report.toCheck);
      }
    } finally {
      current = null;
      // What came in shows also when a later list failed.
      await data.refresh();
      _notify();
    }
  }

  /// Asks Google for a code, and home for the token that it stands for. Null when the
  /// person says no.
  Future<String?> _findToken() async {
    try {
      return await _swapCode(alwaysAsks: false);
    } on TasksRefused catch (refusal) {
      if (refusal.code != 'google_sign_in') rethrow;
      // The phone can hand over a code that was used before.
      return _swapCode(alwaysAsks: true);
    }
  }

  Future<String?> _swapCode({required bool alwaysAsks}) async {
    final code = await access.askForCode(data.googleClientId!, alwaysAsks: alwaysAsks);
    return code == null ? null : data.api.googleAccessToken(code);
  }

  /// Makes a call with the token. One that Google refuses is replaced once, because it
  /// ends after about an hour.
  Future<T> _withToken<T>(Future<T> Function(String token) call) async {
    try {
      return await call(_token);
    } on TasksRefused catch (refusal) {
      if (refusal.code != 'google_sign_in') rethrow;
      final newToken = await _findToken();
      if (newToken == null) rethrow;
      _token = newToken;
      return call(_token);
    }
  }
}
