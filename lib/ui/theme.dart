import 'package:flutter/material.dart';

/// Fetchy's own colours. Blue frames the app, lime marks the one thing to press.
class Tone extends ThemeExtension<Tone> {
  const Tone({
    required this.dark,
    required this.ground,
    required this.panel,
    required this.panel2,
    required this.ink,
    required this.muted,
    required this.line,
    required this.blue,
    required this.dock,
    required this.bad,
    required this.badPanel,
  });

  final bool dark;
  final Color ground;
  final Color panel;
  final Color panel2;
  final Color ink;
  final Color muted;
  final Color line;
  final Color blue;
  final Color dock;
  final Color bad;
  final Color badPanel;

  static const lime = Color(0xffd6ea33);
  static const onLime = Color(0xff1a2300);
  static const hello = Color(0xff1b48c4);
  static const pink = Color(0xffe85a9b);

  static const day = Tone(
    dark: false,
    ground: Color(0xffffffff),
    panel: Color(0xfff3f4f0),
    panel2: Color(0xffe8eae4),
    ink: Color(0xff15171a),
    muted: Color(0xff5f656a),
    line: Color(0xffe2e4de),
    blue: Color(0xff1d4ed8),
    dock: Color(0xff1d4ed8),
    bad: Color(0xffc93325),
    badPanel: Color(0xfffdebe8),
  );
  static const night = Tone(
    dark: true,
    ground: Color(0xff131518),
    panel: Color(0xff1e2125),
    panel2: Color(0xff2a2e33),
    ink: Color(0xfff3f4f1),
    muted: Color(0xffa3a9ae),
    line: Color(0xff2e3237),
    blue: Color(0xff8fb0ff),
    dock: Color(0xff1a3da8),
    bad: Color(0xffff8f80),
    badPanel: Color(0xff3a1f1c),
  );

  static Tone of(BuildContext context) =>
      Theme.of(context).extension<Tone>() ?? day;

  @override
  Tone copyWith() => this;

  @override
  Tone lerp(Tone? other, double t) => t < .5 || other == null ? this : other;
}

ThemeData fetchyTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final tone = dark ? Tone.night : Tone.day;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Tone.day.blue,
        brightness: brightness,
      ).copyWith(
        primary: tone.blue,
        onPrimary: dark ? const Color(0xff0c1f52) : Colors.white,
        primaryContainer: tone.dock,
        onPrimaryContainer: Colors.white,
        secondary: Tone.lime,
        onSecondary: Tone.onLime,
        error: tone.bad,
        errorContainer: tone.badPanel,
        surface: tone.ground,
        onSurface: tone.ink,
        onSurfaceVariant: tone.muted,
        outlineVariant: tone.line,
        surfaceContainerLowest: tone.ground,
        surfaceContainerLow: tone.panel,
        surfaceContainer: tone.panel,
        surfaceContainerHigh: tone.panel,
        surfaceContainerHighest: tone.panel2,
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: tone.ground,
    extensions: [tone],
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: tone.ink,
      displayColor: tone.ink,
    ),
    dividerTheme: DividerThemeData(color: tone.line, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tone.panel,
      hintStyle: TextStyle(color: tone.muted, fontWeight: FontWeight.w400),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: tone.blue, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: tone.blue,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: base.textTheme.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size.square(44)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tone.ground,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: .6),
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 600),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tone.ink,
      actionTextColor: dark ? const Color(0xff1d3fb0) : Tone.lime,
      contentTextStyle: TextStyle(
        color: tone.ground,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: tone.blue,
      linearTrackColor: tone.panel2,
    ),
  );
}
