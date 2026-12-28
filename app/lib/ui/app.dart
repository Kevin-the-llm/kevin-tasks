import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../data/fake_tasks_api.dart';
import '../data/http_tasks_api.dart';
import '../data/tasks_cache.dart';
import '../data/tasks_data.dart';
import 'look.dart';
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

/// Holds the data as long as somebody is signed in.
class _FirstScreen extends StatefulWidget {
  const _FirstScreen({required this.makeData, required this.onSignOut});

  final TasksData Function() makeData;
  final void Function(BuildContext context) onSignOut;

  @override
  State<_FirstScreen> createState() => _FirstScreenState();
}

class _FirstScreenState extends State<_FirstScreen> {
  late final TasksData _data = widget.makeData();

  @override
  void initState() {
    super.initState();
    _data.start();
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TasksScreen(data: _data, onSignOut: widget.onSignOut);
}
