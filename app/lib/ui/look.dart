// The look of Kevin Tasks: Kevin Calendar's cream, ink and Nunito with a green
// accent, so it is obvious which app you are in.
//
// Screens read colours with `context.palette`, so light and dark come from one
// place.
import 'package:material_ui/material_ui.dart';

const tasksFont = 'Nunito';

/// The green of the accent and of the app's icon.
const green = Color(0xFF1D6B58);

@immutable
class TasksPalette extends ThemeExtension<TasksPalette> {
  const TasksPalette({
    required this.bg,
    required this.card,
    required this.ink,
    required this.soft,
    required this.edge,
    required this.accent,
    required this.onAccent,
    required this.tint,
    required this.tintInk,
    required this.dangerInk,
    required this.star,
  });

  static const light = TasksPalette(
    bg: Color(0xFFFFF6EC),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF3B2219),
    soft: Color(0xFF7A5A4C),
    edge: Color(0xFFEAD9C6),
    accent: green,
    onAccent: Color(0xFFFFFFFF),
    tint: Color(0xFFDFF0EA),
    tintInk: Color(0xFF124A3C),
    dangerInk: Color(0xFF8C1D18),
    star: Color(0xFFB45F06),
  );

  static const dark = TasksPalette(
    bg: Color(0xFF1D1613),
    card: Color(0xFF2A211C),
    ink: Color(0xFFF6E9DC),
    soft: Color(0xFFCDB5A6),
    edge: Color(0xFF433329),
    accent: Color(0xFF7FD1BA),
    onAccent: Color(0xFF0C2F26),
    tint: Color(0xFF1C4338),
    tintInk: Color(0xFFC4EBDF),
    dangerInk: Color(0xFFFFB4AB),
    star: Color(0xFFF2B45C),
  );

  /// The page, and what lies on top of it.
  final Color bg, card;

  /// Text, quieter text, and lines.
  final Color ink, soft, edge;

  final Color accent, onAccent;

  /// What is chosen, and the text on it.
  final Color tint, tintInk;

  /// What is late, or can't be undone.
  final Color dangerInk;

  /// A star that is on.
  final Color star;

  @override
  TasksPalette copyWith() => this;

  @override
  TasksPalette lerp(TasksPalette? other, double progress) =>
      other != null && progress >= 0.5 ? other : this;
}

extension TasksLook on BuildContext {
  TasksPalette get palette => Theme.of(this).extension<TasksPalette>()!;
}

/// The edge of a button, which is thick and dark while it has the focus.
WidgetStateProperty<BorderSide?> buttonEdge(TasksPalette palette, [Color? usualColour]) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.focused)) return BorderSide(color: palette.ink, width: 2);
      return usualColour == null ? null : BorderSide(color: usualColour);
    });

ThemeData tasksTheme(Brightness brightness) {
  final palette = brightness == Brightness.dark ? TasksPalette.dark : TasksPalette.light;
  final buttonStyle = ButtonStyle(side: buttonEdge(palette));
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: green,
      brightness: brightness,
      primary: palette.accent,
      onPrimary: palette.onAccent,
      surface: palette.bg,
      onSurface: palette.ink,
      onSurfaceVariant: palette.soft,
      outline: palette.edge,
      error: palette.dangerInk,
    ),
    fontFamily: tasksFont,
    scaffoldBackgroundColor: palette.bg,
    dividerTheme: DividerThemeData(color: palette.edge),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.card,
      surfaceTintColor: Colors.transparent,
    ),
    extensions: [palette],
    appBarTheme: AppBarTheme(
      backgroundColor: palette.bg,
      foregroundColor: palette.ink,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: tasksFont,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: palette.ink,
      ),
    ),
    focusColor: palette.accent.withValues(alpha: 0.35),
    iconButtonTheme: IconButtonThemeData(style: buttonStyle),
    textButtonTheme: TextButtonThemeData(style: buttonStyle),
    filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
    switchTheme: SwitchThemeData(
      thumbColor: _whenOff(palette.soft),
      trackOutlineColor: _whenOff(palette.soft),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(palette.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: palette.edge),
          ),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: palette.ink,
      actionTextColor: brightness == Brightness.dark ? green : TasksPalette.dark.accent,
      contentTextStyle: TextStyle(
        fontFamily: tasksFont,
        color: palette.bg,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// A colour for a switch that is off. The usual one hardly shows on the card.
WidgetStateProperty<Color?> _whenOff(Color colour) => WidgetStateProperty.resolveWith(
  (states) => states.contains(WidgetState.selected) ? null : colour,
);
