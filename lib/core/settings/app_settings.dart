import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../digits.dart';

enum ThemePref { dark, light, system }

@immutable
class AppSettings {
  const AppSettings({
    this.languageCode = 'en',
    this.theme = ThemePref.dark,
    this.uiScale = 1.0,
    this.highContrast = false,
    this.latinDigitsInDisplays = false,
    this.autosaveMinutes = 2,
  });

  final String languageCode;
  final ThemePref theme;

  /// Whole-interface zoom, 0.8 – 1.5.
  final double uiScale;

  /// Stronger texts and lines. They are also used while Windows has a
  /// contrast theme, whatever is set here.
  final bool highContrast;

  /// Persian UI only: keep Latin digits in time/tempo displays.
  final bool latinDigitsInDisplays;

  /// How often unsaved work is written for crash recovery; 0 = never.
  final int autosaveMinutes;

  static const autosaveChoices = [0, 1, 2, 5, 10];

  static const minScale = 0.8;
  static const maxScale = 1.5;
  static const supportedLanguages = ['en', 'fa'];

  Locale get locale => Locale(languageCode);
  bool get isPersian => languageCode == 'fa';
  TextDirection get shellDirection => isPersian ? TextDirection.rtl : TextDirection.ltr;

  /// Digits for general UI text.
  String uiDigits(String s) => Digits.localize(s, languageCode);

  /// Digits for seven-segment / time readouts.
  String displayDigits(String s) => isPersian && !latinDigitsInDisplays ? Digits.toPersian(s) : s;

  AppSettings copyWith({
    String? languageCode,
    ThemePref? theme,
    double? uiScale,
    bool? highContrast,
    bool? latinDigitsInDisplays,
    int? autosaveMinutes,
  }) => AppSettings(
    languageCode: languageCode ?? this.languageCode,
    theme: theme ?? this.theme,
    uiScale: uiScale ?? this.uiScale,
    highContrast: highContrast ?? this.highContrast,
    latinDigitsInDisplays: latinDigitsInDisplays ?? this.latinDigitsInDisplays,
    autosaveMinutes: autosaveMinutes ?? this.autosaveMinutes,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.languageCode == languageCode &&
      other.theme == theme &&
      other.uiScale == uiScale &&
      other.highContrast == highContrast &&
      other.latinDigitsInDisplays == latinDigitsInDisplays &&
      other.autosaveMinutes == autosaveMinutes;

  @override
  int get hashCode => Object.hash(languageCode, theme, uiScale, highContrast, latinDigitsInDisplays, autosaveMinutes);
}

/// Overridden in main() with the instance loaded before runApp.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('sharedPreferencesProvider must be overridden'),
);

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _kLang = 'settings.language';
  static const _kTheme = 'settings.theme';
  static const _kScale = 'settings.uiScale';
  static const _kContrast = 'settings.highContrast';
  static const _kLatinDigits = 'settings.latinDigitsInDisplays';
  static const _kAutosave = 'settings.autosaveMinutes';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final p = ref.watch(sharedPreferencesProvider);
    final lang = p.getString(_kLang);
    final themeName = p.getString(_kTheme);
    return AppSettings(
      languageCode: AppSettings.supportedLanguages.contains(lang) ? lang! : 'en',
      theme: ThemePref.values.firstWhere((t) => t.name == themeName, orElse: () => ThemePref.dark),
      uiScale: (p.getDouble(_kScale) ?? 1.0).clamp(AppSettings.minScale, AppSettings.maxScale),
      highContrast: p.getBool(_kContrast) ?? false,
      latinDigitsInDisplays: p.getBool(_kLatinDigits) ?? false,
      autosaveMinutes: switch (p.getInt(_kAutosave)) {
        final m? when AppSettings.autosaveChoices.contains(m) => m,
        _ => const AppSettings().autosaveMinutes,
      },
    );
  }

  void setLanguage(String code) {
    if (!AppSettings.supportedLanguages.contains(code)) return;
    state = state.copyWith(languageCode: code);
    _prefs.setString(_kLang, code);
  }

  void setTheme(ThemePref theme) {
    state = state.copyWith(theme: theme);
    _prefs.setString(_kTheme, theme.name);
  }

  /// Quick toggle from the transport bar: flips the *effective* brightness.
  void toggleDarkLight(Brightness effective) =>
      setTheme(effective == Brightness.dark ? ThemePref.light : ThemePref.dark);

  void setUiScale(double scale) {
    final s = (scale * 20).round() / 20; // 5 % steps
    final clamped = s.clamp(AppSettings.minScale, AppSettings.maxScale).toDouble();
    state = state.copyWith(uiScale: clamped);
    _prefs.setDouble(_kScale, clamped);
  }

  void setHighContrast(bool value) {
    state = state.copyWith(highContrast: value);
    _prefs.setBool(_kContrast, value);
  }

  void setLatinDigitsInDisplays(bool value) {
    state = state.copyWith(latinDigitsInDisplays: value);
    _prefs.setBool(_kLatinDigits, value);
  }

  void setAutosaveMinutes(int minutes) {
    if (!AppSettings.autosaveChoices.contains(minutes)) return;
    state = state.copyWith(autosaveMinutes: minutes);
    _prefs.setInt(_kAutosave, minutes);
  }
}
