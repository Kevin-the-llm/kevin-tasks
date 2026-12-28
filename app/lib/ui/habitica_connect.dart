// Connects an account at Habitica: first the login, then what will happen.
import 'package:material_ui/material_ui.dart';

import '../data/habitica.dart';
import '../data/models.dart';
import '../data/tasks_api.dart';
import '../data/tasks_data.dart';
import 'form_rows.dart';
import 'habitica_words.dart';
import 'home_call.dart';
import 'list_view.dart';
import 'look.dart';
import 'widgets.dart';

/// How Habitica writes a user ID and an API token.
final _loginPattern = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

/// Asks how to get into the account, and checks it.
class ConnectForm extends StatefulWidget {
  const ConnectForm({super.key, required this.data});

  final TasksData data;

  @override
  State<ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<ConnectForm> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _userId = TextEditingController();
  final _apiToken = TextEditingController();
  bool _usesToken = false;
  bool _isBusy = false;

  TasksData get data => widget.data;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _userId.dispose();
    _apiToken.dispose();
    super.dispose();
  }

  Future<void> _logIn() async {
    final username = _username.text.trim();
    if (username.isEmpty || _password.text.isEmpty) {
      showMessage(context, 'Type your Habitica username and password.');
      return;
    }
    setState(() => _isBusy = true);
    final password = HabiticaPassword(username: username, password: _password.text);
    final login = await askHome(context, () => _tradePassword(password));
    if (login != null && mounted) {
      _password.clear();
      await _check(login);
    }
    if (mounted) setState(() => _isBusy = false);
  }

  /// A server from before this call answers that there is no such thing.
  Future<HabiticaLogin> _tradePassword(HabiticaPassword password) async {
    try {
      return await data.habitica.logIn(password);
    } on TasksRefused catch (refusal) {
      if (!refusal.isMissing) rethrow;
      throw const TasksRefused(
        'Your Kevin server needs an update for this. Until then, use your API token.',
      );
    }
  }

  /// What was typed, or null when that can't be a login.
  HabiticaLogin? _readLogin() {
    final userId = _userId.text.trim().toLowerCase();
    final apiToken = _apiToken.text.trim().toLowerCase();
    if (!_loginPattern.hasMatch(userId) || !_loginPattern.hasMatch(apiToken)) return null;
    return HabiticaLogin(userId: userId, apiToken: apiToken);
  }

  Future<void> _checkToken() async {
    final login = _readLogin();
    if (login == null) {
      showMessage(context, 'Copy both from Habitica. Each has 36 letters, numbers and dashes.');
      return;
    }
    setState(() => _isBusy = true);
    await _check(login);
    if (mounted) setState(() => _isBusy = false);
  }

  Future<void> _check(HabiticaLogin login) async {
    final check = await askHome(context, () => data.habitica.check(login));
    if (check != null && mounted) await _goOn(login, check);
  }

  /// A new token for the same account changes nothing else, so nothing is asked.
  Future<void> _goOn(HabiticaLogin login, HabiticaCheck check) async {
    final habitica = data.habitica.habitica;
    final listId = habitica?.newTasksListId;
    if (listId != null && habitica?.username == check.username) {
      await askHome(context, () => data.habitica.connect(login, listId));
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HabiticaPreview(data: data, login: login, check: check),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      const Text(
        'Tasks here become To Dos and Dailies in Habitica, and the other way round. Finishing '
        'one in either place gives you its reward.',
      ),
      if (_usesToken) ..._buildTokenFields() else ..._buildPasswordFields(),
      Align(
        child: TextButton(
          onPressed: _isBusy ? null : () => setState(() => _usesToken = !_usesToken),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: Text(_usesToken ? 'Use your password instead' : 'Use an API token instead'),
        ),
      ),
    ],
  );

  List<Widget> _buildPasswordFields() => [
    AutofillGroup(
      // The password belongs to Habitica, so the phone must not save it for Kevin.
      onDisposeAction: AutofillContextAction.cancel,
      child: Column(
        spacing: 14,
        children: [
          _buildField('Username or email', _username, autofillHint: AutofillHints.username),
          _buildField(
            'Password',
            _password,
            isHidden: true,
            autofillHint: AutofillHints.password,
          ),
        ],
      ),
    ),
    SignInButton(
      label: 'Log in with Habitica',
      note:
          'Home sends your password to Habitica once, to get an API token, and does not keep '
          'it. The token gives full access to your Habitica account, and stays at home.',
      onPressed: _isBusy ? null : _logIn,
    ),
    _buildSoftText(
      'Do you sign in to Habitica with Google or Apple? Then you may have no password there, '
      'and an API token works.',
    ),
  ];

  List<Widget> _buildTokenFields() => [
    _buildField('User ID', _userId),
    _buildField('API token', _apiToken, isHidden: true),
    _buildSoftText(
      "Both are in Habitica's settings, under Site Data on the website or API in the app.",
    ),
    Text(
      'The API token gives full access to your Habitica account. It is kept at home, and '
      'this app does not keep it.',
      style: TextStyle(color: context.palette.dangerInk),
    ),
    Align(
      alignment: Alignment.centerRight,
      child: FilledButton(
        onPressed: _isBusy ? null : _checkToken,
        style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
        child: const Text('Check'),
      ),
    ),
  ];

  Widget _buildSoftText(String words) =>
      Text(words, style: TextStyle(fontSize: 14, color: context.palette.soft));

  Widget _buildField(
    String label,
    TextEditingController controller, {
    bool isHidden = false,
    String? autofillHint,
  }) => TextField(
    controller: controller,
    obscureText: isHidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: autofillHint == null ? null : [autofillHint],
    decoration: InputDecoration(labelText: label),
  );
}

/// Says what connecting does, before it does it.
class HabiticaPreview extends StatefulWidget {
  const HabiticaPreview({super.key, required this.data, required this.login, required this.check});

  final TasksData data;
  final HabiticaLogin login;
  final HabiticaCheck check;

  @override
  State<HabiticaPreview> createState() => _HabiticaPreviewState();
}

class _HabiticaPreviewState extends State<HabiticaPreview> {
  late String _listId = widget.data.defaultList!.id;
  bool _isBusy = false;

  HabiticaCheck get check => widget.check;

  Future<void> _connect() async {
    setState(() => _isBusy = true);
    // Another account can be connected already, so only the call says whether it worked.
    final isDone = await askHome(context, () async {
      await widget.data.habitica.connect(widget.login, _listId);
      return true;
    });
    if (!mounted) return;
    setState(() => _isBusy = false);
    if (isDone != null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connect Habitica')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              EmptyWords('This is what happens when you connect ${check.username}.'),
              FormCard(rows: _buildCounts()),
              const SizedBox(height: 14),
              if (check.kevinDailyCount > 0) ...[_buildWarning(), const SizedBox(height: 14)],
              FormCard(
                rows: [
                  NewTasksListRow(
                    lists: widget.data.lists,
                    listId: _listId,
                    onChanged: (listId) => setState(() => _listId = listId),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildEnd(),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildCounts() {
    final listTitles = [
      for (final list in widget.data.lists)
        if (list.isInHabitica) list.title,
    ];
    final toHabitica = check.kevinTodoCount + check.kevinDailyCount;
    final dailies = check.dailyCount == 1 ? '1 Daily' : '${check.dailyCount} Dailies';
    return [
      FormRow(
        icon: Icons.arrow_forward,
        child: _TwoLines(
          '${countWords(toHabitica, 'task')} from here to Habitica',
          'From ${listTitles.join(', ')}',
        ),
      ),
      FormRow(
        icon: Icons.arrow_back,
        child: _TwoLines(
          '${countWords(check.todoCount, 'To Do')} and $dailies from Habitica to here',
          'Habits get a tab here. Rewards and challenges stay in Habitica.',
        ),
      ),
      const FormRow(
        icon: Icons.link,
        child: _TwoLines(
          'Those in both places are joined',
          'When they have the same title, and only one of each',
        ),
      ),
    ];
  }

  Widget _buildWarning() {
    final danger = context.palette.dangerInk;
    final count = check.kevinDailyCount;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.palette.card,
        border: Border.all(color: danger, width: 2),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        spacing: 12,
        children: [
          Icon(Icons.warning_amber, color: danger),
          Expanded(
            child: _TwoLines(
              count == 1
                  ? '1 repeating task becomes a Daily'
                  : '$count repeating tasks become Dailies',
              'From now on, each one you miss costs health in Habitica.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEnd() => OverflowBar(
    alignment: MainAxisAlignment.end,
    spacing: 8,
    children: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      FilledButton(
        onPressed: _isBusy ? null : _connect,
        style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
        child: const Text('Connect'),
      ),
    ],
  );
}

/// Picks the list that tasks made in Habitica go to.
class NewTasksListRow extends StatelessWidget {
  const NewTasksListRow({
    super.key,
    required this.lists,
    required this.listId,
    required this.onChanged,
  });

  final List<TaskList> lists;
  final String? listId;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => FormChoice<String?>(
    hasMarkSpace: false,
    label: 'New tasks from Habitica go to',
    value: listId,
    choices: {for (final list in lists) list.id: list.title},
    onChanged: (listId) => onChanged(listId!),
  );
}

class _TwoLines extends StatelessWidget {
  const _TwoLines(this.first, this.second);

  final String first, second;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(first, style: const TextStyle(fontWeight: FontWeight.w800)),
      Text(second, style: TextStyle(fontSize: 14, color: context.palette.soft)),
    ],
  );
}
