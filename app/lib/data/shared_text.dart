// Text that another app shared, as the start of a new task.
import 'models.dart';

/// What the sheet for a new task starts with.
class TaskDraft {
  const TaskDraft({this.title = '', this.notes = '', this.links = const []});

  final String title;
  final String notes;
  final List<TaskLink> links;
}

const _longestTitle = 1024;
const _longestNotes = 8192;
const _longestAddress = 2048;
const _mostLinks = 20;

/// Ends where a sentence goes on after the address.
final _addressPattern = RegExp(r'https?://[^\s<>"]*[^\s<>".,;:!?)\]]', caseSensitive: false);

/// Makes the first line the title and the rest the details. Each web address
/// becomes a link too. [subject] is what some apps send besides, like the title of
/// a page.
TaskDraft readSharedText(String text, {String? subject}) {
  final lines = <String>[];
  for (final line in '${subject ?? ''}\n$text'.split('\n')) {
    if (line.trim().isNotEmpty || lines.isNotEmpty) lines.add(line.trim());
  }
  if (lines.isEmpty) return const TaskDraft();
  final details = lines.skip(1).where((line) => !_isOnlyAddress(line) && line != lines.first);
  return TaskDraft(
    title: _cut(lines.first, _longestTitle),
    notes: _cut(details.join('\n').trim(), _longestNotes),
    links: _findLinks(text),
  );
}

/// The link says it already.
bool _isOnlyAddress(String line) => _addressPattern.matchAsPrefix(line)?.end == line.length;

List<TaskLink> _findLinks(String text) {
  final addresses = <String>{};
  for (final match in _addressPattern.allMatches(text)) {
    final address = match[0]!;
    final hasHost = Uri.tryParse(address)?.host.isNotEmpty ?? false;
    if (hasHost && address.length <= _longestAddress) addresses.add(address);
  }
  return [for (final address in addresses.take(_mostLinks)) TaskLink(url: address, title: '')];
}

/// Shortens [text] without cutting a sign like an emoji in half.
String _cut(String text, int longest) =>
    text.runes.length <= longest ? text : String.fromCharCodes(text.runes.take(longest));
