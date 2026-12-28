import 'package:material_ui/material_ui.dart';

import '../data/tasks_data.dart';
import 'list_picker.dart';

/// Asks for a time zone. Returns its name, or null when the person goes back.
Future<String?> pickZone(BuildContext context, TasksData data) => pickFromList<String>(
  context,
  label: 'City or time zone',
  load: () async => [
    for (final name in await data.api.zones())
      ListChoice(value: name, title: zoneWords(name), subtitle: name),
  ],
);

/// Like "New York" for America/New_York.
String zoneWords(String timeZone) => timeZone.split('/').last.replaceAll('_', ' ');
