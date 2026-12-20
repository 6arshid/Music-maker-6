import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/background.dart';
import '../../core/fs.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../model/song_settings.dart';
import '../plugins/plugin_state.dart';
import '../transport/transport_state.dart';
import 'document.dart';

/// Time Travel: the history of a project across sessions.
///
/// A version is the whole project as JSON with absolute file references
/// (like the autosave), one file per version in a folder per project:
/// `Versions/<key>/<ms>-<kind>.json`. A version is kept at every save and,
/// while the project changes, every few minutes. Old versions are thinned:
/// every version of the last day, one an hour for a week, one a day after
/// that, at most [VersionStore.maxVersions]. Restoring a version never
/// deletes the later ones.

const String versionFormat = 'music-maker-6-version';

enum VersionKind { saved, auto, restored }

@immutable
class VersionInfo {
  const VersionInfo({
    required this.file,
    required this.at,
    required this.kind,
    required this.hash,
    this.projectPath,
    this.bars = 0,
    this.tracks = 0,
    this.clips = 0,
    this.channels = 0,
    this.tempo = 0,
  });

  final String file;
  final DateTime at;
  final VersionKind kind;

  /// Of the project's JSON: equal projects have equal hashes.
  final String hash;
  final String? projectPath;
  final int bars;
  final int tracks;
  final int clips;
  final int channels;
  final double tempo;
}

/// A version, ready to hear or load.
typedef VersionContent = ({Project project, SongSettings song, VersionInfo info});

class VersionStore {
  VersionStore(this.root);

  final String root;
  static const maxVersions = 300;

  /// Folder name of a project: its file, or this session's untitled work.
  static String keyOf(String? path, String untitled) {
    if (path == null) return 'untitled-$untitled';
    final norm = p.normalize(path).toLowerCase();
    return 'p-${sha1.convert(utf8.encode(norm)).toString().substring(0, 16)}';
  }

  String dirOf(String key) => p.join(root, key);

  /// Writes a version unless the newest one holds the same project.
  Future<VersionInfo?> record(
    String key,
    Project project,
    SongSettings song, {
    required VersionKind kind,
    String? projectPath,
    DateTime? now,
  }) {
    final at = (now ?? DateTime.now()).toUtc();
    final dir = dirOf(key);
    return inBackground(() => recordSync(dir, project, song, kind: kind, projectPath: projectPath, at: at));
  }

  @visibleForTesting
  static VersionInfo? recordSync(
    String dir,
    Project project,
    SongSettings song, {
    required VersionKind kind,
    String? projectPath,
    required DateTime at,
  }) {
    final body = jsonEncode({'project': project.toJson(), 'song': song.toJson()});
    final hash = sha1.convert(utf8.encode(body)).toString();
    final d = fs.directory(dir)..createSync(recursive: true);
    final names = _namesSync(d.path);
    final newest = names.isEmpty ? null : _readHeader(p.join(d.path, names.first.name));
    if (newest != null && newest.hash == hash) {
      // Same music: a save after an automatic version only renames it.
      if (kind == VersionKind.saved && newest.kind == VersionKind.auto) {
        return _rewriteKind(newest, kind, projectPath);
      }
      return null;
    }
    final a = project.arrangement;
    final bar = song.beatsPerBar * ppq * 4 ~/ song.beatUnit;
    final info = <String, Object?>{
      'format': versionFormat,
      'version': 1,
      'at': at.toIso8601String(),
      'kind': kind.name,
      'hash': hash,
      'path': ?projectPath,
      'bars': bar <= 0 ? 0 : (a.end + bar - 1) ~/ bar,
      'tracks': a.tracks.where((t) => a.clips.any((c) => c.trackId == t.id)).length,
      'clips': a.clips.length,
      'channels': project.channels.length,
      'tempo': song.tempo,
    };
    final name = '${at.millisecondsSinceEpoch}-${kind.name}.json';
    final file = fs.file(p.join(d.path, name));
    final tmp = fs.file('${file.path}.tmp');
    tmp.writeAsStringSync(jsonEncode({...info, 'project': project.toJson(), 'song': song.toJson()}), flush: true);
    tmp.renameSync(file.path);
    _pruneSync(d.path, at);
    return _parseHeader(file.path, info);
  }

  static VersionInfo _rewriteKind(VersionInfo v, VersionKind kind, String? path) {
    final doc = (jsonDecode(fs.file(v.file).readAsStringSync()) as Map).cast<String, Object?>();
    doc['kind'] = kind.name;
    if (path != null) doc['path'] = path;
    final name = '${v.at.toUtc().millisecondsSinceEpoch}-${kind.name}.json';
    final target = p.join(p.dirname(v.file), name);
    fs.file('$target.tmp')
      ..writeAsStringSync(jsonEncode(doc), flush: true)
      ..renameSync(target);
    if (target != v.file) fs.file(v.file).deleteSync();
    return _parseHeader(target, doc)!;
  }

  /// The versions of [key], newest first.
  Future<List<VersionInfo>> list(String key) => inBackground(() => _listSync(dirOf(key)));

  static List<VersionInfo> _listSync(String dir) {
    final d = fs.directory(dir);
    if (!d.existsSync()) return const [];
    final out = <VersionInfo>[];
    for (final e in d.listSync()) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      final v = _readHeader(e.path);
      if (v != null) out.add(v);
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  static VersionInfo? _readHeader(String path) {
    try {
      final doc = jsonDecode(fs.file(path).readAsStringSync());
      if (doc is! Map) return null;
      return _parseHeader(path, doc.cast<String, Object?>());
    } on Object {
      return null;
    }
  }

  static VersionInfo? _parseHeader(String path, Map<String, Object?> doc) {
    if (doc['format'] != versionFormat) return null;
    final at = DateTime.tryParse(doc['at'] as String? ?? '');
    if (at == null) return null;
    return VersionInfo(
      file: path,
      at: at.toLocal(),
      kind: VersionKind.values.asNameMap()[doc['kind']] ?? VersionKind.auto,
      hash: doc['hash'] as String? ?? '',
      projectPath: doc['path'] as String?,
      bars: (doc['bars'] as num?)?.toInt() ?? 0,
      tracks: (doc['tracks'] as num?)?.toInt() ?? 0,
      clips: (doc['clips'] as num?)?.toInt() ?? 0,
      channels: (doc['channels'] as num?)?.toInt() ?? 0,
      tempo: (doc['tempo'] as num?)?.toDouble() ?? 0,
    );
  }

  /// Reads a version. Throws when its file cannot be read.
  Future<VersionContent> read(VersionInfo v) => inBackground(() {
    final doc = (jsonDecode(fs.file(v.file).readAsStringSync()) as Map).cast<String, Object?>();
    return (
      project: Project.fromJson((doc['project']! as Map).cast<String, Object?>()),
      song: SongSettings.fromJson(doc['song']),
      info: v,
    );
  });

  /// Moves the versions of [from] to [to] (an untitled project was saved
  /// as a file).
  Future<void> adopt(String from, String to) => inBackground(() {
    final src = fs.directory(dirOf(from));
    if (!src.existsSync() || from == to) return;
    final dst = fs.directory(dirOf(to))..createSync(recursive: true);
    for (final e in src.listSync()) {
      if (e is File) e.renameSync(p.join(dst.path, p.basename(e.path)));
    }
    src.deleteSync(recursive: true);
  });

  static final _name = RegExp(r'^(\d+)-(saved|auto|restored)\.json$');

  /// Version files by name, newest first: time and kind without reading
  /// them.
  static List<({String name, DateTime at, VersionKind kind})> _namesSync(String dir) {
    final d = fs.directory(dir);
    if (!d.existsSync()) return const [];
    final out = <({String name, DateTime at, VersionKind kind})>[];
    for (final e in d.listSync()) {
      final name = p.basename(e.path);
      final m = _name.firstMatch(name);
      if (e is! File || m == null) continue;
      out.add((
        name: name,
        at: DateTime.fromMillisecondsSinceEpoch(int.parse(m.group(1)!), isUtc: true),
        kind: VersionKind.values.byName(m.group(2)!),
      ));
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  /// Thins old versions out. Saved versions of the last week all stay.
  static void _pruneSync(String dir, DateTime now) {
    final all = _namesSync(dir);
    final keep = <String>{};
    final seen = <String>{};
    for (final v in all) {
      final age = now.difference(v.at);
      if (age < const Duration(days: 1) || (v.kind == VersionKind.saved && age < const Duration(days: 7))) {
        keep.add(v.name);
        continue;
      }
      final u = v.at;
      final slot = age < const Duration(days: 7)
          ? 'h${u.year}-${u.month}-${u.day}-${u.hour}'
          : 'd${u.year}-${u.month}-${u.day}';
      if (seen.add(slot)) keep.add(v.name);
    }
    final kept = all.where((v) => keep.contains(v.name)).take(maxVersions).map((v) => v.name).toSet();
    for (final v in all) {
      if (!kept.contains(v.name)) {
        try {
          fs.file(p.join(dir, v.name)).deleteSync();
        } on FileSystemException {
          // Next time.
        }
      }
    }
  }
}

final versionStoreProvider = Provider<VersionStore>((ref) => VersionStore(ref.read(appDirsProvider).versions));

/// Keeps versions of the open project: at every save and, while it
/// changes, every few minutes.
class VersionKeeper {
  VersionKeeper(this.ref);

  final Ref ref;
  final String untitled = '${DateTime.now().millisecondsSinceEpoch}';
  Timer? _timer;
  final List<ProviderSubscription<Object?>> _subs = [];
  ({int top, int generation, SongSettings song})? _recorded;
  int _untitledGeneration = -1;
  bool _busy = false;

  /// Minutes between automatic versions while the project changes.
  static const minutes = 5;

  /// The key of the open project.
  String get key => VersionStore.keyOf(ref.read(documentProvider).path, '$untitled-${_pn.generation}');

  ProjectNotifier get _pn => ref.read(projectProvider.notifier);

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(minutes: minutes), (_) => keep(VersionKind.auto));
    _subs.add(
      ref.listen<String?>(documentProvider.select((d) => d.path), (before, after) {
        // An untitled project got its file: its versions go with it.
        if (before == null && after != null && _untitledGeneration == _pn.generation) {
          ref
              .read(versionStoreProvider)
              .adopt(VersionStore.keyOf(null, '$untitled-${_pn.generation}'), VersionStore.keyOf(after, ''));
        }
      }),
    );
  }

  /// Keeps a version of the project as it is now, unless nothing changed
  /// since the last one.
  Future<VersionInfo?> keep(VersionKind kind) async {
    if (_busy) return null;
    final doc = ref.read(documentProvider);
    final song = ref.read(transportProvider.notifier).song;
    final mark = (top: _pn.history.topId, generation: _pn.generation, song: song);
    if (kind == VersionKind.auto && (mark == _recorded || !doc.dirty)) return null;
    _busy = true;
    try {
      final now = await withPluginSettings(ref, ref.read(projectProvider));
      if (doc.path == null) _untitledGeneration = _pn.generation;
      final v = await ref.read(versionStoreProvider).record(key, now.project, song, kind: kind, projectPath: doc.path);
      _recorded = mark;
      return v;
    } on Object {
      // A full disk: the next time tries again.
      return null;
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    for (final s in _subs) {
      s.close();
    }
  }
}

final versionKeeperProvider = Provider<VersionKeeper>((ref) {
  final k = VersionKeeper(ref);
  ref.onDispose(k.dispose);
  return k;
});

/// Listening to an old version: the project in the engine is swapped for
/// it until [VersionPreview.end], without touching the undo history.
class VersionPreview {
  VersionPreview(this.ref);

  final Ref ref;
  ({Project project, SongSettings song})? _saved;

  bool get active => _saved != null;

  void begin(VersionContent v) {
    final tn = ref.read(transportProvider.notifier);
    tn.stop();
    _saved ??= (project: ref.read(projectProvider), song: tn.song);
    ref.read(projectProvider.notifier).preview(v.project);
    tn.applySong(v.song);
    tn.setSongMode(true);
    tn.locateSong(0);
    tn.togglePlay();
  }

  void end() {
    final s = _saved;
    if (s == null) return;
    _saved = null;
    final tn = ref.read(transportProvider.notifier);
    tn.stop();
    ref.read(projectProvider.notifier).preview(s.project);
    tn.applySong(s.song);
  }
}

final versionPreviewProvider = Provider<VersionPreview>(VersionPreview.new);
