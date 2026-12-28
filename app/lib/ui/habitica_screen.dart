// The account at Habitica: how the person is doing there, and which lists take part.
import 'package:material_ui/material_ui.dart';

import '../data/habitica.dart';
import '../data/models.dart';
import '../data/tasks_data.dart';
import 'form_rows.dart';
import 'habitica_connect.dart';
import 'habitica_question.dart';
import 'habitica_words.dart';
import 'home_call.dart';
import 'list_view.dart';
import 'look.dart';
import 'questions.dart';
import 'widgets.dart';

export 'habitica_words.dart' show accountWords;

/// A player's health never goes over this.
const _fullHealth = 50;

Future<void> openHabitica(BuildContext context, TasksData data) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HabiticaScreen(data: data)));

class HabiticaScreen extends StatefulWidget {
  const HabiticaScreen({super.key, required this.data});

  final TasksData data;

  @override
  State<HabiticaScreen> createState() => _HabiticaScreenState();
}

class _HabiticaScreenState extends State<HabiticaScreen> {
  /// How long home gets to ask Habitica, before the app looks again.
  static const _syncTime = Duration(seconds: 5);

  bool _isSyncing = false;

  TasksData get data => widget.data;

  @override
  void initState() {
    super.initState();
    // Home doesn't tell when nothing but the moment of the last sync changed.
    WidgetsBinding.instance.addPostFrameCallback((_) => data.habitica.load());
  }

  Future<void> _sync() async {
    setState(() => _isSyncing = true);
    await data.habitica.load();
    await Future<void>.delayed(_syncTime);
    await data.habitica.load();
    if (mounted) setState(() => _isSyncing = false);
  }

  Future<void> _disconnect() async {
    final deletesThere = await showDialog<bool>(
      context: context,
      builder: (_) => const _DisconnectQuestion(),
    );
    if (deletesThere == null || !mounted) return;
    await askHome(context, () => data.habitica.disconnect(deletesThere: deletesThere));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final habitica = data.habitica.habitica;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Habitica'),
          actions: [if (habitica != null && _canSync(habitica)) _buildSyncButton()],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: habitica == null
                    ? const [EmptyWords('Habitica is turned off at home.')]
                    : _buildParts(habitica),
              ),
            ),
          ),
        ),
      );
    },
  );

  bool _canSync(Habitica habitica) =>
      habitica.state == HabiticaState.on || habitica.state == HabiticaState.unreachable;

  Widget _buildSyncButton() {
    if (_isSyncing) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 3, semanticsLabel: 'Syncing'),
        ),
      );
    }
    return IconButton(tooltip: 'Sync now', icon: const Icon(Icons.sync), onPressed: _sync);
  }

  List<Widget> _buildParts(Habitica habitica) {
    if (!habitica.isConnected) return [ConnectForm(data: data)];
    return [
      if (habitica.state == HabiticaState.refused) ...[
        const EmptyWords('Habitica no longer takes the API token. Your tasks here are safe.'),
        ConnectForm(data: data),
        const SizedBox(height: 24),
      ],
      if (habitica.state == HabiticaState.unreachable)
        const EmptyWords("Habitica didn't answer the last time. Kevin tries again by itself."),
      if (habitica.state == HabiticaState.asks) ...[
        PaperCard(child: MissingQuestion(data: data)),
        const SizedBox(height: 24),
      ],
      _PlayerCard(habitica: habitica, now: data.now),
      const SizedBox(height: 24),
      const CardHeading('Lists in Habitica'),
      _ListsCard(data: data, habitica: habitica),
      if (habitica.notCopied.isNotEmpty) ...[
        const SizedBox(height: 24),
        const CardHeading('Only in Habitica'),
        FormCard(rows: [for (final item in habitica.notCopied) _buildNotCopied(item)]),
      ],
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: _disconnect,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: context.palette.dangerInk,
          ),
          child: const Text('Disconnect'),
        ),
      ),
    ];
  }

  Widget _buildNotCopied(NotCopied item) => FormRow(
    hasMarkSpace: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(item.title), FormLabel(item.reason)],
    ),
  );
}

/// How the person is doing.
class _PlayerCard extends StatelessWidget {
  const _PlayerCard({required this.habitica, required this.now});

  final Habitica habitica;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    // Habitica shows a part of a point as a whole one.
    final health = (habitica.health ?? 0).ceil();
    return FormCard(
      rows: [
        FormRow(
          icon: Icons.person_outline,
          label: lastSyncWords(habitica.lastSyncAt, now),
          child: Text('${habitica.username}, level ${habitica.level}'),
        ),
        FormRow(
          icon: Icons.favorite_border,
          label: 'Health',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text('$health of $_fullHealth'),
              ExcludeSemantics(child: LinearProgressIndicator(value: health / _fullHealth)),
            ],
          ),
        ),
        FormRow(
          icon: Icons.bolt,
          label: 'Experience',
          child: Text('${(habitica.experience ?? 0).floor()} XP'),
        ),
        FormRow(
          icon: Icons.paid_outlined,
          label: 'Gold',
          child: Text('${(habitica.gold ?? 0).floor()}'),
        ),
      ],
    );
  }
}

/// Which lists are in Habitica, and which one takes the new tasks from there.
class _ListsCard extends StatelessWidget {
  const _ListsCard({required this.data, required this.habitica});

  final TasksData data;
  final Habitica habitica;

  Future<void> _turn(BuildContext context, TaskList list, bool isOn) async {
    final count = data.openTasks(list.id).length;
    if (!isOn && count > 0) {
      final whatGoes = count == 1 ? 'Its task is' : 'Its $count tasks are';
      final isSure = await askYesOrNo(
        context,
        question:
            'Take "${list.title}" out of Habitica? $whatGoes deleted there. Here everything stays.',
        yes: 'Take it out',
        no: 'Keep it there',
      );
      if (!isSure) return;
    }
    data.putInHabitica(list, isOn: isOn);
  }

  /// The switch of a list. The one for new tasks has to stay on.
  Widget _buildSwitch(BuildContext context, TaskList list) {
    final takesNewTasks = list.id == habitica.newTasksListId;
    final tasks = data.openTasks(list.id);
    final dailyCount = tasks.where(isDaily).length;
    final counts = [
      countWords(tasks.length - dailyCount, 'To Do'),
      if (dailyCount > 0) dailyCount == 1 ? '1 Daily' : '$dailyCount Dailies',
    ].join(', ');
    var note = list.isInHabitica ? counts : 'Only here';
    if (takesNewTasks) note = '$counts. New tasks from Habitica go here.';
    return SwitchRow(
      words: list.title,
      note: note,
      isOn: list.isInHabitica,
      onChanged: takesNewTasks ? null : (isOn) => _turn(context, list, isOn),
    );
  }

  @override
  Widget build(BuildContext context) => FormCard(
    rows: [
      for (final list in data.lists) _buildSwitch(context, list),
      NewTasksListRow(
        lists: data.lists,
        listId: habitica.newTasksListId,
        onChanged: (listId) => askHome(context, () => data.habitica.changeList(listId)),
      ),
    ],
  );
}

/// Asks what becomes of the tasks in Habitica. Its answer is whether they go.
class _DisconnectQuestion extends StatelessWidget {
  const _DisconnectQuestion();

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: context.palette.bg,
    title: const Text('Disconnect Habitica?'),
    content: const Text(
      'All your tasks stay in Kevin. What Kevin made in Habitica can stay there or be deleted.',
    ),
    actionsOverflowButtonSpacing: 4,
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        style: TextButton.styleFrom(foregroundColor: context.palette.dangerInk),
        child: const Text('Delete them there'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Leave them there'),
      ),
    ],
  );
}
