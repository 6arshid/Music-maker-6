import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/settings/app_settings.dart';
import 'design/icon.dart';
import 'engine/engine_api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicenses();
  final results = await Future.wait([SharedPreferences.getInstance(), RustEngineApi.load(), precacheMm6Icons()]);
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(results[0] as SharedPreferences),
        engineApiProvider.overrideWithValue(results[1] as EngineApi),
      ],
      child: const Mm6App(),
    ),
  );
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
  });
}
