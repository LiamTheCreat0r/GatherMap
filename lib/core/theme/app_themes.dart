import 'package:material_ui/material_ui.dart';

import '../logging/logs.dart';
import 'custom_colors.dart';
import 'custom_text_styles.dart';
import 'theme_mode_store.dart';

extension ThemeContext on BuildContext {
  CustomColors get colors => Theme.of(this).extension<CustomColors>()!;
  CustomTextStyles get textStyles =>
      Theme.of(this).extension<CustomTextStyles>()!;
}

class AppThemes {
  static const Color primaryBrand = Color.fromARGB(255, 255, 128, 0);

  /// Current theme mode for the whole app.
  ///
  /// Starts on [ThemeMode.system] so the app follows the device setting until
  /// the user picks light or dark with [setThemeMode]. `MyApp` listens to it.
  static final ValueNotifier<ThemeMode> themeModeValue = ValueNotifier(
    ThemeMode.system,
  );

  /// Convenience getter for the current mode.
  static ThemeMode get themeMode => themeModeValue.value;

  static ThemeModeStore? _store;

  /// Applies the mode saved by an earlier launch and remembers [store] for
  /// [setThemeMode]. Called once from `main` before `runApp`.
  ///
  /// Never throws: unreadable storage just leaves the device setting on.
  static Future<void> restoreThemeMode(ThemeModeStore store) async {
    _store = store;
    try {
      final saved = await store.read();
      if (saved != null) themeModeValue.value = saved;
    } on Object catch (error, stack) {
      Logs.warning('Could not read the saved theme mode', error, stack);
    }
  }

  /// Forces the app to [mode] (light, dark, or back to system) and saves it
  /// for the next launch.
  static Future<void> setThemeMode(ThemeMode mode) async {
    themeModeValue.value = mode;
    try {
      await _store?.write(mode);
    } on Object catch (error, stack) {
      Logs.warning('Could not save the theme mode', error, stack);
    }
  }

  /// Test-only: forgets the store and goes back to the device setting.
  @visibleForTesting
  static void resetThemeModeForTest() {
    _store = null;
    themeModeValue.value = ThemeMode.system;
  }

  // Light theme
  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryBrand,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: CustomColors.light.mainBackgroundColor,
    extensions: <ThemeExtension<dynamic>>[
      CustomColors.light,
      CustomTextStyles.main,
    ],
  );

  // Dark theme
  static final ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryBrand,
      brightness: Brightness.dark,
    ),
    scaffoldBackgroundColor: CustomColors.dark.mainBackgroundColor,
    extensions: <ThemeExtension<dynamic>>[
      CustomColors.dark,
      CustomTextStyles.main,
    ],
  );
}
