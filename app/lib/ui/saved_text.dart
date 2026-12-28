import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A text of a task that is typed in place. It is saved when the person leaves it.
class SavedText extends StatefulWidget {
  const SavedText({
    super.key,
    required this.text,
    required this.hint,
    required this.onSave,
    required this.maxLength,
    required this.style,
    this.isTitle = false,
  });

  final String text;
  final String hint;
  final ValueChanged<String> onSave;
  final int maxLength;
  final TextStyle style;

  /// True for a text on one line that can't be empty. It still wraps.
  final bool isTitle;

  @override
  State<SavedText> createState() => _SavedTextState();
}

class _SavedTextState extends State<SavedText> {
  late final _controller = TextEditingController(text: widget.text);
  final _focus = FocusNode();
  late final AppLifecycleListener _lifecycle;

  /// What the field held before the person typed.
  late String _savedText = widget.text;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_saveWhenLeft);
    // The app can be closed for good once it is out of sight.
    _lifecycle = AppLifecycleListener(onHide: _save);
  }

  @override
  void didUpdateWidget(SavedText old) {
    super.didUpdateWidget(old);
    // Another device changed it. What the person typed here stays.
    if (widget.text != old.text && _controller.text == _savedText) _show(widget.text);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _show(String text) {
    _savedText = text;
    _controller.text = text;
  }

  void _saveWhenLeft() {
    if (!_focus.hasFocus) _save();
  }

  void _save() {
    final text = _controller.text.trim();
    if (text == _savedText) return;
    if (text.isEmpty && widget.isTitle) {
      _show(_savedText);
      return;
    }
    _savedText = text;
    widget.onSave(text);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: _focus,
    maxLength: widget.maxLength,
    minLines: 1,
    maxLines: null,
    keyboardType: widget.isTitle ? TextInputType.text : TextInputType.multiline,
    textInputAction: widget.isTitle ? TextInputAction.done : TextInputAction.newline,
    inputFormatters: [if (widget.isTitle) FilteringTextInputFormatter.singleLineFormatter],
    textCapitalization: TextCapitalization.sentences,
    style: widget.style,
    decoration: InputDecoration(
      hintText: widget.hint,
      border: InputBorder.none,
      counterText: '',
      isDense: true,
    ),
  );
}
