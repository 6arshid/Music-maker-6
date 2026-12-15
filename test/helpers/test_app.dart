import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/app/app.dart';
import 'package:music_maker_6/core/app_dirs.dart';
import 'package:music_maker_6/core/settings/app_settings.dart';
import 'package:music_maker_6/design/icon.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/features/about/about_dialog.dart';
import 'package:music_maker_6/features/project/project_lifecycle.dart';
import 'package:music_maker_6/features/transport/system_stats.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool _fontsLoaded = false;

/// flutter_test renders with a placeholder font; load the real bundled
/// families so goldens show the actual typography.
Future<void> loadAppFonts() async {
  if (_fontsLoaded) return;
  const families = {
    'Estedad': [
      'assets/fonts/estedad/Estedad-Regular.ttf',
      'assets/fonts/estedad/Estedad-Medium.ttf',
      'assets/fonts/estedad/Estedad-SemiBold.ttf',
      'assets/fonts/estedad/Estedad-Bold.ttf',
    ],
    'PlexCondensed': [
      'assets/fonts/plex_condensed/IBMPlexSansCondensed-Regular.ttf',
      'assets/fonts/plex_condensed/IBMPlexSansCondensed-Medium.ttf',
      'assets/fonts/plex_condensed/IBMPlexSansCondensed-SemiBold.ttf',
    ],
    'PlexMono': [
      'assets/fonts/plex_mono/IBMPlexMono-Regular.ttf',
      'assets/fonts/plex_mono/IBMPlexMono-Medium.ttf',
      'assets/fonts/plex_mono/IBMPlexMono-SemiBold.ttf',
    ],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final f in e.value) {
      loader.addFont(rootBundle.load(f));
    }
    await loader.load();
  }
  _fontsLoaded = true;
}

Future<SharedPreferences> testPrefs({
  String lang = 'en',
  String theme = 'dark',
  Map<String, Object> more = const {},
}) async {
  SharedPreferences.setMockInitialValues({'settings.language': lang, 'settings.theme': theme, ...more});
  return SharedPreferences.getInstance();
}

/// App folders for widget tests: under the system temp folder, never the
/// user's own (only created when a test writes there).
final testDirs = AppDirs(
  support: '${Directory.systemTemp.path}/mm6_widget_tests/support',
  cache: '${Directory.systemTemp.path}/mm6_widget_tests/cache',
  documents: '${Directory.systemTemp.path}/mm6_widget_tests/docs',
);

/// The full app with deterministic fakes for platform/native services.
Widget testApp(SharedPreferences prefs, {Widget? home, EngineApi? engine, List<Override> extraOverrides = const []}) =>
    ProviderScope(
      overrides: [
        ...extraOverrides,
        sharedPreferencesProvider.overrideWithValue(prefs),
        startupTasksProvider.overrideWithValue(false),
        appDirsProvider.overrideWithValue(testDirs),
        engineApiProvider.overrideWithValue(engine ?? FakeEngineApi()),
        memoryUsageProvider.overrideWith((ref) => Stream.value(312 * 1024 * 1024)),
        packageInfoProvider.overrideWith(
          (ref) async =>
              PackageInfo(appName: 'Music Maker 6', packageName: 'music_maker_6', version: '1.0.0', buildNumber: '1'),
        ),
      ],
      child: home == null ? const Mm6App() : Mm6App(home: home),
    );

/// Fonts + icons must be loaded outside the fake-async zone.
Future<void> prepareAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await loadAppFonts();
    await precacheMm6Icons();
  });
}

/// Lets flutter_svg resolve cached pictures, then settles.
Future<void> settleSvgs(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}
