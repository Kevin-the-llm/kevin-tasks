import 'package:material_ui/material_ui.dart';

import '../data/tasks_api.dart';
import 'widgets.dart';

/// Makes a call that can't wait until home is back. Returns null and says why when
/// it fails.
Future<T?> askHome<T>(BuildContext context, Future<T> Function() call) async {
  try {
    return await call();
  } on SignInAgain {
    // The sign-in screen comes by itself.
  } on TasksRefused catch (refusal) {
    if (context.mounted) showMessage(context, refusal.message);
  } on NotHome {
    if (context.mounted) showMessage(context, "Can't reach home right now. Try again in a moment.");
  }
  return null;
}
