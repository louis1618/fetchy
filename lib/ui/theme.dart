import 'package:flutter/material.dart';

/// Quiet greys for everything, and the logo's blue for the one thing to press.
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
  final Color bad;
  final Color badPanel;

  /// Filled buttons and switches, with white on top, by day and by night.
  static const main = Color(0xff0b63f0);

  static const day = Tone(
    dark: false,
    ground: Color(0xffffffff),
    panel: Color(0xfff6f7f8),
    panel2: Color(0xffeceef0),
    ink: Color(0xff16181b),
    muted: Color(0xff666c73),
    line: Color(0xffe9ebed),
    blue: main,
    bad: Color(0xffcc3a2e),
    badPanel: Color(0xfffcf1f0),
  );
  static const night = Tone(
    dark: true,
    ground: Color(0xff101113),
    panel: Color(0xff1a1c1f),
    panel2: Color(0xff27292d),
    ink: Color(0xfff1f2f4),
    muted: Color(0xff9ba1a8),
    line: Color(0xff282b2f),
    blue: Color(0xff7fb0ff),
    bad: Color(0xffff8f80),
    badPanel: Color(0xff2a1c1b),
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
        seedColor: Tone.main,
        brightness: brightness,
      ).copyWith(
        primary: tone.blue,
        onPrimary: dark ? const Color(0xff0c1f52) : Colors.white,
        primaryContainer: Tone.main,
        onPrimaryContainer: Colors.white,
        secondary: Tone.main,
        onSecondary: Colors.white,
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
        borderSide: BorderSide(color: tone.blue, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 0,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: tone.blue,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: base.textTheme.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size.square(44)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tone.ground,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: .4),
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 600),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tone.ink,
      actionTextColor: dark ? Tone.main : Tone.night.blue,
      contentTextStyle: TextStyle(
        color: tone.ground,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.4,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: tone.blue,
      linearTrackColor: tone.panel2,
    ),
  );
}
