// Small pieces that several screens share.
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// Shows a short message at the bottom of the screen.
void showMessage(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message), width: _messageWidth(messenger)));
}

/// As wide as a phone, also on a computer.
double _messageWidth(ScaffoldMessengerState messenger) =>
    min(MediaQuery.sizeOf(messenger.context).width - 24, 560);

/// Says that something was done, with a button that undoes it. Takes the
/// messenger, because the screen that did it may be closed by now.
void showUndo(ScaffoldMessengerState messenger, String message, VoidCallback onUndo) {
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        width: _messageWidth(messenger),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: onUndo),
      ),
    );
}

/// Says what a finished task brought in Habitica. Waits until a message with Undo is
/// gone, because the person may still need that.
void showReward(BuildContext context, String words) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Row(
        spacing: 12,
        children: [
          Icon(Icons.bolt, color: Theme.of(context).snackBarTheme.actionTextColor),
          Expanded(child: Text(words)),
        ],
      ),
      width: _messageWidth(messenger),
      duration: const Duration(seconds: 3),
    ),
  );
}

/// The look of a card. Long lists draw it behind their rows.
BoxDecoration cardDecoration(TasksPalette palette) => BoxDecoration(
  color: palette.card,
  border: Border.all(color: palette.edge),
  borderRadius: BorderRadius.circular(20),
);

/// Something light on the page with an edge around it.
class PaperCard extends StatelessWidget {
  const PaperCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: cardDecoration(context.palette),
    // The rows draw their ink here, above the colour of the card.
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// A title for screen readers too.
class Heading extends StatelessWidget {
  const Heading(this.words, {super.key, this.size = 17, this.colour});

  final String words;
  final double size;
  final Color? colour;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      words,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: colour),
    ),
  );
}

/// A button in the accent's colour with a sign before its words.
class PlainButton extends StatelessWidget {
  const PlainButton({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 22),
    label: Text(label),
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 11),
      alignment: Alignment.centerLeft,
      textStyle: const TextStyle(fontFamily: tasksFont, fontSize: 16, fontWeight: FontWeight.w800),
    ),
  );
}

/// Starts the login of another service, and says under it what that means.
class SignInButton extends StatelessWidget {
  const SignInButton({super.key, required this.label, required this.note, required this.onPressed});

  final String label;
  final String note;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
        child: Text(label),
      ),
      Text(note, style: TextStyle(fontSize: 13, height: 1.4, color: context.palette.soft)),
    ],
  );
}
