import 'package:coppelia/core/app_palette.dart';
import 'package:coppelia/core/theme.dart';
import 'package:coppelia/services/settings_store.dart';
import 'package:coppelia/state/theme_palette_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('system palette survives restarting the settings store', () async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStore().saveThemePaletteSource(ThemePaletteSource.system);
    expect(await SettingsStore().loadThemePaletteSource(),
        ThemePaletteSource.system);
  });

  for (final brightness in Brightness.values) {
    test('system $brightness colors reach controls, cards and gradients', () {
      final colors =
          ColorScheme.fromSeed(seedColor: Colors.green, brightness: brightness);
      final theme = brightness == Brightness.light
          ? CoppeliaTheme.lightTheme(systemColors: colors)
          : CoppeliaTheme.darkTheme(systemColors: colors);
      expect(theme.colorScheme, colors);
      expect(theme.scaffoldBackgroundColor, colors.surface);
      expect(
          theme.cardTheme.color,
          colors.surfaceContainer
              .withValues(alpha: brightness == Brightness.light ? 0.9 : 0.7));
      expect(theme.extension<CoppeliaPalette>()!.backgroundGradient, [
        colors.surface,
        colors.surfaceContainerLow,
        colors.surfaceContainer
      ]);
    });
  }

  test('unavailable system colors retain the chosen manual accent', () {
    final theme = CoppeliaTheme.lightTheme(accentColor: Colors.orange);
    expect(theme.colorScheme.primary,
        ColorScheme.fromSeed(seedColor: Colors.orange).primary);
  });
}
