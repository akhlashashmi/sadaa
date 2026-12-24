import 'package:flutter/material.dart';

/// Semantic monochrome color palette supporting both OLED Dark and crisp Light modes.
/// Access in any widget via `context.palette`.
class AppPalette extends ThemeExtension<AppPalette> {
  final Color canvas;
  final Color card;
  final Color surfaceHigh;
  final Color border;
  final Color borderStrong;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color onAccent;
  final Color navBg;
  final Color navBorder;
  final Color navIndicator;
  final Color navInactive;
  final Color fabBg;
  final Color fabFg;
  final Color fabRecordingBg;
  final Color fabRecordingFg;
  final Color shimmerBase;
  final Color shimmerHighlight;
  final Color pillSelectedBg;
  final Color pillSelectedFg;
  final Color pillUnselectedBg;
  final Color pillUnselectedFg;
  final Color disabledBg;
  final Color disabledFg;
  final Color trackInactive;
  final Color switchThumbOff;
  final Color switchTrackOff;
  final Color switchOutlineOff;

  const AppPalette({
    required this.canvas,
    required this.card,
    required this.surfaceHigh,
    required this.border,
    required this.borderStrong,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.navBg,
    required this.navBorder,
    required this.navIndicator,
    required this.navInactive,
    required this.fabBg,
    required this.fabFg,
    required this.fabRecordingBg,
    required this.fabRecordingFg,
    required this.shimmerBase,
    required this.shimmerHighlight,
    required this.pillSelectedBg,
    required this.pillSelectedFg,
    required this.pillUnselectedBg,
    required this.pillUnselectedFg,
    required this.disabledBg,
    required this.disabledFg,
    required this.trackInactive,
    required this.switchThumbOff,
    required this.switchTrackOff,
    required this.switchOutlineOff,
  });

  @override
  AppPalette copyWith({
    Color? canvas,
    Color? card,
    Color? surfaceHigh,
    Color? border,
    Color? borderStrong,
    Color? divider,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? onAccent,
    Color? navBg,
    Color? navBorder,
    Color? navIndicator,
    Color? navInactive,
    Color? fabBg,
    Color? fabFg,
    Color? fabRecordingBg,
    Color? fabRecordingFg,
    Color? shimmerBase,
    Color? shimmerHighlight,
    Color? pillSelectedBg,
    Color? pillSelectedFg,
    Color? pillUnselectedBg,
    Color? pillUnselectedFg,
    Color? disabledBg,
    Color? disabledFg,
    Color? trackInactive,
    Color? switchThumbOff,
    Color? switchTrackOff,
    Color? switchOutlineOff,
  }) {
    return AppPalette(
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      divider: divider ?? this.divider,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      navBg: navBg ?? this.navBg,
      navBorder: navBorder ?? this.navBorder,
      navIndicator: navIndicator ?? this.navIndicator,
      navInactive: navInactive ?? this.navInactive,
      fabBg: fabBg ?? this.fabBg,
      fabFg: fabFg ?? this.fabFg,
      fabRecordingBg: fabRecordingBg ?? this.fabRecordingBg,
      fabRecordingFg: fabRecordingFg ?? this.fabRecordingFg,
      shimmerBase: shimmerBase ?? this.shimmerBase,
      shimmerHighlight: shimmerHighlight ?? this.shimmerHighlight,
      pillSelectedBg: pillSelectedBg ?? this.pillSelectedBg,
      pillSelectedFg: pillSelectedFg ?? this.pillSelectedFg,
      pillUnselectedBg: pillUnselectedBg ?? this.pillUnselectedBg,
      pillUnselectedFg: pillUnselectedFg ?? this.pillUnselectedFg,
      disabledBg: disabledBg ?? this.disabledBg,
      disabledFg: disabledFg ?? this.disabledFg,
      trackInactive: trackInactive ?? this.trackInactive,
      switchThumbOff: switchThumbOff ?? this.switchThumbOff,
      switchTrackOff: switchTrackOff ?? this.switchTrackOff,
      switchOutlineOff: switchOutlineOff ?? this.switchOutlineOff,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      navBg: Color.lerp(navBg, other.navBg, t)!,
      navBorder: Color.lerp(navBorder, other.navBorder, t)!,
      navIndicator: Color.lerp(navIndicator, other.navIndicator, t)!,
      navInactive: Color.lerp(navInactive, other.navInactive, t)!,
      fabBg: Color.lerp(fabBg, other.fabBg, t)!,
      fabFg: Color.lerp(fabFg, other.fabFg, t)!,
      fabRecordingBg: Color.lerp(fabRecordingBg, other.fabRecordingBg, t)!,
      fabRecordingFg: Color.lerp(fabRecordingFg, other.fabRecordingFg, t)!,
      shimmerBase: Color.lerp(shimmerBase, other.shimmerBase, t)!,
      shimmerHighlight: Color.lerp(shimmerHighlight, other.shimmerHighlight, t)!,
      pillSelectedBg: Color.lerp(pillSelectedBg, other.pillSelectedBg, t)!,
      pillSelectedFg: Color.lerp(pillSelectedFg, other.pillSelectedFg, t)!,
      pillUnselectedBg: Color.lerp(pillUnselectedBg, other.pillUnselectedBg, t)!,
      pillUnselectedFg: Color.lerp(pillUnselectedFg, other.pillUnselectedFg, t)!,
      disabledBg: Color.lerp(disabledBg, other.disabledBg, t)!,
      disabledFg: Color.lerp(disabledFg, other.disabledFg, t)!,
      trackInactive: Color.lerp(trackInactive, other.trackInactive, t)!,
      switchThumbOff: Color.lerp(switchThumbOff, other.switchThumbOff, t)!,
      switchTrackOff: Color.lerp(switchTrackOff, other.switchTrackOff, t)!,
      switchOutlineOff: Color.lerp(switchOutlineOff, other.switchOutlineOff, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppTheme.darkPalette;
}

/// Minimalistic monochrome design system for Sadaa supporting OLED Dark & crisp Light modes.
abstract final class AppTheme {
  // Legacy dark constants retained for convenience
  static const Color canvasBackground = Color(0xFF000000);
  static const Color surfaceContainer = Color(0xFF0D0D0D);
  static const Color surfaceContainerHigh = Color(0xFF161616);
  static const Color borderDivider = Color(0xFF222222);
  static const Color borderControl = Color(0xFF2A2A2A);
  static const Color primaryAccent = Color(0xFFFFFFFF);
  static const Color primaryAccentSoft = Color(0xFF181818);
  static const Color primaryContainer = Color(0xFFE0E0E0);
  static const Color textPrimary = Color(0xFFF3F3F3);
  static const Color textSecondary = Color(0xFF808080);

  // Subtle monochrome semantic colors
  static const Color successColor = Color(0xFFFFFFFF);
  static const Color warningColor = Color(0xFFC8C8C8);
  static const Color errorColor = Color(0xFFB5B5B5);

  // Compact rounded geometry
  static const double space1 = 8;
  static const double space1_5 = 10;
  static const double space2 = 16;
  static const double space3 = 22;
  static const double space4 = 28;
  static const double cardRadius = 20;
  static const double pillRadius = 999;
  static const double controlRadius = 999;
  static const double minTouchTarget = 44;

  static const AppPalette darkPalette = AppPalette(
    canvas: Color(0xFF000000),
    card: Color(0xFF0D0D0D),
    surfaceHigh: Color(0xFF161616),
    border: Color(0xFF222222),
    borderStrong: Color(0xFF333333),
    divider: Color(0xFF1C1C1C),
    textPrimary: Color(0xFFF2F2F2),
    textSecondary: Color(0xFF868686),
    textTertiary: Color(0xFF666666),
    accent: Color(0xFFF2F2F2),
    onAccent: Color(0xFF000000),
    navBg: Color(0xFF000000),
    navBorder: Color(0xFF181818),
    navIndicator: Color(0xFF1A1A1A),
    navInactive: Color(0xFF6E6E6E),
    fabBg: Color(0xFFFFFFFF),
    fabFg: Color(0xFF000000),
    fabRecordingBg: Color(0xFF161616),
    fabRecordingFg: Color(0xFFF3F3F3),
    shimmerBase: Color(0xFF151515),
    shimmerHighlight: Color(0xFF242424),
    pillSelectedBg: Color(0xFFEDEDED),
    pillSelectedFg: Color(0xFF000000),
    pillUnselectedBg: Color(0xFF141414),
    pillUnselectedFg: Color(0xFFA0A0A0),
    disabledBg: Color(0xFF1E1E1E),
    disabledFg: Color(0xFF636363),
    trackInactive: Color(0xFF262626),
    switchThumbOff: Color(0xFF8C8C8C),
    switchTrackOff: Color(0xFF171717),
    switchOutlineOff: Color(0xFF2B2B2B),
  );

  static const AppPalette lightPalette = AppPalette(
    canvas: Color(0xFFF4F4F6),
    card: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEEEEF0),
    border: Color(0xFFE4E4E8),
    borderStrong: Color(0xFFCFCFD6),
    divider: Color(0xFFEAEAEF),
    textPrimary: Color(0xFF111113),
    textSecondary: Color(0xFF5F5F66),
    textTertiary: Color(0xFF7B7B83),
    accent: Color(0xFF111113),
    onAccent: Color(0xFFFFFFFF),
    navBg: Color(0xFFFFFFFF),
    navBorder: Color(0xFFE6E6EB),
    navIndicator: Color(0xFFECECF0),
    navInactive: Color(0xFF7A7A82),
    fabBg: Color(0xFF111113),
    fabFg: Color(0xFFFFFFFF),
    fabRecordingBg: Color(0xFFFFFFFF),
    fabRecordingFg: Color(0xFF111113),
    shimmerBase: Color(0xFFEAEAEF),
    shimmerHighlight: Color(0xFFF5F5F8),
    pillSelectedBg: Color(0xFF111113),
    pillSelectedFg: Color(0xFFFFFFFF),
    pillUnselectedBg: Color(0xFFF1F1F4),
    pillUnselectedFg: Color(0xFF4F4F56),
    disabledBg: Color(0xFFE9E9EE),
    disabledFg: Color(0xFF9E9EA6),
    trackInactive: Color(0xFFDDDDE2),
    switchThumbOff: Color(0xFF787880),
    switchTrackOff: Color(0xFFE8E8EC),
    switchOutlineOff: Color(0xFFC9C9D0),
  );

  static ThemeData darkTheme() => _buildTheme(darkPalette, Brightness.dark);

  static ThemeData lightTheme() => _buildTheme(lightPalette, Brightness.light);

  static ThemeData _buildTheme(AppPalette p, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      primaryContainer: p.surfaceHigh,
      onPrimaryContainer: p.textPrimary,
      secondary: isDark ? const Color(0xFFCFCFCF) : const Color(0xFF3F3F46),
      onSecondary: p.onAccent,
      surface: p.canvas,
      onSurface: p.textPrimary,
      surfaceContainerHighest: p.surfaceHigh,
      surfaceContainerHigh: p.surfaceHigh,
      surfaceContainer: p.card,
      surfaceContainerLow: p.card,
      surfaceContainerLowest: p.canvas,
      onSurfaceVariant: p.textSecondary,
      outline: p.border,
      outlineVariant: p.divider,
      error: isDark ? const Color(0xFFF0F0F0) : const Color(0xFF1F1F23),
      onError: p.onAccent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.canvas,
      fontFamily: 'Inter',
      extensions: [p],
      dividerColor: p.divider,
      dividerTheme: DividerThemeData(
        color: p.divider,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Inter',
          color: p.textPrimary,
          fontSize: 19,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.25,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: p.border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        isDense: true,
        hintStyle: TextStyle(color: p.textSecondary, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(pillRadius),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(pillRadius),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(pillRadius),
          borderSide: BorderSide(color: p.borderStrong, width: 1),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceHigh,
        selectedColor: p.accent,
        side: BorderSide(color: p.border),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.fabBg,
        foregroundColor: p.fabFg,
        elevation: isDark ? 3 : 2,
        highlightElevation: 4,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? const Color(0xFF181818) : const Color(0xFF1C1C1F),
        contentTextStyle: const TextStyle(color: Color(0xFFF3F3F3), fontSize: 13.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(pillRadius),
          side: BorderSide(
            color: isDark ? const Color(0xFF2E2E2E) : Colors.transparent,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? const Color(0xFF141414) : const Color(0xFFFFFFFF),
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 6 : 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
        textStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? const Color(0xFF111111) : const Color(0xFFFFFFFF),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.border),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'Inter',
          color: p.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: TextStyle(
          color: p.textSecondary,
          fontSize: 13.5,
          height: 1.4,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark ? const Color(0xFF111111) : const Color(0xFFFFFFFF),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          side: BorderSide(color: p.border),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? p.onAccent
              : p.switchThumbOff;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? p.accent
              : p.switchTrackOff;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? p.accent
              : p.switchOutlineOff;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.accent,
        inactiveTrackColor: p.trackInactive,
        thumbColor: p.accent,
        overlayColor: p.accent.withValues(alpha: 0.12),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 62,
        backgroundColor: p.navBg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.navIndicator,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.textPrimary : p.navInactive,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? p.textPrimary : p.navInactive,
            size: 21,
          );
        }),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(40, 40),
          shape: const CircleBorder(),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          disabledBackgroundColor: p.disabledBg,
          disabledForegroundColor: p.disabledFg,
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.borderStrong),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.textPrimary,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: p.textPrimary,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: TextStyle(
          color: p.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          color: p.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        bodyLarge: TextStyle(
          color: p.textPrimary,
          fontSize: 14.5,
          height: 1.45,
        ),
        bodyMedium: TextStyle(
          color: p.textSecondary,
          fontSize: 13,
          height: 1.4,
        ),
        labelMedium: TextStyle(
          color: p.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w400,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}
