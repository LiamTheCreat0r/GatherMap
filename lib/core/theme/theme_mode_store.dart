import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the light/dark choice is kept between launches.
///
/// A seam so tests can swap the device storage for a map.
abstract interface class ThemeModeStore {
  /// The saved mode, or `null` when the user never picked one.
  Future<ThemeMode?> read();

  Future<void> write(ThemeMode mode);
}

/// [ThemeModeStore] on the platform's key-value storage.
///
/// The plugin is only reached on the first [read] or [write], never at
/// construction.
class SharedPreferencesThemeModeStore implements ThemeModeStore {
  SharedPreferencesThemeModeStore();

  static const String _key = 'theme_mode';

  SharedPreferencesAsync? _prefs;
  SharedPreferencesAsync get _storage => _prefs ??= SharedPreferencesAsync();

  @override
  Future<ThemeMode?> read() async {
    final saved = await _storage.getString(_key);
    for (final mode in ThemeMode.values) {
      if (mode.name == saved) return mode;
    }
    return null;
  }

  @override
  Future<void> write(ThemeMode mode) => _storage.setString(_key, mode.name);
}
