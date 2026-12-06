import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/theme/theme_mode_store.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps the mode in a field; [failing] makes every call throw.
class _MemoryStore implements ThemeModeStore {
  _MemoryStore([this.saved]);

  ThemeMode? saved;
  bool failing = false;

  @override
  Future<ThemeMode?> read() async {
    if (failing) throw StateError('storage unavailable');
    return saved;
  }

  @override
  Future<void> write(ThemeMode mode) async {
    if (failing) throw StateError('storage unavailable');
    saved = mode;
  }
}

void main() {
  tearDown(AppThemes.resetThemeModeForTest);

  test('nothing saved: the app follows the device', () async {
    await AppThemes.restoreThemeMode(_MemoryStore());

    expect(AppThemes.themeMode, ThemeMode.system);
  });

  test('a saved choice is applied on restore', () async {
    await AppThemes.restoreThemeMode(_MemoryStore(ThemeMode.dark));

    expect(AppThemes.themeMode, ThemeMode.dark);
  });

  test('setThemeMode switches the app and saves the choice', () async {
    final store = _MemoryStore();
    await AppThemes.restoreThemeMode(store);

    await AppThemes.setThemeMode(ThemeMode.light);

    expect(AppThemes.themeModeValue.value, ThemeMode.light);
    expect(store.saved, ThemeMode.light);
  });

  test('broken storage never stops the switch', () async {
    final store = _MemoryStore()..failing = true;
    await AppThemes.restoreThemeMode(store);

    await AppThemes.setThemeMode(ThemeMode.dark);

    expect(AppThemes.themeMode, ThemeMode.dark);
  });
}
