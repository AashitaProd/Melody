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

// ------------------------------------------------------------------ typography
//
// Same families as the web: Schibsted Grotesk for display / headings,
// Instrument Sans for body and UI, JetBrains Mono for numbers and notes.

TextStyle _head(TextStyle? s) => useGoogleFonts ? GoogleFonts.schibstedGrotesk(textStyle: s) : (s ?? const TextStyle());

TextTheme _textTheme(TextTheme base, AppPalette p) {
  final t = useGoogleFonts ? GoogleFonts.instrumentSansTextTheme(base) : base;
  TextStyle head(TextStyle? s, double size, FontWeight w, double tracking, double height) =>
      _head(s).copyWith(fontSize: size, fontWeight: w, letterSpacing: tracking, height: height);
  return t
      .copyWith(
        displayLarge: head(t.displayLarge, 56, FontWeight.w700, -2, 1.02),
        displayMedium: head(t.displayMedium, 44, FontWeight.w700, -1.6, 1.05),
        displaySmall: head(t.displaySmall, 36, FontWeight.w700, -1.2, 1.08),
        headlineLarge: head(t.headlineLarge, 32, FontWeight.w700, -1, 1.1),
        headlineMedium: head(t.headlineMedium, 28, FontWeight.w700, -0.8, 1.12),
        headlineSmall: head(t.headlineSmall, 23, FontWeight.w700, -0.5, 1.15),
        titleLarge: head(t.titleLarge, 19, FontWeight.w600, -0.3, 1.25),
        titleMedium: t.titleMedium?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600, letterSpacing: -0.1),
        titleSmall: t.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0),
        bodyLarge: t.bodyLarge?.copyWith(fontSize: 16, height: 1.5, letterSpacing: 0),
        bodyMedium: t.bodyMedium?.copyWith(fontSize: 14, height: 1.45, letterSpacing: 0),
        bodySmall: t.bodySmall?.copyWith(fontSize: 12.5, height: 1.4, letterSpacing: 0),
        labelLarge: t.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0),
        labelMedium: t.labelMedium?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w500, letterSpacing: 0),
        labelSmall: t.labelSmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.2),
      )
      .apply(bodyColor: p.text, displayColor: p.text);
}

/// Monospace style (JetBrains Mono) with tabular figures, for scores, Hz,
/// cents, timers and note names. Colour defaults to the theme's text colour.
TextStyle monoStyle({double fontSize = 14, FontWeight fontWeight = FontWeight.w500, Color? color, double? height}) {
  final s = TextStyle(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    letterSpacing: -0.2,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  return useGoogleFonts ? GoogleFonts.jetBrainsMono(textStyle: s) : s.copyWith(fontFamily: 'monospace');
}

/// Display style (Schibsted Grotesk, bold, tight) at any size, e.g. a huge
/// countdown number or a hero title that doesn't fit a text-theme slot.
TextStyle displayStyle({double fontSize = 36, FontWeight fontWeight = FontWeight.w700, Color? color, double? height}) =>
    _head(null).copyWith(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height ?? 1.05,
      letterSpacing: -fontSize * 0.035,
    );

// ----------------------------------------------------------------------- theme

final _cache = <(Brightness, bool), ThemeData>{};

/// The [ThemeData] for [brightness] (light is the app default).
ThemeData buildTheme([Brightness brightness = Brightness.light]) =>
    _cache[(brightness, useGoogleFonts)] ??= _build(AppPalette.of(brightness));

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
    borderRadius: BorderRadius.circular(AppRadius.md),
    borderSide: BorderSide(color: c, width: w),
  );
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md));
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: p.border),
      ),
    ),
    dividerTheme: DividerThemeData(color: p.border, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.accentInk,
        disabledBackgroundColor: p.accent.withValues(alpha: 0.4),
        disabledForegroundColor: p.accentInk.withValues(alpha: 0.8),
        minimumSize: const Size(64, 44),
        shape: buttonShape,
        textStyle: buttonText,
        elevation: 0,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.accentInk,
        minimumSize: const Size(64, 44),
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
        side: BorderSide(color: p.border),
        minimumSize: const Size(64, 44),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: p.textMuted, shape: buttonShape, textStyle: buttonText),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: p.textMuted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.card,
      hintStyle: TextStyle(color: p.textFaint),
      labelStyle: TextStyle(color: p.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: inputBorder(p.border),
      enabledBorder: inputBorder(p.border),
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
      side: BorderSide(color: p.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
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
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accentInk : p.textFaint,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : p.border,
      ),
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
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : p.borderStrong,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accent,
      linearTrackColor: p.border,
      circularTrackColor: Colors.transparent,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.cardHover : p.card),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.text : p.textMuted,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: p.border)),
        shape: WidgetStatePropertyAll(buttonShape),
        textStyle: WidgetStatePropertyAll(buttonText),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.text,
      unselectedLabelColor: p.textFaint,
      indicatorColor: p.accent,
      dividerColor: p.border,
      labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      unselectedLabelStyle: text.labelLarge,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.textMuted,
      textColor: p.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: p.text, borderRadius: BorderRadius.circular(AppRadius.sm)),
      textStyle: text.bodySmall?.copyWith(color: p.bg),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.bg),
      actionTextColor: dark ? AppPalette.light.accent : AppPalette.dark.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.bgElevated,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: p.borderStrong,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        side: BorderSide(color: p.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.textMuted),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: p.border),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: p.border),
      ),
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
      AppPalette.current = AppPalette.of(b);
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
        value: systemBarsFor(AppPalette.dark),
        child: DefaultTextStyle.merge(style: TextStyle(color: AppPalette.dark.text), child: child),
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
