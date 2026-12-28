import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/tasks_data.dart';
import '../platform/notices.dart';
import 'day_words.dart';
import 'form_rows.dart';
import 'google_import_screen.dart';
import 'home_call.dart';
import 'look.dart';
import 'pickers.dart';
import 'widgets.dart';
import 'zone_picker.dart';

/// What can be set: the reminders, the time zone and the login. It also has the
/// import from Google.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.data, required this.onSignOut});

  final TasksData data;
  final void Function(BuildContext context) onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _SettingsHeading('Reminders'),
              ListenableBuilder(
                listenable: data,
                builder: (context, _) => FormCard(rows: _buildReminderRows(context)),
              ),
              const SizedBox(height: 24),
              const _SettingsHeading('Dates'),
              ListenableBuilder(
                listenable: data,
                builder: (context, _) => FormCard(rows: [_buildZoneRow(context)]),
              ),
              const SizedBox(height: 24),
              const _SettingsHeading('Google Tasks'),
              ListenableBuilder(
                listenable: data,
                builder: (context, _) => FormCard(rows: _buildGoogleRows(context)),
              ),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () => onSignOut(context),
                  child: const Text('Sign out'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildReminderRows(BuildContext context) => [
    const _NoticeRow(),
    FormRow(
      hasMarkSpace: false,
      label: 'Time for deadlines and tasks without a time',
      onTap: () => _pickReminderTime(context),
      trailing: const FormIcon(Icons.chevron_right),
      child: Text(clockWords(context, data.settings.dayReminderTime)),
    ),
    _SwitchRow(
      words: 'Remind of tasks without a time',
      isOn: data.settings.remindsWithoutTime,
      onChanged: (isOn) => _change(context, {'reminds_without_time': isOn}),
    ),
    FormRow(
      hasMarkSpace: false,
      onTap: () => _sendTest(context),
      child: const Text('Send a test notification'),
    ),
  ];

  List<Widget> _buildGoogleRows(BuildContext context) {
    final countToCheck = data.tasksToCheck.length;
    return [
      if (googleAccessFor(data).isOffered)
        FormRow(
          hasMarkSpace: false,
          onTap: () => openGoogleImport(context, data),
          trailing: const FormIcon(Icons.chevron_right),
          child: const Text('Import from Google Tasks'),
        )
      else
        const FormRow(
          hasMarkSpace: false,
          child: Text('To bring in your tasks from Google, open Kevin Tasks on an Android phone.'),
        ),
      if (countToCheck > 0)
        FormRow(
          hasMarkSpace: false,
          onTap: () => openCheckTasks(context, data),
          trailing: const FormIcon(Icons.chevron_right),
          child: Text('Check imported tasks ($countToCheck)'),
        ),
    ];
  }

  Widget _buildZoneRow(BuildContext context) => FormRow(
    hasMarkSpace: false,
    label: 'Time zone',
    onTap: () => _pickZone(context),
    trailing: const FormIcon(Icons.chevron_right),
    child: Text(zoneWords(data.settings.timeZone)),
  );

  Future<void> _change(BuildContext context, Map<String, Object?> fields) =>
      askHome(context, () => data.changeSettings(fields));

  Future<void> _pickReminderTime(BuildContext context) async {
    final time = await pickTime(context, data.settings.dayReminderTime);
    if (time != null && context.mounted) await _change(context, {'day_reminder_time': time});
  }

  Future<void> _pickZone(BuildContext context) async {
    final zone = await pickZone(context, data);
    if (zone != null && context.mounted) await _change(context, {'time_zone': zone});
  }

  Future<void> _sendTest(BuildContext context) async {
    final isSent = await sendTestNotice();
    if (isSent || !context.mounted) return;
    showMessage(context, 'Notifications are off. Turn them on at the top of this page.');
  }
}

/// A small title over a card.
class _SettingsHeading extends StatelessWidget {
  const _SettingsHeading(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Heading(words, size: 15, colour: context.palette.soft),
  );
}

/// A setting that is on or off. The whole row turns it.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.words, required this.isOn, required this.onChanged});

  final String words;
  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: FormRow(
      hasMarkSpace: false,
      onTap: () => onChanged(!isOn),
      trailing: Switch(value: isOn, onChanged: onChanged),
      child: Text(words),
    ),
  );
}

/// Whether reminders may show as notifications on this device.
class _NoticeRow extends StatefulWidget {
  const _NoticeRow();

  @override
  State<_NoticeRow> createState() => _NoticeRowState();
}

class _NoticeRowState extends State<_NoticeRow> {
  /// Null until it is known.
  NoticeState? _state;

  /// Android answers in a window of its own. The answer is there after it.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _read);
    _read();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final state = await readNoticeState();
    if (mounted) setState(() => _state = state);
  }

  Future<void> _ask() async {
    if (_state == NoticeState.blocked && kIsWeb) {
      showMessage(context, "Allow notifications for this page in your browser's settings.");
      return;
    }
    await askForNotices();
    await _read();
  }

  String get _words => switch (_state) {
    NoticeState.on => 'On',
    null => '',
    _ => 'Off',
  };

  @override
  Widget build(BuildContext context) => FormRow(
    hasMarkSpace: false,
    label: kIsWeb ? 'Notifications in this browser' : 'Notifications on this phone',
    onTap: _ask,
    trailing: const FormIcon(Icons.chevron_right),
    child: Text(_words),
  );
}
