import 'package:flutter/material.dart';
import 'package:devora/src/themes/app_colors.dart';
import 'package:devora/src/themes/typography.dart';

class AppTheme {
  static const double borderRadiusSm = 6;
  static const double borderRadiusDefault = 8;
  static const double borderRadiusMd = 12;
  static const double borderRadiusLg = 16;

  static final ThemeData lightTheme = _build(
    const ColorScheme.light(
      primary: AppColors.lightPrimary,
      onPrimary: AppColors.lightOnPrimary,
      primaryContainer: AppColors.lightPrimaryContainer,
      onPrimaryContainer: AppColors.lightOnPrimaryContainer,
      secondary: AppColors.lightSecondary,
      onSecondary: AppColors.lightOnSecondary,
      secondaryContainer: AppColors.lightSecondaryContainer,
      onSecondaryContainer: AppColors.lightOnSecondaryContainer,
      surface: AppColors.lightSurface,
      surfaceContainer: AppColors.lightSurfaceContainer,
      surfaceContainerLow: AppColors.lightSurfaceContainerLow,
      surfaceContainerHigh: AppColors.lightSurfaceContainerHigh,
      onSurface: AppColors.lightOnSurface,
      onSurfaceVariant: AppColors.lightOnSurfaceVariant,
      outline: AppColors.lightOutline,
      outlineVariant: AppColors.lightOutlineVariant,
      error: AppColors.error,
      onError: AppColors.onError,
    ),
    background: AppColors.lightBackground,
  );

  static final ThemeData darkTheme = _build(
    const ColorScheme.dark(
      primary: AppColors.darkPrimary,
      onPrimary: AppColors.darkOnPrimary,
      primaryContainer: AppColors.darkPrimaryContainer,
      onPrimaryContainer: AppColors.darkOnPrimaryContainer,
      secondary: AppColors.darkSecondary,
      onSecondary: AppColors.darkOnSecondary,
      secondaryContainer: AppColors.darkSecondaryContainer,
      onSecondaryContainer: AppColors.darkOnSecondaryContainer,
      surface: AppColors.darkSurface,
      surfaceContainer: AppColors.darkSurfaceContainer,
      surfaceContainerLow: AppColors.darkSurfaceContainerLow,
      surfaceContainerHigh: AppColors.darkSurfaceContainerHigh,
      onSurface: AppColors.darkOnSurface,
      onSurfaceVariant: AppColors.darkOnSurfaceVariant,
      outline: AppColors.darkOutline,
      outlineVariant: AppColors.darkOutlineVariant,
      error: AppColors.error,
      onError: AppColors.onError,
    ),
    background: AppColors.darkBackground,
  );

  static ThemeData _build(ColorScheme cs, {required Color background}) {
    final textTheme = TextTheme(
      displayLarge: AppTypography.displayLarge,
      headlineLarge: AppTypography.headlineLarge,
      headlineMedium: AppTypography.headlineMedium,
      titleMedium: AppTypography.titleMedium,
      bodyLarge: AppTypography.bodyMedium.copyWith(fontSize: 16, height: 1.5),
      bodyMedium: AppTypography.bodyMedium,
      bodySmall: AppTypography.bodySmall,
      labelLarge: AppTypography.labelLarge,
      labelMedium: AppTypography.labelMedium,
      labelSmall: AppTypography.labelSmall,
    ).apply(bodyColor: cs.onSurface, displayColor: cs.onSurface);

    const cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(borderRadiusMd)),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: cs.brightness,
      colorScheme: cs,
      scaffoldBackgroundColor: background,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineMedium,
      ),
      // Cards sit on the (lighter/darker) container colour with a hairline
      // border so they stay visible against the scaffold in both themes.
      cardTheme: CardThemeData(
        color: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: cardShape.copyWith(side: BorderSide(color: cs.outlineVariant)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        indicatorColor: cs.primaryContainer,
        labelTextStyle: WidgetStatePropertyAll(textTheme.labelMedium),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(borderRadiusMd)),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(borderRadiusMd)),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      // Selected segments use the brand primary, matching the nav indicator
      // (Material's default is the secondary/green container).
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? cs.primaryContainer : null),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? cs.onPrimaryContainer : null),
        ),
      ),
      // AM/PM toggle defaults to the tertiary (green) container.
      timePickerTheme: TimePickerThemeData(
        dayPeriodColor: WidgetStateColor.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? cs.primaryContainer
                : Colors.transparent),
        dayPeriodTextColor: WidgetStateColor.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant),
      ),
      chipTheme: ChipThemeData(
        selectedColor: cs.primaryContainer,
        secondaryLabelStyle: TextStyle(color: cs.onPrimaryContainer),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}
