// The person's account at Habitica, as home last described it.
import 'habitica.dart';
import 'habits.dart';
import 'tasks_api.dart';

/// What the person got or lost since the app last looked.
class HabiticaReward {
  const HabiticaReward({this.experience = 0, this.gold = 0, this.newLevel, this.lostHealth = 0});

  /// Compares two looks at the same account.
  factory HabiticaReward.between(Habitica before, Habitica after) {
    final hasNewLevel = (after.level ?? 0) > (before.level ?? 0);
    return HabiticaReward(
      // Experience starts again at 0 with each level.
      experience: hasNewLevel ? 0 : _wholeGain(before.experience, after.experience),
      gold: _wholeGain(before.gold, after.gold),
      newLevel: hasNewLevel ? after.level : null,
      lostHealth: _wholeGain(after.health, before.health),
    );
  }

  /// How much more [after] is, or 0 when it is less.
  static int _wholeGain(double? before, double? after) {
    if (before == null || after == null || after < before) return 0;
    return (after - before).round();
  }

  final int experience, gold;

  /// Null while the level is the same.
  final int? newLevel;
  final int lostHealth;

  bool get isEmpty => experience == 0 && gold == 0 && newLevel == null && lostHealth == 0;
}

class HabiticaAccount {
  HabiticaAccount(this._api, {required this.onChange});

  final TasksApi _api;

  /// Called when something here is different.
  final void Function() onChange;

  /// The Habits of the account. They are forgotten when it changes.
  late final habits = Habits(_api, onChange: onChange);

  Habitica? _habitica;
  final _rewards = <HabiticaReward>[];

  /// Null when home has no Habitica, and before the first answer.
  Habitica? get habitica => _habitica;

  bool get isConnected => _habitica?.isConnected ?? false;

  /// Asks home how it is. Without an answer everything stays as it was.
  Future<void> load() async {
    try {
      _show(await _api.habitica());
    } on SignInAgain {
      // The sign-in screen comes by itself.
    } on NotHome {
      // The page says so already.
    } on TasksRefused catch (refusal) {
      if (refusal.isMissing) _show(null);
    }
  }

  void _show(Habitica? habitica) {
    final before = _habitica;
    _habitica = habitica;
    if (!isConnected || before?.username != habitica?.username) habits.forget();
    if (before != null && habitica != null && before.username == habitica.username) {
      final reward = HabiticaReward.between(before, habitica);
      if (!reward.isEmpty) _rewards.add(reward);
    }
    onChange();
  }

  /// What came in since the last time. Each is given once.
  List<HabiticaReward> takeRewards() {
    final rewards = [..._rewards];
    _rewards.clear();
    return rewards;
  }

  // These throw when home can't be reached, like the settings.

  Future<HabiticaLogin> logIn(HabiticaPassword password) => _api.logInToHabitica(password);

  Future<HabiticaCheck> check(HabiticaLogin login) => _api.checkHabitica(login);

  Future<void> connect(HabiticaLogin login, String newTasksListId) async =>
      _show(await _api.connectHabitica(login, newTasksListId));

  Future<void> changeList(String newTasksListId) async =>
      _show(await _api.changeHabiticaList(newTasksListId));

  Future<void> answerMissing(MissingAnswer answer) async => _show(await _api.answerMissing(answer));

  /// Taps the plus or the minus of a Habit, which changes how the person is doing.
  Future<void> score(Habit habit, {required bool isPlus}) =>
      habits.score(habit, isPlus: isPlus, onScored: _show);

  Future<void> disconnect({required bool deletesThere}) async {
    await _api.disconnectHabitica(deletesThere: deletesThere);
    _show(const Habitica(state: HabiticaState.off));
  }
}
