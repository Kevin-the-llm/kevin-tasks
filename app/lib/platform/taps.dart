// What the person tapped outside the app, like Done on a reminder. Android keeps
// each tap in a sealed file until the app has it, because the app may be closed.
import 'dart:convert';

import '../data/days.dart';
import '../data/tasks_data.dart';
import 'channel.dart';

/// Finishes a task on one of its dates.
class Tap {
  const Tap({required this.id, required this.taskId, required this.date});

  factory Tap.fromJson(Map<String, Object?> json) {
    final date = json['date'] as String?;
    return Tap(
      id: json['id'] as String,
      taskId: json['task_id'] as String,
      date: date == null ? null : readDay(date),
    );
  }

  final String id;
  final String taskId;
  final DateTime? date;
}

/// Puts the waiting taps among the changes that go home. A tap is only forgotten
/// once its change is kept, so none gets lost on the way.
Future<void> takeTaps(TasksData data) async {
  await data.opened;
  final text = await platformChannel.invokeMethod<String>('readTaps');
  if (text == null) return;
  final taps = [
    for (final json in jsonDecode(text) as List) Tap.fromJson(json as Map<String, Object?>),
  ];
  for (final tap in taps) {
    data.completeShownTask(tap.taskId, tap.date);
  }
  await data.savedChanges;
  await platformChannel.invokeMethod<void>('forgetTaps', {
    'ids': [for (final tap in taps) tap.id],
  });
}
