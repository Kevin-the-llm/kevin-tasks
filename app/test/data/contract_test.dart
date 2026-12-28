// The Dart classes against the examples in shared/api/examples, which the
// server's tests check too.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/debug_report.dart';
import 'package:kevintasks/data/habitica.dart';
import 'package:kevintasks/data/habits.dart';
import 'package:kevintasks/data/models.dart';

const _folder = '../shared/api/examples';

/// What the app reads and writes again without a difference.
final _roundTrips = <String, Object? Function(Map<String, Object?>)>{
  'Changes': (json) => Changes.fromJson(json).toJson(),
  'Completed': (json) => CompletedPage.fromJson(json).toJson(),
  'Habit': (json) => Habit.fromJson(json).toJson(),
  'Habits': (json) => {
    'habits': [for (final habit in readList(json['habits'], Habit.fromJson)) habit.toJson()],
  },
  'List': (json) => TaskList.fromJson(json).toJson(),
  'Me': (json) => {'user': Person.fromJson(json['user'] as Map<String, Object?>).toJson()},
  'Settings': (json) => TaskSettings.fromJson(json).toJson(),
  'Task': (json) => Task.fromJson(json).toJson(),
  'Tasks': (json) => {
    'tasks': [for (final task in readList(json['tasks'], Task.fromJson)) task.toJson()],
  },
};

/// What the app reads only a part of, or not at all. http_tasks_api_test.dart reads
/// the first ones.
const _readInPart = {
  'Cleared',
  'Connection',
  'DebugReport',
  'DebugReportList',
  'Done',
  'Error',
  'GoogleImportReport',
  'GoogleLists',
  'Habitica',
  'HabiticaCheck',
  'HabiticaLogin',
  'ServiceTasks',
  'ZoneList',
};

Map<String, Object?> _readExample(String name) =>
    jsonDecode(File('$_folder/$name.json').readAsStringSync()) as Map<String, Object?>;

void main() {
  test('every example is looked at', () {
    final names = {
      for (final file in Directory(_folder).listSync()) file.uri.pathSegments.last.split('.').first,
    };

    expect(names, {..._roundTrips.keys, ..._readInPart});
  });

  for (final MapEntry(key: name, value: readAndWrite) in _roundTrips.entries) {
    test('$name keeps every field of its example', () {
      final example = _readExample(name);

      expect(readAndWrite(example), example);
    });
  }

  test('Connection reads its example', () {
    final connection = Connection.fromJson(_readExample('Connection'));

    expect((connection.tlsGroup, connection.postQuantum), ('X25519MLKEM768', true));
    expect(connection.viaVpn, isTrue);
  });

  test('Habitica reads its example', () {
    final habitica = Habitica.fromJson(_readExample('Habitica'));

    expect((habitica.state, habitica.username, habitica.level), (HabiticaState.on, 'alex', 12));
    expect((habitica.health, habitica.experience, habitica.gold), (46.5, 103.25, 87.4));
    expect(habitica.lastSyncAt, DateTime.utc(2027, 1, 4, 18));
    expect(habitica.notCopied.single.reason, startsWith("Kevin can't"));
  });

  test('HabiticaCheck reads its example', () {
    final check = HabiticaCheck.fromJson(_readExample('HabiticaCheck'));

    expect((check.username, check.todoCount, check.dailyCount), ('alex', 7, 4));
    expect((check.kevinTodoCount, check.kevinDailyCount), (23, 5));
  });

  test('a debug report has what the app sends', () {
    const sent = NewDebugReport(
      isAfterCrash: true,
      appVersion: '1.0.0',
      platform: 'android 15',
      note: '',
      lines: ['started'],
    );

    expect(_readExample('DebugReport').keys, containsAll(sent.toJson().keys));
  });

  test('a new id is a UUID that home takes', () {
    final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

    expect(newId(), matches(uuid));
    expect(newId(), isNot(newId()));
  });
}
