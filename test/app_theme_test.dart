import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:devora/themes/app_theme.dart';

void main() {
  group('AppTheme', () {
    test('lightTheme is properly defined', () {
      expect(AppTheme.lightTheme, isNotNull);
      expect(AppTheme.lightTheme.brightness, equals(Brightness.light));
      expect(AppTheme.lightTheme.scaffoldBackgroundColor, isNotNull);
    });

    test('darkTheme is properly defined', () {
      expect(AppTheme.darkTheme, isNotNull);
      expect(AppTheme.darkTheme.brightness, equals(Brightness.dark));
      expect(AppTheme.darkTheme.scaffoldBackgroundColor, isNotNull);
    });

    test('lightTheme colorScheme has all required colors', () {
      final colorScheme = AppTheme.lightTheme.colorScheme;
      expect(colorScheme.primary, isNotNull);
      expect(colorScheme.secondary, isNotNull);
      expect(colorScheme.error, isNotNull);
      expect(colorScheme.surface, isNotNull);
      expect(colorScheme.surfaceContainer, isNotNull);
    });

    test('darkTheme colorScheme has all required colors', () {
      final colorScheme = AppTheme.darkTheme.colorScheme;
      expect(colorScheme.primary, isNotNull);
      expect(colorScheme.secondary, isNotNull);
      expect(colorScheme.error, isNotNull);
      expect(colorScheme.surface, isNotNull);
      expect(colorScheme.surfaceContainer, isNotNull);
    });

    test('textTheme has all required styles', () {
      final textTheme = AppTheme.lightTheme.textTheme;
      expect(textTheme.displayLarge, isNotNull);
      expect(textTheme.headlineLarge, isNotNull);
      expect(textTheme.titleMedium, isNotNull);
      expect(textTheme.bodyMedium, isNotNull);
      expect(textTheme.labelLarge, isNotNull);
    });

    test('cards contrast with the scaffold in both themes', () {
      for (final t in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        expect(t.cardTheme.color, isNot(equals(t.scaffoldBackgroundColor)));
      }
    });

    test('border radius constants are defined', () {
      expect(AppTheme.borderRadiusSm, equals(6));
      expect(AppTheme.borderRadiusDefault, equals(8));
      expect(AppTheme.borderRadiusMd, equals(12));
      expect(AppTheme.borderRadiusLg, equals(16));
    });
  });
}