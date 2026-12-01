import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/tokens.dart';

export '../core/tokens.dart';

/// Formerly the diagonal brand gradient; now a flat accent "gradient" so old
/// call sites compile. Remove uses: paint `context.colors.accent` instead.
@Deprecated('No gradients in the redesign: use a flat context.colors.accent.')
LinearGradient get brandGradient => LinearGradient(colors: [AppColors.accent, AppColors.accent]);

/// Formerly the horizontal brand gradient; now flat accent.
@Deprecated('No gradients in the redesign: use a flat context.colors.accent.')
LinearGradient get brandGradientH => LinearGradient(colors: [AppColors.accent, AppColors.accent]);

/// When false (widget tests), skip google_fonts network loading.
bool useGoogleFonts = true;

// --------------------------------------------------------------------- palette
//
// The redesign's palettes: white / near-black pages, soft grey cards, one
// coral-red accent. They replace `AppPalette.light` / `.dark` from
// core/tokens.dart (kept there for the web port); the app reads these through
// `context.colors` and `AppColors.xxx` as before.

abstract final class UiPalette {
  /// Light (the app default): white page, soft grey cards, hairline separators.
  static const light = AppPalette(
    brightness: Brightness.light,
    bg: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFFFFFFF),
    card: Color(0xFFF4F4F6),
    cardHover: Color(0xFFEBEBEF),
    border: Color(0xFFE6E6EA),
    borderStrong: Color(0xFFD1D1D6),
    text: Color(0xFF1D1D1F),
    textMuted: Color(0xFF6E6E73),
    textFaint: Color(0xFF86868B),
    accent: Color(0xFFE8344A),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0x1AE8344A),
    accent2: Color(0xFF5856D6),
    accent3: Color(0xFFB0650A),
    male: Color(0xFF2F6BDB),
    female: Color(0xFFC2367A),
    both: Color(0xFF7A4FD1),
    info: Color(0xFF1F78B4),
    success: Color(0xFF1E8A50),
    warning: Color(0xFFB0650A),
    danger: Color(0xFFD7263D),
    keyWhite: Color(0xFFFFFFFF),
    keyBlack: Color(0xFF1D1D1F),
    keyRange: Color(0xFFF6C9CF),
    keyRangeBlack: Color(0xFF8A3440),
    keyComfortA: Color(0xFFF26B7C),
    keyComfortB: Color(0xFFE8344A),
    keyComfortBlack: Color(0xFFB52537),
    shadowColor: Color(0xFF000000),
  );

  /// Dark: true black page, raised grey cards, the accent a touch brighter.
  static const dark = AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    bgElevated: Color(0xFF1C1C1E),
    card: Color(0xFF1C1C1E),
    cardHover: Color(0xFF2C2C2E),
    border: Color(0xFF2C2C2E),
    borderStrong: Color(0xFF48484A),
    text: Color(0xFFF5F5F7),
    textMuted: Color(0xFFA1A1A6),
    textFaint: Color(0xFF8D8D93),
    accent: Color(0xFFFF4D5E),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0x2EFF4D5E),
    accent2: Color(0xFF9EA2F2),
    accent3: Color(0xFFE8A84B),
    male: Color(0xFF7AA5FF),
    female: Color(0xFFF080B2),
    both: Color(0xFFB39BF7),
    info: Color(0xFF72C0E8),
    success: Color(0xFF4FD08A),
    warning: Color(0xFFE8B04B),
    danger: Color(0xFFFF6B6B),
    keyWhite: Color(0xFFE5E5EA),
    keyBlack: Color(0xFF1C1C1E),
    keyRange: Color(0xFFA8505C),
    keyRangeBlack: Color(0xFF5C2A32),
    keyComfortA: Color(0xFFFF7A87),
    keyComfortB: Color(0xFFFF4D5E),
    keyComfortBlack: Color(0xFFB8323F),
    shadowColor: Color(0xFF000000),
  );

  static AppPalette of(Brightness b) => b == Brightness.dark ? dark : light;
}

/// Extra tokens of the redesign, on top of [AppPalette].
extension UiPaletteX on AppPalette {
  /// Soft grey fill for grouped rows, inputs and segmented tracks (= [AppPalette.card]).
  Color get fill => card;

  /// The selected thumb of a segmented control: white on the grey track in
  /// light, a lighter grey in dark.
  Color get thumb => isDark ? cardHover : bg;

  /// Hairline between list rows (= [AppPalette.border]).
  Color get separator => border;

  /// A very soft, wide shadow for things floating over the page (thumbs,
  /// sheets, the mini player). Never on ordinary cards.
  List<BoxShadow> get softShadow => [
    BoxShadow(
      color: shadowColor.withValues(alpha: isDark ? 0.4 : 0.06),
      offset: const Offset(0, 2),
      blurRadius: 8,
    ),
  ];
}

/// Corner radii of the redesign (softer than the core `AppRadius` scale).
abstract final class UiRadius {
  /// Small tags and badges.
  static const double tag = 8;

  /// Buttons, inputs, list thumbnails.
  static const double control = 14;

  /// Cards and covers.
  static const double card = 18;

  /// Bottom sheets and dialogs.
  static const double sheet = 24;
}

// ------------------------------------------------------------------ typography
//
// One family, Inter, close to the system UI fonts: large bold titles with
// tight tracking, calm body text, tabular figures for numbers.

TextStyle _font(TextStyle? s) => useGoogleFonts ? GoogleFonts.inter(textStyle: s) : (s ?? const TextStyle());

TextStyle _head(TextStyle? s) => _font(s);

TextTheme _textTheme(TextTheme base, AppPalette p) {
  final t = useGoogleFonts ? GoogleFonts.interTextTheme(base) : base;
  TextStyle head(TextStyle? s, double size, FontWeight w, double tracking, double height) =>
      _head(s).copyWith(fontSize: size, fontWeight: w, letterSpacing: tracking, height: height);
  return t
      .copyWith(
        displayLarge: head(t.displayLarge, 52, FontWeight.w700, -1.8, 1.05),
        displayMedium: head(t.displayMedium, 42, FontWeight.w700, -1.4, 1.08),
        displaySmall: head(t.displaySmall, 36, FontWeight.w700, -1.1, 1.1),
        headlineLarge: head(t.headlineLarge, 34, FontWeight.w700, -1, 1.12),
        headlineMedium: head(t.headlineMedium, 28, FontWeight.w700, -0.7, 1.15),
        headlineSmall: head(t.headlineSmall, 22, FontWeight.w700, -0.4, 1.2),
        titleLarge: head(t.titleLarge, 20, FontWeight.w600, -0.3, 1.25),
        titleMedium: t.titleMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          height: 1.3,
        ),
        titleSmall: t.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1, height: 1.3),
        bodyLarge: t.bodyLarge?.copyWith(fontSize: 17, height: 1.45, letterSpacing: -0.2),
        bodyMedium: t.bodyMedium?.copyWith(fontSize: 15, height: 1.4, letterSpacing: -0.1),
        bodySmall: t.bodySmall?.copyWith(fontSize: 13, height: 1.35, letterSpacing: 0),
        labelLarge: t.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1),
        labelMedium: t.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w500, letterSpacing: 0),
        labelSmall: t.labelSmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.1),
      )
      .apply(bodyColor: p.text, displayColor: p.text);
}

/// Number style with tabular figures, for scores, Hz, cents, timers and note
/// names (formerly a monospace face; now Inter so numbers sit calmly in the
/// text). Colour defaults to the theme's text colour.
TextStyle monoStyle({double fontSize = 14, FontWeight fontWeight = FontWeight.w500, Color? color, double? height}) {
  final s = TextStyle(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    letterSpacing: -0.1,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  return _font(s);
}

/// Display style (bold, tight) at any size, e.g. a huge countdown number or a
/// hero title that doesn't fit a text-theme slot.
TextStyle displayStyle({double fontSize = 36, FontWeight fontWeight = FontWeight.w700, Color? color, double? height}) =>
    _head(null).copyWith(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height ?? 1.08,
      letterSpacing: -fontSize * 0.03,
    );

// ----------------------------------------------------------------------- theme

final _cache = <(Brightness, bool), ThemeData>{};

/// The [ThemeData] for [brightness] (light is the app default).
ThemeData buildTheme([Brightness brightness = Brightness.light]) =>
    _cache[(brightness, useGoogleFonts)] ??= _build(UiPalette.of(brightness));

ThemeData _build(AppPalette p) {
  final dark = p.isDark;
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.accent,
    onPrimary: p.accentInk,
    primaryContainer: p.accentSoft,
    onPrimaryContainer: p.text,
    secondary: p.text,
    onSecondary: p.bg,
    secondaryContainer: p.cardHover,
    onSecondaryContainer: p.text,
    tertiary: p.accent2,
    onTertiary: p.bg,
    error: p.danger,
    onError: p.accentInk,
    surface: p.bg,
    onSurface: p.text,
    onSurfaceVariant: p.textMuted,
    surfaceContainerLowest: p.bg,
    surfaceContainerLow: p.bgElevated,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.card,
    surfaceContainerHighest: p.cardHover,
    surfaceTint: Colors.transparent,
    outline: p.borderStrong,
    outlineVariant: p.border,
    shadow: p.shadowColor,
    scrim: Colors.black54,
    inverseSurface: p.text,
    onInverseSurface: p.bg,
    inversePrimary: p.accent,
  );
  final base = ThemeData(useMaterial3: true, brightness: p.brightness, colorScheme: scheme);
  final text = _textTheme(base.textTheme, p);
  final overlay = dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
  OutlineInputBorder inputBorder(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(UiRadius.control),
    borderSide: BorderSide(color: c, width: w),
  );
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.control));
  final buttonText = text.labelLarge?.copyWith(fontWeight: FontWeight.w600);
  return base.copyWith(
    extensions: [p],
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    textTheme: text,
    splashFactory: NoSplash.splashFactory,
    highlightColor: p.overlay,
    hoverColor: p.overlay,
    splashColor: Colors.transparent,
    iconTheme: IconThemeData(color: p.textMuted, size: 22),
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: overlay.copyWith(statusBarColor: Colors.transparent),
      titleTextStyle: text.titleLarge,
      iconTheme: IconThemeData(color: p.text, size: 22),
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.card)),
    ),
    dividerTheme: DividerThemeData(color: p.border, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.accentInk,
        disabledBackgroundColor: p.accent.withValues(alpha: 0.4),
        disabledForegroundColor: p.accentInk.withValues(alpha: 0.8),
        minimumSize: const Size(64, 50),
        shape: buttonShape,
        textStyle: buttonText,
        elevation: 0,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.accentInk,
        minimumSize: const Size(64, 50),
        shape: buttonShape,
        textStyle: buttonText,
        elevation: 0,
        shadowColor: Colors.transparent,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: p.card,
        foregroundColor: p.text,
        side: BorderSide.none,
        minimumSize: const Size(64, 50),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: p.textMuted, shape: buttonShape, textStyle: buttonText),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: p.textMuted, shape: const CircleBorder()),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.card,
      hintStyle: TextStyle(color: p.textFaint),
      labelStyle: TextStyle(color: p.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: inputBorder(Colors.transparent),
      enabledBorder: inputBorder(Colors.transparent),
      focusedBorder: inputBorder(p.accent, 1.5),
      errorBorder: inputBorder(p.danger),
      focusedErrorBorder: inputBorder(p.danger, 1.5),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.accent,
      selectionColor: p.accent.withValues(alpha: 0.28),
      selectionHandleColor: p.accent,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.card,
      selectedColor: p.accentSoft,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: text.labelLarge?.copyWith(color: p.text),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accent,
      inactiveTrackColor: p.border,
      thumbColor: p.accent,
      overlayColor: p.accent.withValues(alpha: 0.12),
      trackHeight: 4,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accentInk : p.textFaint),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.border),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(p.accentInk),
      side: BorderSide(color: p.borderStrong, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xs)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.borderStrong),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accent,
      linearTrackColor: p.border,
      circularTrackColor: Colors.transparent,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.thumb : p.card),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.text : p.textMuted,
        ),
        side: const WidgetStatePropertyAll(BorderSide.none),
        shape: WidgetStatePropertyAll(buttonShape),
        textStyle: WidgetStatePropertyAll(buttonText),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.text,
      unselectedLabelColor: p.textFaint,
      indicatorColor: p.accent,
      dividerColor: Colors.transparent,
      labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      unselectedLabelStyle: text.labelLarge,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.textMuted,
      textColor: p.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.control)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: p.text, borderRadius: BorderRadius.circular(UiRadius.tag)),
      textStyle: text.bodySmall?.copyWith(color: p.bg),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.bg),
      actionTextColor: dark ? UiPalette.light.accent : UiPalette.dark.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.control)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.bgElevated,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: p.borderStrong,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(UiRadius.sheet))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.textMuted),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.sheet)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: p.shadowColor.withValues(alpha: p.isDark ? 0.5 : 0.18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.control)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

/// System bar style for [p]: transparent status bar, icons readable on [AppPalette.bg].
SystemUiOverlayStyle systemBarsFor(AppPalette p) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: p.isDark ? Brightness.light : Brightness.dark,
  statusBarBrightness: p.brightness,
  systemNavigationBarColor: p.bg,
  systemNavigationBarIconBrightness: p.isDark ? Brightness.light : Brightness.dark,
  systemNavigationBarDividerColor: p.border,
);

// ---------------------------------------------------------------- palette sync

/// Keeps [AppPalette.current] (behind the `AppColors.xxx` getters) in sync
/// with the app's resolved theme. Put it in `MaterialApp.builder`.
///
/// When the brightness flips it rebuilds the whole tree once, so `const`
/// widgets that read `AppColors` without depending on the Theme repaint too.
class PaletteSync extends StatefulWidget {
  const PaletteSync({super.key, required this.child});

  final Widget child;

  @override
  State<PaletteSync> createState() => _PaletteSyncState();
}

class _PaletteSyncState extends State<PaletteSync> {
  Brightness? _applied;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    if (_applied != b) {
      final first = _applied == null;
      _applied = b;
      AppPalette.current = UiPalette.of(b);
      SystemChrome.setSystemUIOverlayStyle(systemBarsFor(AppPalette.current));
      if (!first) WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
    }
    return widget.child;
  }

  static void _rebuildAll() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }
}

/// Pins [child] to the dark palette in both app themes (Sing Studio, like
/// the web's `data-theme="dark"`). Inside, read colours with
/// `context.colors` — the global `AppColors.xxx` getters do NOT follow this.
class ForceDarkTheme extends StatelessWidget {
  const ForceDarkTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buildTheme(Brightness.dark),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsFor(UiPalette.dark),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: UiPalette.dark.text),
          child: child,
        ),
      ),
    );
  }
}

/// Convenience accessors.
extension ThemeX on BuildContext {
  TextTheme get text => Theme.of(this).textTheme;

  /// The palette of the nearest [Theme]: follows light/dark and any
  /// [ForceDarkTheme] above this context. Preferred over `AppColors`.
  AppPalette get colors => Theme.of(this).extension<AppPalette>() ?? AppPalette.current;
}
