import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/app_dirs.dart';
import 'core/error_log.dart';
import 'core/fs.dart';
import 'core/settings/app_settings.dart';
import 'engine/audio_device.dart';
import 'engine/live_input.dart';
import 'engine/engine_api.dart';
import 'features/project/former_name.dart';
import 'features/project/project_lifecycle.dart';
import 'features/workspace/saved_layout.dart';
import 'services/file_dialogs.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // In a browser: the files of earlier visits.
  await openFileSystem();
  final dirs = await AppDirs.find();
  // The first start after the new name: the folders of "Music Maker 6" are
  // copied before anything reads them (the settings file among them).
  final moved = carryOverFolders(await formerFolders(dirs));
  final errors = ErrorLog(dirs.logs)..attach();
  registerBundledLicenses();
  final results = await Future.wait([SharedPreferences.getInstance(), RustEngineApi.load()]);
  final prefs = results[0] as SharedPreferences;
  await finishFormerMove(prefs, dirs, moved);
  await SavedLayout.placeWindow(prefs);
  final container = ProviderContainer(
    overrides: [
      appDirsProvider.overrideWithValue(dirs),
      errorLogProvider.overrideWithValue(errors),
      sharedPreferencesProvider.overrideWithValue(prefs),
      engineApiProvider.overrideWithValue(results[1] as EngineApi),
      // A project file given on the command line (opened with the app).
      startupFileProvider.overrideWithValue(args.where((a) => hasExtension(a, openableExtensions)).firstOrNull),
    ],
  );
  // Open the saved audio device in the background; the UI shows the status.
  unawaited(container.read(audioDeviceProvider.notifier).startSaved());
  unawaited(container.read(midiInputProvider.notifier).startSaved());
  runApp(UncontrolledProviderScope(container: container, child: const Mm6App()));
}

/// Licences of bundled assets and native code that the Dart package
/// scanner cannot see. Shown on the "Open-source licenses" page.
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (pkg, path) in const [
      ('Estedad (font)', 'assets/fonts/estedad/OFL.txt'),
      ('IBM Plex Sans Condensed (font)', 'assets/fonts/plex_condensed/OFL.txt'),
      ('IBM Plex Mono (font)', 'assets/fonts/plex_mono/OFL.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([pkg], await rootBundle.loadString(path));
    }
    // Rust crates linked into the audio engine (tool/collect_rust_licenses.py).
    final crates = jsonDecode(await rootBundle.loadString('assets/licenses/rust_crates.json')) as List<Object?>;
    for (final e in crates.cast<Map<String, Object?>>()) {
      yield LicenseEntryWithLineBreaks([
        for (final c in (e['crates']! as List).cast<String>()) '${c.split(' ').first} (Rust)',
      ], e['text']! as String);
    }
  });
}
