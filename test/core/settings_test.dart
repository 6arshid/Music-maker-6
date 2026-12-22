import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> container(Map<String, Object> initial) async {
    SharedPreferences.setMockInitialValues(initial);
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    return c;
  }

  test('defaults: English, dark, 100 %', () async {
    final c = await container({});
    final s = c.read(settingsProvider);
    expect(s.languageCode, 'en');
    expect(s.theme, ThemePref.dark);
    expect(s.uiScale, 1.0);
    expect(s.shellDirection, TextDirection.ltr);
  });

  test('choices persist across restarts', () async {
    final c = await container({});
    final n = c.read(settingsProvider.notifier);
    n.setLanguage('fa');
    n.setTheme(ThemePref.system);
    n.setUiScale(1.27);
    n.setLatinDigitsInDisplays(true);
    final prefs = c.read(sharedPreferencesProvider);

    final c2 = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(c2.dispose);
    final s = c2.read(settingsProvider);
    expect(s.languageCode, 'fa');
    expect(s.shellDirection, TextDirection.rtl);
    expect(s.theme, ThemePref.system);
    expect(s.uiScale, 1.25); // snapped to 5 % steps
    expect(s.latinDigitsInDisplays, isTrue);
  });

  test('scale is limited to 80–150 % and bad stored values are ignored', () async {
    final c = await container({'settings.uiScale': 9.0, 'settings.language': 'xx', 'settings.theme': 'neon'});
    final s = c.read(settingsProvider);
    expect(s.uiScale, 1.5);
    expect(s.languageCode, 'en');
    expect(s.theme, ThemePref.dark);
    c.read(settingsProvider.notifier).setUiScale(0.1);
    expect(c.read(settingsProvider).uiScale, 0.8);
  });

  test('quick toggle flips the effective brightness', () async {
    final c = await container({});
    final n = c.read(settingsProvider.notifier);
    n.toggleDarkLight(Brightness.dark);
    expect(c.read(settingsProvider).theme, ThemePref.light);
    n.toggleDarkLight(Brightness.light);
    expect(c.read(settingsProvider).theme, ThemePref.dark);
  });
}
