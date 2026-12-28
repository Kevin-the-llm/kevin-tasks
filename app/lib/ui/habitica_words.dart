// What the app says about Habitica.
import '../data/habitica.dart';
import '../data/habitica_account.dart';

/// The account in one line, for the settings.
String accountWords(Habitica habitica) => switch (habitica.state) {
  HabiticaState.off => 'Not connected',
  HabiticaState.refused => 'Needs a new API token',
  HabiticaState.asks => 'Has a question',
  HabiticaState.on || HabiticaState.unreachable => '${habitica.username}, level ${habitica.level}',
};

String rewardWords(HabiticaReward reward) => [
  if (reward.newLevel != null) 'Level ${reward.newLevel}',
  if (reward.experience > 0) '+${reward.experience} XP',
  if (reward.gold > 0) '+${reward.gold} gold',
  if (reward.lostHealth > 0) '-${reward.lostHealth} health',
].join(', ');

/// How long ago the last sync was.
String lastSyncWords(DateTime? lastSyncAt, DateTime now) {
  if (lastSyncAt == null) return 'Not synced yet';
  final ago = now.difference(lastSyncAt);
  if (ago.inMinutes < 1) return 'Last synced just now';
  if (ago.inHours < 1) return 'Last synced ${countWords(ago.inMinutes, 'minute')} ago';
  if (ago.inDays < 1) return 'Last synced ${countWords(ago.inHours, 'hour')} ago';
  return 'Last synced ${countWords(ago.inDays, 'day')} ago';
}

/// Like "1 task" and "2 tasks".
String countWords(int count, String thing) => count == 1 ? '1 $thing' : '$count ${thing}s';
