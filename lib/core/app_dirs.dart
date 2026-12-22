import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'fs.dart';
import 'os.dart';

/// Where the app keeps its files.
@immutable
class AppDirs {
  const AppDirs({required this.support, required this.cache, required this.documents});

  /// Small, per-user state: autosave, templates, the error log (Windows:
  /// %APPDATA%).
  final String support;

  /// Large, rebuildable data: media extracted from opened projects
  /// (Windows: %LOCALAPPDATA%).
  final String cache;

  /// The user's own files: projects, exports, recordings, narration
  /// (Music folder).
  final String documents;

  String get autosave => p.join(support, 'Autosave');

  /// The history of every project (Time Travel), one folder per project.
  String get versions => p.join(support, 'Versions');
  String get templates => p.join(support, 'Templates');
  String get logs => p.join(support, 'Logs');
  String get media => p.join(cache, 'Media');
  String get projects => p.join(documents, 'Projects');
  String get exports => p.join(documents, 'Exports');
  String get recordings => p.join(documents, 'Recordings');

  /// Parts and samples the generators rendered to audio (with their MIDI).
  String get generated => p.join(documents, 'Generated');

  /// Files a web page was given from the visitor's computer.
  String get uploads => p.join(documents, 'Uploads');

  /// Narration takes made by the speech service.
  String get narration => p.join(documents, 'Narration');

  /// Files of any kind for the user's other devices.
  String get shared => p.join(documents, 'Shared');

  /// What another device has replaced or deleted, for a month.
  String get olderVersions => p.join(documents, 'Older versions');

  /// The name of the app's folders.
  static const name = 'Edner records 6';

  /// The same, where folder names are lower case (Linux).
  static const slug = 'edner-records-6';

  /// In a browser: folders of the file system the browser keeps for the
  /// page (see `fs.dart`), all under `/mm6`.
  static const web = AppDirs(support: '/mm6/Support', cache: '/mm6/Cache', documents: '/mm6/$name');

  /// The places on this device. Apps on phones are told theirs by the
  /// system. On Android the music lies where a computer can see it through a
  /// cable. [app] and [appSlug] name the app's folders; others than [name]
  /// only to find the folders of the app's earlier name (`former_name.dart`).
  static Future<AppDirs> find({String app = name, String appSlug = slug}) async {
    if (onWeb) return app == name ? web : AppDirs(support: web.support, cache: web.cache, documents: '/mm6/$app');
    if (!Os.isAndroid && !Os.isIOS) return fromEnvironment(null, app, appSlug);
    final support = await getApplicationSupportDirectory();
    final cache = await getApplicationCacheDirectory();
    final open = Os.isAndroid ? await getExternalStorageDirectory() : null;
    final documents = open ?? await getApplicationDocumentsDirectory();
    return AppDirs(support: support.path, cache: cache.path, documents: p.join(documents.path, app));
  }

  /// The usual places for the platform, from the environment.
  static AppDirs fromEnvironment([Map<String, String>? environment, String app = name, String appSlug = slug]) {
    final env = environment ?? Os.environment;
    String? at(String key) => (env[key]?.isNotEmpty ?? false) ? env[key] : null;
    final home = at('USERPROFILE') ?? at('HOME') ?? fs.systemTempDirectory.path;
    final music = p.join(home, 'Music', app);
    if (Os.isWindows || env.containsKey('APPDATA')) {
      final roaming = at('APPDATA') ?? p.join(home, 'AppData', 'Roaming');
      final local = at('LOCALAPPDATA') ?? p.join(home, 'AppData', 'Local');
      return AppDirs(support: p.join(roaming, app), cache: p.join(local, app), documents: music);
    }
    if (Os.isMacOS) {
      final lib = p.join(home, 'Library');
      return AppDirs(
        support: p.join(lib, 'Application Support', app),
        cache: p.join(lib, 'Caches', app),
        documents: music,
      );
    }
    return AppDirs(
      support: p.join(at('XDG_DATA_HOME') ?? p.join(home, '.local', 'share'), appSlug),
      cache: p.join(at('XDG_CACHE_HOME') ?? p.join(home, '.cache'), appSlug),
      documents: music,
    );
  }
}

/// Overridden in tests with folders under a temporary directory, and on
/// phones, where only the system knows them.
final appDirsProvider = Provider<AppDirs>((ref) => AppDirs.fromEnvironment());
