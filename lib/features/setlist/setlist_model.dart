import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/background.dart';
import '../../core/fs.dart';
import '../../model/project.dart';
import '../../model/song_settings.dart';
import '../../services/zip_streams.dart';

/// Setlists: several songs (projects) in an order, for rehearsing or a
/// show, exported in one go. A setlist is a small JSON file
/// (`*.mm6set`) in `Edner records 6/Setlists`; it refers to the projects by
/// their path.

const String setlistExtension = 'mm6set';
const String setlistFormat = 'music-maker-6-setlist';

@immutable
class SetlistItem {
  const SetlistItem({required this.path, this.notes = '', this.pause = 2});

  /// The `.mm6` file.
  final String path;
  final String notes;

  /// Silence after the song in a combined export, seconds.
  final double pause;

  String get title => p.basenameWithoutExtension(path);

  SetlistItem copyWith({String? path, String? notes, double? pause}) =>
      SetlistItem(path: path ?? this.path, notes: notes ?? this.notes, pause: pause ?? this.pause);

  Map<String, Object?> toJson() => {'path': path, if (notes.isNotEmpty) 'notes': notes, 'pause': pause};

  static SetlistItem? fromJson(Object? j) {
    if (j is! Map || j['path'] is! String) return null;
    return SetlistItem(
      path: j['path'] as String,
      notes: j['notes'] as String? ?? '',
      pause: ((j['pause'] as num?)?.toDouble() ?? 2).clamp(0, 60),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SetlistItem && other.path == path && other.notes == notes && other.pause == pause;

  @override
  int get hashCode => Object.hash(path, notes, pause);
}

@immutable
class Setlist {
  const Setlist({required this.file, required this.name, this.items = const []});

  /// Where it is kept.
  final String file;
  final String name;
  final List<SetlistItem> items;

  Setlist copyWith({String? file, String? name, List<SetlistItem>? items}) =>
      Setlist(file: file ?? this.file, name: name ?? this.name, items: items ?? this.items);

  Map<String, Object?> toJson() => {
    'format': setlistFormat,
    'version': 1,
    'name': name,
    'items': [for (final i in items) i.toJson()],
  };

  static Setlist? fromJson(String file, Object? j) {
    if (j is! Map || j['format'] != setlistFormat) return null;
    return Setlist(
      file: file,
      name: j['name'] as String? ?? p.basenameWithoutExtension(file),
      items: List.unmodifiable([for (final i in (j['items'] as List? ?? const [])) ?SetlistItem.fromJson(i)]),
    );
  }

  /// A copy with item [from] moved to [to].
  Setlist moved(int from, int to) {
    final list = [...items];
    final it = list.removeAt(from);
    list.insert(to.clamp(0, list.length), it);
    return copyWith(items: List.unmodifiable(list));
  }
}

/// What a project file says about its song without opening it.
typedef SongFacts = ({double tempo, int beatsPerBar, double seconds, String? key});

/// Reads tempo, length and (when the song has a chord track) the first
/// chord of a `.mm6` file; null when it cannot be read.
Future<SongFacts?> peekSong(String path) => inBackground(() => peekSongSync(path));

@visibleForTesting
SongFacts? peekSongSync(String path) {
  try {
    if (!fs.file(path).existsSync()) return null;
    final input = zipInput(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final entry = archive.findFile('project.json');
      if (entry == null) return null;
      final doc = (jsonDecode(utf8.decode(entry.content)) as Map).cast<String, Object?>();
      final song = SongSettings.fromJson(doc['song']);
      final project = Project.fromJson((doc['project']! as Map).cast<String, Object?>());
      final barTicks = song.beatsPerBar * ppq * 4 ~/ song.beatUnit;
      final end = project.arrangement.end;
      final ticks = end == 0 ? project.pattern.lengthTicks : ((end + barTicks - 1) ~/ barTicks) * barTicks;
      final chords = project.arrangement.chords;
      return (
        tempo: song.tempo,
        beatsPerBar: song.beatsPerBar,
        seconds: ticks / (song.tempo * ppq / 60),
        key: chords.isEmpty ? null : chords.first.name(),
      );
    } finally {
      input.closeSync();
    }
  } on Object {
    return null;
  }
}

class SetlistStore {
  SetlistStore(this.dir);

  final String dir;

  Future<List<Setlist>> list() => inBackground(() {
    final d = fs.directory(dir);
    if (!d.existsSync()) return <Setlist>[];
    final out = <Setlist>[];
    for (final e in d.listSync()) {
      if (e is! File || p.extension(e.path).toLowerCase() != '.$setlistExtension') continue;
      try {
        final s = Setlist.fromJson(e.path, jsonDecode(e.readAsStringSync()));
        if (s != null) out.add(s);
      } on Object {
        // Not ours, or damaged: left alone.
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  });

  /// A new, empty setlist with a file name of its own.
  Setlist create(String name) {
    fs.directory(dir).createSync(recursive: true);
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    var file = p.join(dir, '${safe.isEmpty ? 'Setlist' : safe}.$setlistExtension');
    for (var i = 2; fs.file(file).existsSync(); i++) {
      file = p.join(dir, '$safe $i.$setlistExtension');
    }
    final s = Setlist(file: file, name: name.trim().isEmpty ? 'Setlist' : name.trim());
    save(s);
    return s;
  }

  void save(Setlist s) {
    final f = fs.file(s.file);
    f.parent.createSync(recursive: true);
    final tmp = fs.file('${s.file}.tmp')
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(s.toJson()), flush: true);
    tmp.renameSync(s.file);
  }

  void delete(Setlist s) {
    final f = fs.file(s.file);
    if (f.existsSync()) f.deleteSync();
  }
}

final setlistStoreProvider = Provider<SetlistStore>(
  (ref) => SetlistStore(p.join(ref.read(appDirsProvider).documents, 'Setlists')),
);

/// The setlist being worked through, and its song that is open.
typedef ActiveSetlist = ({Setlist setlist, int index});

final activeSetlistProvider = NotifierProvider<ActiveSetlistNotifier, ActiveSetlist?>(ActiveSetlistNotifier.new);

class ActiveSetlistNotifier extends Notifier<ActiveSetlist?> {
  @override
  ActiveSetlist? build() => null;

  void set(ActiveSetlist? a) => state = a;
}
