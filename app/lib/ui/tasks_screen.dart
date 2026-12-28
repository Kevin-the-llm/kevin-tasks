// The first screen: the lists, and the tasks of the one that is chosen.
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';
import '../platform/reminder_watch.dart';
import 'add_task.dart';
import 'day_words.dart';
import 'habit_form.dart';
import 'habitica_question.dart';
import 'habitica_words.dart';
import 'habits_page.dart';
import 'list_choice.dart';
import 'list_menu.dart';
import 'list_view.dart';
import 'look.dart';
import 'reminder_banner.dart';
import 'settings_screen.dart';
import 'widgets.dart';

/// From this width on, the lists are at the side.
const _wideFrom = 840.0;

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key, required this.data, required this.onSignOut, this.ringer});

  final TasksData data;

  /// The reminders that the page shows itself. Null where Android shows them.
  final PageRinger? ringer;

  /// Asks and signs out. The context is that of the screen with the button.
  final void Function(BuildContext context) onSignOut;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  /// Null until the person chooses.
  Shown? _chosen;

  TasksData get data => widget.data;

  @override
  void initState() {
    super.initState();
    data.addListener(_tellRefusals);
    data.addListener(_tellRewards);
  }

  @override
  void dispose() {
    data.removeListener(_tellRefusals);
    data.removeListener(_tellRewards);
    super.dispose();
  }

  void _tellRefusals() {
    final refusals = data.takeRefusals();
    if (refusals.isNotEmpty) showMessage(context, refusals.toSet().join('\n'));
  }

  void _tellRewards() {
    for (final reward in data.habitica.takeRewards()) {
      // The rewards of fast taps would queue up, and only the last one is news.
      if (_chosen?.isHabits ?? false) ScaffoldMessenger.of(context).clearSnackBars();
      showReward(context, rewardWords(reward));
    }
  }

  void _show(Shown shown) => setState(() => _chosen = shown);

  Future<void> _makeList() async {
    final listId = await askForNewList(context, data);
    if (listId != null) _show(Shown.list(listId));
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(data: data, onSignOut: widget.onSignOut),
      ),
    );
  }

  /// What to show. A phone has no page with every list. A list can be gone, and so
  /// can the Habits, with the account at Habitica.
  Shown _findShown({required bool isWide}) {
    final chosen = _chosen;
    if (chosen != null) {
      if (chosen.isHabits && data.habitica.isConnected) return chosen;
      if (chosen.isStarred || data.findList(chosen.listId) != null) return chosen;
    }
    return isWide ? const Shown.allLists() : Shown.list(data.defaultList!.id);
  }

  void _addTask(Shown shown) {
    final list = data.findList(shown.listId) ?? data.defaultList!;
    openAddTask(context, data, list, isStarred: shown.isStarred);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      if (data.defaultList == null) return _buildWaiting();
      return MediaQuery.sizeOf(context).width >= _wideFrom ? _buildWide() : _buildNarrow();
    },
  );

  Widget _buildWaiting() => Scaffold(
    appBar: AppBar(title: const Text('Kevin Tasks'), actions: [_buildSettingsButton()]),
    body: Column(
      children: [
        _AwayBanner(data: data),
        if (!data.cantReachHome) const Expanded(child: Center(child: CircularProgressIndicator())),
      ],
    ),
  );

  Widget _buildNarrow() {
    final shown = _findShown(isWide: false);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Text('Kevin Tasks', style: TextStyle(fontSize: 24)),
        actions: [_buildSettingsButton()],
      ),
      floatingActionButton: _buildAddButton(shown),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTabs(data: data, shown: shown, onShow: _show, onNewList: _makeList),
          _buildBanners(),
          Expanded(child: _buildPage(shown, hasAddButton: false)),
        ],
      ),
    );
  }

  Widget _buildWide() {
    final shown = _findShown(isWide: true);
    return Scaffold(
      floatingActionButton: shown.isStarred || shown.isHabits ? _buildAddButton(shown) : null,
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 280,
              child: SideLists(data: data, shown: shown, onShow: _show, onNewList: _makeList),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: Row(
                      children: [
                        Expanded(child: Heading(fullDay(data.today), size: 20)),
                        _buildSettingsButton(),
                      ],
                    ),
                  ),
                  _buildBanners(),
                  Expanded(child: _buildPage(shown, hasAddButton: true)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What lies over the page: that home is away, questions, and reminders.
  Widget _buildBanners() {
    final ringer = widget.ringer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AwayBanner(data: data),
        HabiticaBanner(data: data),
        if (ringer != null) ReminderBanner(data: data, ringer: ringer),
      ],
    );
  }

  Widget _buildPage(Shown shown, {required bool hasAddButton}) {
    if (shown.isStarred) return StarredPage(data: data);
    if (shown.isHabits) return HabitsPage(data: data);
    final TaskList? list = data.findList(shown.listId);
    if (list == null) {
      return AllListsPage(data: data, onOpen: (list) => _show(Shown.list(list.id)));
    }
    return ListPage(key: ValueKey(list.id), data: data, list: list, hasAddButton: hasAddButton);
  }

  Widget _buildSettingsButton() => IconButton(
    tooltip: 'Settings',
    icon: const Icon(Icons.settings_outlined),
    onPressed: _openSettings,
  );

  Widget _buildAddButton(Shown shown) => FloatingActionButton(
    tooltip: shown.isHabits ? 'Add a Habit' : 'Add a task',
    backgroundColor: context.palette.accent,
    foregroundColor: context.palette.onAccent,
    onPressed: () => shown.isHabits ? openHabitForm(context, data) : _addTask(shown),
    child: const Icon(Icons.add, size: 28),
  );
}

/// Says that home can't be reached, with what waits until it can.
class _AwayBanner extends StatelessWidget {
  const _AwayBanner({required this.data});

  final TasksData data;

  String get _words {
    final count = data.waitingCount;
    if (count == 0) return "Can't reach home right now.";
    final changes = count == 1 ? '1 change waits' : '$count changes wait';
    return "Can't reach home right now. $changes to be sent.";
  }

  @override
  Widget build(BuildContext context) {
    if (!data.cantReachHome) return const SizedBox.shrink();
    return Container(
      color: context.palette.tint,
      padding: const EdgeInsets.only(left: 20, right: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _words,
              style: TextStyle(color: context.palette.tintInk, fontWeight: FontWeight.w700),
            ),
          ),
          TextButton(onPressed: data.refresh, child: const Text('Try again')),
        ],
      ),
    );
  }
}
