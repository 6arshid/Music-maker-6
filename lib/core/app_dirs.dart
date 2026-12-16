import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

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
  String get templates => p.join(support, 'Templates');
  String get logs => p.join(support, 'Logs');
  String get media => p.join(cache, 'Media');
  String get projects => p.join(documents, 'Projects');
  String get exports => p.join(documents, 'Exports');
  String get recordings => p.join(documents, 'Recordings');

  /// Narration takes made by the speech service.
  String get narration => p.join(documents, 'Narration');

  static const _app = 'Music Maker 6';

  /// The usual places for the platform, from the environment.
  static AppDirs fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    String? at(String key) => (env[key]?.isNotEmpty ?? false) ? env[key] : null;
    final home = at('USERPROFILE') ?? at('HOME') ?? Directory.systemTemp.path;
    final music = p.join(home, 'Music', _app);
    if (Platform.isWindows || env.containsKey('APPDATA')) {
      final roaming = at('APPDATA') ?? p.join(home, 'AppData', 'Roaming');
      final local = at('LOCALAPPDATA') ?? p.join(home, 'AppData', 'Local');
      return AppDirs(support: p.join(roaming, _app), cache: p.join(local, _app), documents: music);
    }
    if (Platform.isMacOS) {
      final lib = p.join(home, 'Library');
      return AppDirs(
        support: p.join(lib, 'Application Support', _app),
        cache: p.join(lib, 'Caches', _app),
        documents: music,
      );
    }
    const slug = 'music-maker-6';
    return AppDirs(
      support: p.join(at('XDG_DATA_HOME') ?? p.join(home, '.local', 'share'), slug),
      cache: p.join(at('XDG_CACHE_HOME') ?? p.join(home, '.cache'), slug),
      documents: music,
    );
  }
}

/// Overridden in tests with folders under a temporary directory.
final appDirsProvider = Provider<AppDirs>((ref) => AppDirs.fromEnvironment());
