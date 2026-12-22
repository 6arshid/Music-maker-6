import 'dart:io';

import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/monotonic.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/about/about_dialog.dart';
import 'package:edner_records_6/features/project/project_lifecycle.dart';
import 'package:edner_records_6/features/settings/storage_settings.dart';
import 'package:edner_records_6/features/shortcuts/app_shortcuts.dart';
import 'package:edner_records_6/features/transport/system_stats.dart';
import 'package:edner_records_6/features/workspace/panel_focus.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/features/workspace/workspace_view.dart';
import 'package:edner_records_6/services/storage.dart';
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

/// The time of the test, which only its pumps move on: results do not depend
/// on how fast the computer is.
Duration Function() testClock() {
  final clock = TestWidgetsFlutterBinding.instance.clock;
  final start = clock.now();
  return () => clock.now().difference(start);
}

/// The full app with deterministic fakes for platform/native services.
///
/// [startup] runs what the app does when it starts (see
/// [startupTasksProvider]), in a folder the test should empty first.
Widget testApp(
  SharedPreferences prefs, {
  Widget? home,
  EngineApi? engine,
  bool startup = false,
  Future<StorageReport> Function(StorageQuery)? meter,
  List<Override> extraOverrides = const [],
}) => ProviderScope(
  overrides: [
    ...extraOverrides,
    sharedPreferencesProvider.overrideWithValue(prefs),
    monotonicProvider.overrideWithValue(testClock()),
    startupTasksProvider.overrideWithValue(startup),
    appDirsProvider.overrideWithValue(testDirs),
    engineApiProvider.overrideWithValue(engine ?? FakeEngineApi()),
    storageMeterProvider.overrideWithValue(meter ?? (_) async => const StorageReport()),
    memoryUsageProvider.overrideWith((ref) => Stream.value(312 * 1024 * 1024)),
    packageInfoProvider.overrideWith(
      (ref) async =>
          PackageInfo(appName: 'Edner records 6', packageName: 'edner_records_6', version: '1.0.0', buildNumber: '1'),
    ),
  ],
  child: home == null ? const Mm6App() : Mm6App(home: home),
);

/// One panel the way the app shows it: with its shortcuts, and the editor
/// windows over it. The panel must also be shown in the workspace for its
/// keys to work (the playlist and the Channel Rack are from the start).
Widget panelHome(PanelId id) => AppShortcuts(
  child: Material(
    type: MaterialType.transparency,
    child: Stack(
      children: [
        Positioned.fill(
          child: PanelFocus(
            id: id,
            child: PanelBody(id: id),
          ),
        ),
        const Positioned.fill(child: WindowLayer()),
      ],
    ),
  ),
);

/// The fonts must be loaded outside the fake-async zone.
Future<void> prepareAssets(WidgetTester tester) async {
  await tester.runAsync(loadAppFonts);
}

/// Gives work outside the fake-async zone (files, pictures) a moment of real
/// time, then settles.
Future<void> settleAll(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}
