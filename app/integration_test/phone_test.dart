// Reminders and the widget on a real phone. It leaves two reminders planned and
// tasks for the widget, for what scripts/qa-phone.sh tests after it.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevintasks/data/days.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/android_sealed_box.dart';
import 'package:kevintasks/platform/channel.dart';
import 'package:kevintasks/platform/reminder_watch.dart';
import 'package:kevintasks/platform/taps.dart';
import 'package:kevintasks/platform/widget_writer.dart';

PlannedReminder _makeReminder(String name, Duration wait, {String taskId = '', DateTime? date}) =>
    PlannedReminder(
      key: name,
      at: clockTimeOf(DateTime.now().add(wait)),
      taskId: taskId,
      date: date,
      title: name,
      text: 'Today, in My Tasks',
    );

Future<void> _plan(List<PlannedReminder> reminders) =>
    const AndroidRinger().plan(reminders, {for (final reminder in reminders) reminder.key});

Future<int> _countShown() async =>
    (await platformChannel.invokeMethod<int>('countShownReminders'))!;

/// Waits up to a minute until [isDone].
Future<void> _waitUntil(Future<bool> Function() isDone, String reason) async {
  final deadline = DateTime.now().add(const Duration(minutes: 1));
  while (!await isDone()) {
    if (DateTime.now().isAfter(deadline)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

/// Fills the widget, empties it like a sign-out, and fills it again.
Future<void> _fillWidget(TasksData data) async {
  const box = AndroidSealedBox();
  WidgetWriter(data).stop();
  await _waitUntil(() async => await box.read('widget') != null, 'The widget got nothing');
  await box.clear();
  expect(await box.read('widget'), isNull);
  WidgetWriter(data).stop();
  await _waitUntil(() async => await box.read('widget') != null, 'The widget stayed empty');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a reminder rings, Done finishes its task, and the widget is filled', (tester) async {
    await tester.runAsync(() async {
      final data = TasksData(FakeTasksApi());
      await data.start();
      final task = data.findTask('demo-trip')!;
      await _plan([
        _makeReminder('Now', const Duration(seconds: 3), taskId: task.id, date: task.date),
      ]);
      await _waitUntil(() async => await _countShown() == 1, 'The phone did not ring');

      await platformChannel.invokeMethod<void>('pressDone');
      await _waitUntil(() async {
        await takeTaps(data);
        return data.findTask(task.id)!.isCompleted;
      }, 'Done did not finish the task');
      expect(await _countShown(), 0);
      await _fillWidget(data);
      data.dispose();

      await _plan([
        _makeReminder('After the restart', const Duration(minutes: 3)),
        _makeReminder('In another time zone', const Duration(hours: 3)),
      ]);
    });
  });
}
