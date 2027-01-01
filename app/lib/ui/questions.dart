// Small questions: some words, and yes or no.
import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// Asks for some words. Returns null when the person goes back.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  int? maxLength,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextQuestion(title: title, text: text, action: action, maxLength: maxLength),
);

class _TextQuestion extends StatefulWidget {
  const _TextQuestion({
    required this.title,
    required this.text,
    required this.action,
    required this.maxLength,
  });

  final String title;

  /// What the field starts with.
  final String text;

  /// The words on the button.
  final String action;
  final int? maxLength;

  @override
  State<_TextQuestion> createState() => _TextQuestionState();
}

class _TextQuestionState extends State<_TextQuestion> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _answer() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: context.palette.bg,
    title: Text(widget.title),
    content: SizedBox(
      width: 320,
      child: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _answer(),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      TextButton(onPressed: _answer, child: Text(widget.action)),
    ],
  );
}

/// Asks a question with two answers. Going back means [no].
Future<bool> askYesOrNo(
  BuildContext context, {
  required String question,
  required String yes,
  required String no,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: context.palette.bg,
      content: Text(question, style: const TextStyle(fontSize: 16)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(no)),
        TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
      ],
    ),
  );
  return answer ?? false;
}
