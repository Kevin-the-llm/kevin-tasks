import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../data/fake_tasks_api.dart';
import '../data/http_tasks_api.dart';
import '../data/shared_text.dart';
import '../data/tasks_cache.dart';
import '../data/tasks_data.dart';
import '../platform/channel.dart';
import '../platform/reminder_watch.dart';
import '../platform/taps.dart';
import '../platform/widget_writer.dart';
import 'add_task.dart';
import 'look.dart';
import 'task_details.dart';
import 'tasks_screen.dart';

const appTitle = 'Kevin Tasks';

/// What the sign-in has to know about this app. Kevin's server lists the
/// address of this app's own server under the name in serviceName.
SignInSettings makeSignInSettings(TasksCache cache) => SignInSettings(
  appName: appTitle,
  serviceName: 'tasks',
  prepareFor: cache.openFor,
  countWaitingChanges: () async {
    final changes = await cache.readOutbox();
    return changes.where((change) => !change.isDone).length;
  },
  deleteKept: cache.clear,
);

/// The whole app: its theme, light and dark, and its first screen.
class KevinApp extends StatelessWidget {
  const KevinApp({super.key, required this.signIn, required this.cache, this.now = DateTime.now});

  final KevinSignIn signIn;

  /// What the device keeps of the person who is signed in.
  final TasksCache cache;

  /// The clock. Tests have one that stands still.
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appTitle,
    theme: tasksTheme(Brightness.light),
    darkTheme: tasksTheme(Brightness.dark),
    home: SignInGate(
      signIn: signIn,
      buildApp: (context, session) =>
          _buildFirstScreen(() => TasksData(HttpTasksApi(session), now: now, cache: cache)),
      buildDemo: (context) => _buildFirstScreen(() => TasksData(FakeTasksApi(now: now), now: now)),
    ),
  );

  Widget _buildFirstScreen(TasksData Function() makeData) =>
      _FirstScreen(makeData: makeData, onSignOut: (context) => askToSignOut(context, signIn));
}

/// Holds the data as long as somebody is signed in, and keeps it up to date.
class _FirstScreen extends StatefulWidget {
  const _FirstScreen({required this.makeData, required this.onSignOut});

  final TasksData Function() makeData;
  final void Function(BuildContext context) onSignOut;

  @override
  State<_FirstScreen> createState() => _FirstScreenState();
}

class _FirstScreenState extends State<_FirstScreen> {
  late final TasksData _data = widget.makeData();
  late final AppLifecycleListener _lifecycle;

  /// The demo has nothing to ask home, and must not start anything on the phone.
  late final bool _hasHome = _data.api is! FakeTasksApi;

  /// Reminds inside the app. Null where Android rings, also with the app closed.
  late final PageRinger? _ringer = onAndroid && _hasHome ? null : PageRinger(now: () => _data.now);
  late final ReminderWatch _reminders;

  /// Null where there is no widget.
  WidgetWriter? _widgetWriter;

  /// A browser tab goes on in the background, but a phone saves its battery.
  bool _isVisible = false;

  @override
  void initState() {
    super.initState();
    _isVisible = !onAndroid || _isOnScreen(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(onStateChange: _changeVisibility);
    if (onAndroid && _hasHome) {
      platformChannel.setMethodCallHandler(_answerAndroid);
      _widgetWriter = WidgetWriter(_data);
      unawaited(platformChannel.invokeMethod<void>('startSyncJob'));
    }
    _reminders = ReminderWatch(_data, _ringer ?? const AndroidRinger());
    unawaited(_start());
  }

  Future<void> _start() async {
    if (onAndroid && _hasHome) await takeTaps(_data);
    await _data.start(listens: _isVisible);
  }

  @override
  void dispose() {
    _reminders.stop();
    _widgetWriter?.stop();
    _ringer?.dispose();
    if (onAndroid && _hasHome) platformChannel.setMethodCallHandler(null);
    _lifecycle.dispose();
    _data.dispose();
    super.dispose();
  }

  bool _isOnScreen(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  void _changeVisibility(AppLifecycleState state) {
    final isVisible = !onAndroid || _isOnScreen(state);
    if (isVisible == _isVisible) return;
    _isVisible = isVisible;
    if (isVisible) {
      unawaited(_data.resume());
    } else {
      _data.pause();
    }
  }

  /// What the Android side asks. See Bridge.kt.
  Future<void> _answerAndroid(MethodCall call) async {
    switch (call.method) {
      case 'sync':
        await takeTaps(_data);
        await _data.refresh();
      case 'openTask':
        await _openTask((call.arguments as Map)['task_id'] as String);
      case 'addTask':
        await _addTask((call.arguments as Map).cast<String, String?>());
    }
  }

  /// Opens the task of a reminder that was tapped.
  Future<void> _openTask(String taskId) async {
    await _data.opened;
    final task = _data.findTask(taskId);
    if (task != null && mounted) openTask(context, _data, task);
  }

  /// Opens the sheet for a new task, from the widget or with text that another app
  /// shared. Nothing is saved until the person says so.
  Future<void> _addTask(Map<String, String?> wish) async {
    await _data.opened;
    final listId = wish['list_id'];
    final list = _data.findList(listId) ?? _data.defaultList;
    if (list == null || !mounted) return;
    await openAddTask(
      context,
      _data,
      list,
      isStarred: listId == starredWidgetList,
      draft: readSharedText(wish['text'] ?? '', subject: wish['subject']),
    );
  }

  @override
  Widget build(BuildContext context) =>
      TasksScreen(data: _data, onSignOut: widget.onSignOut, ringer: _ringer);
}
