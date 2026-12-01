// Dart port of the web design tokens (apps/web/src/app/globals.css).
//
// Two palettes: light (warm paper, the default) and dark (warm charcoal).
// Read colours with `context.colors.xxx` (follows the nearest Theme, so it
// respects subtrees pinned to dark) or with the legacy `AppColors.xxx`
// getters (follow the app-wide theme only).
import 'package:flutter/material.dart' show Brightness, ThemeExtension;
import 'package:flutter/painting.dart';

import 'types.dart';

/// Every colour the UI uses, for one theme. Also a [ThemeExtension], so the
/// active palette travels with the [Theme] (see `context.colors`).
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.bg,
    required this.bgElevated,
    required this.card,
    required this.cardHover,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.accentInk,
    required this.accentSoft,
    required this.accent2,
    required this.accent3,
    required this.male,
    required this.female,
    required this.both,
    required this.info,
    required this.success,
    required this.warning,
    required this.danger,
    required this.keyWhite,
    required this.keyBlack,
    required this.keyRange,
    required this.keyRangeBlack,
    required this.keyComfortA,
    required this.keyComfortB,
    required this.keyComfortBlack,
    required this.shadowColor,
  });

  final Brightness brightness;

  // Surfaces.
  final Color bg;
  final Color bgElevated;
  final Color card;
  final Color cardHover;

  /// Hairline border (web `line`).
  final Color border;

  /// Stronger border for hover / selected / inputs (web `line-strong`).
  final Color borderStrong;

  // Text.
  final Color text;
  final Color textMuted;
  final Color textFaint;

  /// The one accent (vermilion). Use sparingly: primary buttons, active states.
  final Color accent;

  /// Text / icon colour on top of [accent].
  final Color accentInk;

  /// Accent tint for selected backgrounds and soft badges.
  final Color accentSoft;

  /// Quiet supporting hues (indigo / amber). Not for gradients.
  final Color accent2;
  final Color accent3;

  // Duet parts.
  final Color male;
  final Color female;
  final Color both;

  // Status.
  final Color info;
  final Color success;
  final Color warning;
  final Color danger;

  // Piano keys (range strip / keyboards).
  final Color keyWhite;
  final Color keyBlack;
  final Color keyRange;
  final Color keyRangeBlack;
  final Color keyComfortA;
  final Color keyComfortB;
  final Color keyComfortBlack;

  /// Base colour of the tiny card shadow; prefer [cardShadow].
  final Color shadowColor;

  bool get isDark => brightness == Brightness.dark;

  /// Aliases matching the web's Tailwind names.
  Color get line => border;
  Color get lineStrong => borderStrong;

  /// The web's `--sm-shadow`: a 1px hairline plus a 3px soft drop. The only
  /// shadow allowed in the design.
  List<BoxShadow> get cardShadow => [
    BoxShadow(color: shadowColor.withValues(alpha: isDark ? 0.2 : 0.04), offset: const Offset(0, 1)),
    BoxShadow(color: shadowColor.withValues(alpha: isDark ? 0.3 : 0.06), offset: const Offset(0, 1), blurRadius: 3),
  ];

  /// [color] at [pct]% opacity (the web's `tint()`).
  Color tint(Color color, double pct) => color.withValues(alpha: pct / 100);

  /// Subtle fill for hover / pressed / selected rows (web `bg-fg/[0.05]`).
  Color get overlay => text.withValues(alpha: 0.05);

  Color part(Part p) => switch (p) {
    Part.male => male,
    Part.female => female,
    Part.both => both,
  };

  Color verdict(Verdict v) => switch (v) {
    Verdict.great => success,
    Verdict.good => info,
    Verdict.sharp => warning,
    Verdict.flat => warning,
    Verdict.late => accent3,
    Verdict.missed => danger,
  };

  /// Colour for a 0..100 score (web `scoreColor`).
  Color score(num s) => s >= 80
      ? success
      : s >= 60
      ? warning
      : danger;

  static const light = AppPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF4F1EA),
    bgElevated: Color(0xFFFAF8F3),
    card: Color(0xFFFDFCF8),
    cardHover: Color(0xFFF7F4ED),
    border: Color(0xFFE3DDD1),
    borderStrong: Color(0xFFCBC3B4),
    text: Color(0xFF1B1916),
    textMuted: Color(0xFF5C564D),
    textFaint: Color(0xFF736C61),
    accent: Color(0xFFBD3F19),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0x1FBD3F19),
    accent2: Color(0xFF4A4FB3),
    accent3: Color(0xFF96600F),
    male: Color(0xFF2C5FC4),
    female: Color(0xFFB8336E),
    both: Color(0xFF6B45BD),
    info: Color(0xFF1F6F9C),
    success: Color(0xFF1A774C),
    warning: Color(0xFF96600F),
    danger: Color(0xFFC0362B),
    keyWhite: Color(0xFFFDFCF8),
    keyBlack: Color(0xFF2A2621),
    keyRange: Color(0xFFE7C9B9),
    keyRangeBlack: Color(0xFF7A4A37),
    keyComfortA: Color(0xFFE06A43),
    keyComfortB: Color(0xFFBD3F19),
    keyComfortBlack: Color(0xFF9C3314),
    shadowColor: Color(0xFF1B1916),
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF141210),
    bgElevated: Color(0xFF1A1815),
    card: Color(0xFF1F1C19),
    cardHover: Color(0xFF26231F),
    border: Color(0xFF322E29),
    borderStrong: Color(0xFF4A443C),
    text: Color(0xFFF1EDE5),
    textMuted: Color(0xFFAAA296),
    textFaint: Color(0xFF8A8175),
    accent: Color(0xFFF0703F),
    accentInk: Color(0xFF1B1210),
    accentSoft: Color(0x29F0703F),
    accent2: Color(0xFF9EA2F2),
    accent3: Color(0xFFE2A54B),
    male: Color(0xFF7AA5FF),
    female: Color(0xFFF080B2),
    both: Color(0xFFAD94F5),
    info: Color(0xFF72C0E8),
    success: Color(0xFF56C28E),
    warning: Color(0xFFE2B04B),
    danger: Color(0xFFF06C5F),
    keyWhite: Color(0xFFE8E3D9),
    keyBlack: Color(0xFF1A1815),
    keyRange: Color(0xFFA8775F),
    keyRangeBlack: Color(0xFF5C3A2C),
    keyComfortA: Color(0xFFF48A5E),
    keyComfortB: Color(0xFFF0703F),
    keyComfortBlack: Color(0xFFB2522C),
    shadowColor: Color(0xFF000000),
  );

  static AppPalette of(Brightness b) => b == Brightness.dark ? dark : light;

  /// The app-wide palette behind the [AppColors] getters. Kept in sync with
  /// the resolved theme by `PaletteSync` (lib/ui/theme.dart).
  static AppPalette current = light;

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) => other == null || t < 0.5 ? this : other;
}

/// Legacy app-wide colour names. They read [AppPalette.current], so they
/// follow the app theme but NOT a subtree pinned to dark (Sing Studio); use
/// `context.colors` there. Not `const`: they change with the theme.
abstract final class AppColors {
  static AppPalette get _p => AppPalette.current;

  static Color get bg => _p.bg;
  static Color get bgElevated => _p.bgElevated;
  static Color get card => _p.card;
  static Color get cardHover => _p.cardHover;
  static Color get border => _p.border;
  static Color get borderStrong => _p.borderStrong;
  static Color get line => _p.border;
  static Color get lineStrong => _p.borderStrong;
  static Color get text => _p.text;
  static Color get textMuted => _p.textMuted;
  static Color get textFaint => _p.textFaint;

  static Color get accent => _p.accent;
  static Color get accentInk => _p.accentInk;
  static Color get accentSoft => _p.accentSoft;
  static Color get accent2 => _p.accent2;
  static Color get accent3 => _p.accent3;

  static Color get male => _p.male;
  static Color get female => _p.female;
  static Color get both => _p.both;

  static Color get info => _p.info;
  static Color get success => _p.success;
  static Color get warning => _p.warning;
  static Color get danger => _p.danger;
}

/// Formerly the pink → violet → orange brand gradient; now flat accent.
@Deprecated('No gradients in the redesign: use a flat AppColors.accent / context.colors.accent.')
List<Color> get brandGradientColors => [AppColors.accent, AppColors.accent];

/// Part colours for the app-wide theme. Prefer `context.colors.part(p)`.
Map<Part, Color> get partColor => {
  Part.male: AppColors.male,
  Part.female: AppColors.female,
  Part.both: AppColors.both,
};

const partLabel = {Part.male: 'Male', Part.female: 'Female', Part.both: 'Both'};

/// Corner radii. Cards use [lg] (12), buttons / inputs [md] (8), chips and
/// small tags [sm] (6). Only round things (avatars, dots, the record button)
/// use [full].
abstract final class AppRadius {
  static const double xs = 4, sm = 6, md = 8, lg = 12, xl = 14, full = 999;
}

abstract final class AppSpacing {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32, xxxl = 48;
}

/// Verdict colours for the app-wide theme. Prefer `context.colors.verdict(v)`.
Map<Verdict, Color> get verdictColor => {for (final v in Verdict.values) v: AppPalette.current.verdict(v)};

/// Parses `#RRGGBB` (as used in `Song.coverGradient`).
Color hexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}
