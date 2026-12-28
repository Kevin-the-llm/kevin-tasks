import 'package:material_ui/material_ui.dart';

/// What can be set. So far that is only the login.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.onSignOut});

  final void Function(BuildContext context) onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
  );
}
