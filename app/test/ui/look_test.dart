import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/ui/look.dart';
import 'package:material_ui/material_ui.dart';

/// The contrast between two colours, as WCAG defines it.
double _contrast(Color first, Color second) {
  final lighter = max(first.computeLuminance(), second.computeLuminance());
  final darker = min(first.computeLuminance(), second.computeLuminance());
  return (lighter + 0.05) / (darker + 0.05);
}

/// What WCAG asks for text of a normal size.
const _lowestContrast = 4.5;

void _expectReadable(TasksPalette palette) {
  final textOnBackground = {
    'ink on the page': (palette.ink, palette.bg),
    'ink on a card': (palette.ink, palette.card),
    'soft on the page': (palette.soft, palette.bg),
    'soft on a card': (palette.soft, palette.card),
    'accent on the page': (palette.accent, palette.bg),
    'text on the accent': (palette.onAccent, palette.accent),
    'text on the tint': (palette.tintInk, palette.tint),
    'danger on the page': (palette.dangerInk, palette.bg),
    'danger on a card': (palette.dangerInk, palette.card),
    'a star on a card': (palette.star, palette.card),
  };
  textOnBackground.forEach((name, colours) {
    final (text, background) = colours;
    expect(_contrast(text, background), greaterThanOrEqualTo(_lowestContrast), reason: name);
  });
}

void main() {
  test('light text is readable', () => _expectReadable(TasksPalette.light));

  test('dark text is readable', () => _expectReadable(TasksPalette.dark));
}
