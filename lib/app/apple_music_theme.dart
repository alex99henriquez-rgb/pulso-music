import 'package:flutter/cupertino.dart';

/// Pulso Music design tokens (dark premium, coral → violet) & CupertinoThemeData.
/// (Class name kept from the base project so every screen picks it up.)
class AppleMusicTheme {
  /// Pulso coral-pink accent (#FF2D55), start of the Pulso gradient.
  /// v1.0.2 · diseño #6 «YT Music + Vidrio adaptativo»: violeta suave.
  static const Color accent = Color(0xFFA78BFA);
  static const Color accentSoft = Color(0x33A78BFA);

  /// Fucsia suave de apoyo.
  static const Color fuchsia = Color(0xFFE879C8);

  /// Verde claro para el estado «Descargado».
  static const Color downloaded = Color(0xFF86EFAC);

  /// Superficies de vidrio translúcido.
  static const Color glass = Color(0x14FFFFFF);
  static const Color glassStrong = Color(0x24FFFFFF);
  static const Color glassBorder = Color(0x26FFFFFF);

  /// Editorial serif for display titles (Noto Serif on Android, Georgia on
  /// Windows). Used sparingly: big headings and lyric cards only.
  static const String serifFamily = 'serif';
  static const List<String> serifFallback = [
    'Noto Serif',
    'Georgia',
    'Times New Roman',
  ];

  /// Warm gold used as a second accent in editorial pieces (editorial highlights).
  static const Color gold = Color(0xFFE9C46A);

  // Dark palette constants (kept for backward compatibility & dark backdrops)
  /// Carbón profundo.
  static const Color backgroundDark = Color(0xFF0B0B0E);
  static const Color surfaceDark = Color(0xFF16161C);
  static const Color surfaceElevatedDark = Color(0xFF24242F);
  static const Color separatorDark = Color(0x33FFFFFF);
  static const Color labelPrimaryDark = Color(0xFFFFFFFF);
  static const Color labelSecondaryDark = Color(0x99EBEBF5);
  static const Color labelTertiaryDark = Color(0x4DEBEBF5);

  // Light palette constants (Apple Music iOS Light Mode)
  static const Color backgroundLight = Color(0xFFFFFFFF);
  static const Color surfaceLight = Color(0xFFF2F2F7);
  static const Color surfaceElevatedLight = Color(0xFFE5E5EA);
  static const Color separatorLight = Color(0x26000000);
  static const Color labelPrimaryLight = Color(0xFF000000);
  static const Color labelSecondaryLight = Color(0x993C3C43);
  static const Color labelTertiaryLight = Color(0x4D3C3C43);

  static bool isDark(BuildContext context) =>
      CupertinoTheme.brightnessOf(context) == Brightness.dark;

  static Color bg(BuildContext context) =>
      isDark(context) ? backgroundDark : backgroundLight;

  static Color surface(BuildContext context) =>
      isDark(context) ? surfaceDark : surfaceLight;

  static Color surfaceElevated(BuildContext context) =>
      isDark(context) ? surfaceElevatedDark : surfaceElevatedLight;

  static Color separator(BuildContext context) =>
      isDark(context) ? separatorDark : separatorLight;

  static Color labelPrimary(BuildContext context) =>
      isDark(context) ? labelPrimaryDark : labelPrimaryLight;

  static Color labelSecondary(BuildContext context) =>
      isDark(context) ? labelSecondaryDark : labelSecondaryLight;

  static Color labelTertiary(BuildContext context) =>
      isDark(context) ? labelTertiaryDark : labelTertiaryLight;

  static Color tabBarBg(BuildContext context) =>
      isDark(context) ? const Color(0xB3141419) : const Color(0xE8F9F9FB);

  static Color miniPlayerBg(BuildContext context) =>
      isDark(context) ? const Color(0xC21E1B2B) : const Color(0xE6F2F2F7);

  static const CupertinoThemeData darkTheme = CupertinoThemeData(
    brightness: Brightness.dark,
    primaryColor: accent,
    primaryContrastingColor: CupertinoColors.white,
    scaffoldBackgroundColor: backgroundDark,
    barBackgroundColor: Color(0xD90E0E16),
    textTheme: CupertinoTextThemeData(
      primaryColor: accent,
      textStyle: TextStyle(
        inherit: false,
        color: labelPrimaryDark,
        fontSize: 16,
        letterSpacing: -0.2,
      ),
      actionTextStyle: TextStyle(
        inherit: false,
        color: accent,
        fontSize: 17,
        letterSpacing: -0.41,
      ),
      navActionTextStyle: TextStyle(
        inherit: false,
        color: accent,
        fontSize: 17,
        letterSpacing: -0.41,
      ),
      navLargeTitleTextStyle: TextStyle(
        inherit: false,
        color: labelPrimaryDark,
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      navTitleTextStyle: TextStyle(
        inherit: false,
        color: labelPrimaryDark,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
      tabLabelTextStyle: TextStyle(
        inherit: false,
        fontSize: 10,
        fontWeight: FontWeight.w500,
      ),
    ),
  );

  static const CupertinoThemeData lightTheme = CupertinoThemeData(
    brightness: Brightness.light,
    primaryColor: accent,
    primaryContrastingColor: CupertinoColors.white,
    scaffoldBackgroundColor: backgroundLight,
    barBackgroundColor: Color(0xE6F9F9FB),
    textTheme: CupertinoTextThemeData(
      primaryColor: accent,
      textStyle: TextStyle(
        inherit: false,
        color: labelPrimaryLight,
        fontSize: 16,
        letterSpacing: -0.2,
      ),
      actionTextStyle: TextStyle(
        inherit: false,
        color: accent,
        fontSize: 17,
        letterSpacing: -0.41,
      ),
      navActionTextStyle: TextStyle(
        inherit: false,
        color: accent,
        fontSize: 17,
        letterSpacing: -0.41,
      ),
      navLargeTitleTextStyle: TextStyle(
        inherit: false,
        color: labelPrimaryLight,
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      navTitleTextStyle: TextStyle(
        inherit: false,
        color: labelPrimaryLight,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
      tabLabelTextStyle: TextStyle(
        inherit: false,
        fontSize: 10,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}
