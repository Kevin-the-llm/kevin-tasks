// The import from Google Tasks: which lists, how far it is, and what to check.
import 'package:material_ui/material_ui.dart';

import '../data/fake_tasks_api.dart';
import '../data/google_import.dart';
import '../data/tasks_data.dart';
import '../platform/google_access.dart';
import 'check_tasks_screen.dart';
import 'form_rows.dart';
import 'home_call.dart';
import 'list_view.dart';
import 'widgets.dart';

export 'check_tasks_screen.dart' show openCheckTasks;

const googleAccessFailedWords =
    "Google's sign-in didn't work. It needs Google Play services on this phone, and a Kevin "
    'Tasks that is registered with Google.';

/// The demo never asks the real Google.
GoogleAccess googleAccessFor(TasksData data) =>
    data.api is FakeTasksApi ? const DemoGoogleAccess() : googleAccess;

Future<void> openGoogleImport(BuildContext context, TasksData data) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => GoogleImportScreen(data: data, access: googleAccessFor(data)),
  ),
);

class GoogleImportScreen extends StatefulWidget {
  const GoogleImportScreen({super.key, required this.data, required this.access});

  final TasksData data;
  final GoogleAccess access;

  @override
  State<GoogleImportScreen> createState() => _GoogleImportScreenState();
}

class _GoogleImportScreenState extends State<GoogleImportScreen> {
  late final _import = GoogleImport(widget.data, widget.access);
  bool _isBusy = true;

  @override
  void initState() {
    super.initState();
    // Not before the first frame, because it can show a message.
    WidgetsBinding.instance.addPostFrameCallback((_) => _findLists());
  }

  @override
  void dispose() {
    _import.dispose();
    super.dispose();
  }

  /// Runs a part of the import, and says what went wrong. Returns null then.
  Future<T?> _run<T>(Future<T> Function() work) async {
    if (!mounted) return null;
    setState(() => _isBusy = true);
    T? answer;
    try {
      answer = await askHome(context, work);
    } on GoogleAccessFailed {
      if (mounted) showMessage(context, googleAccessFailedWords);
    }
    if (mounted) setState(() => _isBusy = false);
    return answer;
  }

  Future<void> _findLists() async {
    final isAllowed = await _run(_import.findLists);
    // The person said no at Google.
    if (isAllowed == false && mounted) Navigator.of(context).pop();
  }

  Future<void> _bringIn() async {
    await _run(_import.run);
    if (!mounted || !_import.isDone || widget.data.tasksToCheck.isEmpty) return;
    await openCheckTasks(context, widget.data);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import from Google Tasks')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListenableBuilder(
            listenable: _import,
            builder: (context, _) =>
                ListView(padding: const EdgeInsets.all(16), children: _buildStep()),
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildStep() {
    final lists = _import.lists;
    if (_isBusy) return [_buildProgress()];
    if (lists == null) return [_buildButton('Try again', _findLists)];
    if (_import.isDone) return _buildReport();
    if (lists.isEmpty) return const [EmptyWords('There are no lists at Google.')];
    return [
      const EmptyWords('Nothing changes at Google. What came in before is not added twice.'),
      FormCard(rows: [for (final list in lists) _buildChoice(list)]),
      const SizedBox(height: 16),
      _buildButton('Import', _import.chosenIds.isEmpty ? null : _bringIn),
    ];
  }

  Widget _buildChoice(GoogleList list) => CheckboxListTile(
    title: Text(list.title),
    value: _import.chosenIds.contains(list.googleId),
    onChanged: (isChosen) => _import.choose(list, isChosen: isChosen!),
  );

  Widget _buildButton(String label, VoidCallback? onPressed) => Align(
    alignment: Alignment.centerRight,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
      child: Text(label),
    ),
  );

  Widget _buildProgress() {
    final current = _import.current;
    final words = current == null ? 'Asking Google' : 'Bringing in ${current.title}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Text(words),
        LinearProgressIndicator(
          value: current == null ? null : _import.share,
          semanticsLabel: words,
        ),
      ],
    );
  }

  List<Widget> _buildReport() {
    final added = _import.addedCount, known = _import.knownCount;
    return [
      Heading(added == 1 ? '1 task came in' : '$added tasks came in', size: 20),
      if (known > 0) EmptyWords(known == 1 ? '1 was here already.' : '$known were here already.'),
      const SizedBox(height: 16),
      _buildButton('Close', () => Navigator.of(context).pop()),
    ];
  }
}
