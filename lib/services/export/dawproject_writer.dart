import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import '../../model/media.dart';
import '../../model/project.dart';
import '../../model/song_settings.dart';

/// Writes a song as a DAWproject file (`.dawproject`), the open format that
/// Bitwig Studio, Studio One, Cubase and others read: a ZIP file with
/// `project.xml`, `metadata.xml` and the sounds of the audio clips.
///
/// What goes over: tempo and time signature, one instrument track per
/// channel with its notes (pattern clips become looping note clips), one
/// audio track per playlist track with audio (clips with their offset,
/// length, fades and stretch as warp points), track volume, pan and mute,
/// markers and muted clips. Our own instruments and effects are not part
/// of the format: the tracks arrive without them, and [DawExportReport]
/// says so.

class DawExportReport {
  final notes = <String>[];
  int embedded = 0;
  final missing = <String>[];
}

class _Xml {
  final _b = StringBuffer();
  int _depth = 0;

  static String esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  String _attrs(Map<String, Object?> a) => [
    for (final e in a.entries)
      if (e.value != null) ' ${e.key}="${esc(e.value is double ? _num(e.value! as double) : '${e.value}')}"',
  ].join();

  static String _num(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e15) return v.toStringAsFixed(1);
    return v.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
  }

  void open(String name, [Map<String, Object?> a = const {}]) {
    _b.writeln('${'  ' * _depth}<$name${_attrs(a)}>');
    _depth++;
  }

  void close(String name) {
    _depth--;
    _b.writeln('${'  ' * _depth}</$name>');
  }

  void leaf(String name, [Map<String, Object?> a = const {}]) => _b.writeln('${'  ' * _depth}<$name${_attrs(a)}/>');

  void text(String name, String value) => _b.writeln('${'  ' * _depth}<$name>${esc(value)}</$name>');

  @override
  String toString() => _b.toString();
}

/// Builds the archive in memory and writes it to [path].
DawExportReport writeDawProject(String path, Project project, SongSettings song, {String title = '', String app = ''}) {
  final report = DawExportReport();
  final archive = Archive();
  final x = _Xml();
  var nextId = 0;
  String id(String what) => '$what${nextId++}';
  double beats(num ticks) => ticks / ppq;

  x._b.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
  x.open('Project', {'version': '1.0'});
  x.leaf('Application', {'name': 'Edner records 6', 'version': app.isEmpty ? '1.0' : app});
  x.open('Transport');
  x.leaf('Tempo', {'unit': 'bpm', 'value': song.tempo, 'min': 20.0, 'max': 999.0, 'id': 'tempo', 'name': 'Tempo'});
  x.leaf('TimeSignature', {'numerator': song.beatsPerBar, 'denominator': song.beatUnit, 'id': 'signature'});
  x.close('Transport');

  // ---- Structure: master, one track per channel, one per audio track.
  final a = project.arrangement;
  final master = 'master-channel';
  x.open('Structure');
  x.open('Track', {'contentType': 'audio notes', 'loaded': 'true', 'id': 'master', 'name': 'Master'});
  x.open('Channel', {'audioChannels': 2, 'role': 'master', 'solo': 'false', 'id': master});
  final m = project.mixer[0];
  x.leaf('Mute', {'value': m.mute ? 'true' : 'false', 'id': id('m')});
  x.leaf('Pan', {'max': 1.0, 'min': 0.0, 'unit': 'normalized', 'value': (m.pan + 1) / 2, 'id': id('p')});
  x.leaf('Volume', {'max': 2.0, 'min': 0.0, 'unit': 'linear', 'value': _gain(m.volume), 'id': id('v')});
  x.close('Channel');
  x.close('Track');

  final channelTrack = <int, String>{};
  for (final c in project.channels) {
    final t = 'ch${c.id}';
    channelTrack[c.id] = t;
    x.open('Track', {'contentType': 'notes', 'loaded': 'true', 'id': t, 'name': c.name, 'color': _hex(c.color)});
    x.open('Channel', {
      'audioChannels': 2,
      'destination': master,
      'role': 'regular',
      'solo': c.params.solo ? 'true' : 'false',
      'id': '$t-channel',
    });
    x.leaf('Mute', {'value': c.params.mute ? 'true' : 'false', 'id': id('m')});
    x.leaf('Pan', {'max': 1.0, 'min': 0.0, 'unit': 'normalized', 'value': (c.params.pan + 1) / 2, 'id': id('p')});
    x.leaf('Volume', {'max': 2.0, 'min': 0.0, 'unit': 'linear', 'value': _gain(c.params.volume), 'id': id('v')});
    x.close('Channel');
    x.close('Track');
  }
  final audioTracks = {
    for (final c in a.clips)
      if (c.isAudio) c.trackId,
  };
  final audioTrack = <int, String>{};
  for (final tr in a.tracks) {
    if (!audioTracks.contains(tr.id)) continue;
    final t = 'tr${tr.id}';
    audioTrack[tr.id] = t;
    x.open('Track', {'contentType': 'audio', 'loaded': 'true', 'id': t, 'name': tr.name, 'color': _hex(tr.color)});
    x.open('Channel', {
      'audioChannels': 2,
      'destination': master,
      'role': 'regular',
      'solo': tr.solo ? 'true' : 'false',
      'id': '$t-channel',
    });
    x.leaf('Mute', {'value': tr.mute ? 'true' : 'false', 'id': id('m')});
    x.leaf('Pan', {'max': 1.0, 'min': 0.0, 'unit': 'normalized', 'value': 0.5, 'id': id('p')});
    x.leaf('Volume', {'max': 2.0, 'min': 0.0, 'unit': 'linear', 'value': 1.0, 'id': id('v')});
    x.close('Channel');
    x.close('Track');
  }
  x.close('Structure');

  // ---- Arrangement.
  x.open('Arrangement', {'id': 'arrangement'});
  x.open('Lanes', {'timeUnit': 'beats', 'id': id('lanes')});

  // Notes: for every channel, the pattern clips that hold notes of it.
  for (final c in project.channels) {
    final clips = [
      for (final clip in a.clips)
        if (clip.isPattern && (project.patternById(clip.patternId)?.notesOf(c.id).isNotEmpty ?? false)) clip,
    ];
    if (clips.isEmpty) continue;
    x.open('Lanes', {'track': channelTrack[c.id], 'id': id('lanes')});
    x.open('Clips', {'id': id('clips')});
    for (final clip in clips) {
      final pat = project.patternById(clip.patternId)!;
      final loop = beats(pat.lengthTicks);
      x.open('Clip', {
        'time': beats(clip.start),
        'duration': beats(clip.length),
        'playStart': beats(clip.offset),
        'loopStart': 0.0,
        'loopEnd': loop,
        'name': pat.name,
        if (clip.muted) 'enable': 'false',
      });
      x.open('Notes', {'id': id('notes')});
      for (final n in pat.notesOf(c.id)) {
        x.leaf('Note', {
          'time': beats(n.start),
          'duration': beats(n.length),
          'channel': 0,
          'key': n.key,
          'vel': n.velocity,
          'rel': n.velocity,
        });
      }
      x.close('Notes');
      x.close('Clip');
    }
    x.close('Clips');
    x.close('Lanes');
  }
  final patternOnly = project.channels.every(
    (c) => !a.clips.any(
      (clip) => clip.isPattern && (project.patternById(clip.patternId)?.notesOf(c.id).isNotEmpty ?? false),
    ),
  );
  if (patternOnly && project.pattern.lengthTicks > 0) {
    report.notes.add('pattern');
  }

  // Audio clips.
  final names = <String, String>{};
  for (final tr in a.tracks) {
    final t = audioTrack[tr.id];
    if (t == null) continue;
    x.open('Lanes', {'track': t, 'id': id('lanes')});
    x.open('Clips', {'id': id('clips')});
    for (final clip in a.clips.where((c) => c.isAudio && c.trackId == tr.id)) {
      final sample = clip.sampleId ?? '';
      if (!sample.startsWith(fileScheme)) {
        report.notes.add('builtin:${clip.name}');
        continue;
      }
      final file = sample.substring(fileScheme.length);
      final entry = names[file] ??= () {
        final f = fs.file(file);
        if (!f.existsSync()) {
          report.missing.add(file);
          return '';
        }
        final bytes = f.readAsBytesSync();
        var name = 'audio/${p.basename(file)}';
        for (var i = 2; archive.findFile(name) != null; i++) {
          name = 'audio/${p.basenameWithoutExtension(file)} $i${p.extension(file)}';
        }
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
        report.embedded++;
        return name;
      }();
      if (entry.isEmpty) continue;
      final length = beats(clip.length);
      final from = clip.sourceOffset;
      final to = from + clip.sourceSeconds(clip.length, song.tempo);
      x.open('Clip', {
        'time': beats(clip.start),
        'duration': length,
        'playStart': 0.0,
        'name': clip.name,
        'fadeTimeUnit': 'beats',
        'fadeInTime': beats(clip.fadeIn),
        'fadeOutTime': beats(clip.fadeOut),
        if (clip.muted) 'enable': 'false',
      });
      x.open('Warps', {'timeUnit': 'beats', 'contentTimeUnit': 'seconds', 'id': id('warps')});
      x.open('Audio', {
        'algorithm': clip.mode == StretchMode.resample ? 'repitch' : 'stretch',
        'channels': 2,
        'sampleRate': 44100,
        'duration': to,
        'id': id('audio'),
      });
      x.leaf('File', {'path': entry});
      x.close('Audio');
      x.leaf('Warp', {'time': 0.0, 'contentTime': from});
      x.leaf('Warp', {'time': length, 'contentTime': to});
      x.close('Warps');
      x.close('Clip');
      if (clip.pitch != 0 && clip.mode != StretchMode.resample) report.notes.add('pitch:${clip.name}');
      if (clip.gainDb != 0) report.notes.add('gain:${clip.name}');
    }
    x.close('Clips');
    x.close('Lanes');
  }
  x.close('Lanes');

  if (a.markers.isNotEmpty) {
    x.open('Markers', {'timeUnit': 'beats'});
    for (final mk in a.markers) {
      x.leaf('Marker', {'time': beats(mk.tick), 'name': mk.name});
    }
    x.close('Markers');
  }
  x.close('Arrangement');
  x.close('Project');

  if (a.clips.any((c) => c.isAutomation)) report.notes.add('automation');
  if (project.channels.isNotEmpty) report.notes.add('instruments');
  if (project.mixer.inserts.any((i) => i.slots.any((s) => s != null))) report.notes.add('effects');

  final meta = _Xml();
  meta._b.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
  meta.open('MetaData');
  if (title.isNotEmpty) meta.text('Title', title);
  meta.text('Comment', 'Made with Edner records 6');
  meta.close('MetaData');

  final projectXml = utf8.encode(x.toString());
  final metaXml = utf8.encode(meta.toString());
  archive
    ..addFile(ArchiveFile('project.xml', projectXml.length, projectXml))
    ..addFile(ArchiveFile('metadata.xml', metaXml.length, metaXml));
  final bytes = ZipEncoder().encode(archive);
  final out = fs.file('$path.part')..parent.createSync(recursive: true);
  out.writeAsBytesSync(bytes, flush: true);
  final dest = fs.file(path);
  if (dest.existsSync()) dest.deleteSync();
  out.renameSync(path);
  return report;
}

String _hex(int paletteIndex) {
  // Our palette lives in the theme; DAWproject wants a colour, so a
  // neutral one per index keeps tracks apart without copying the theme.
  const hues = ['#c8553d', '#d9a441', '#6a994e', '#3a7ca5', '#8d6a9f', '#b56576', '#5f7470', '#e07a5f'];
  return hues[paletteIndex.abs() % hues.length];
}

/// Linear gain of a volume knob or fader (the engine's `volume_to_gain`).
double _gain(double knob) => knob <= 0 ? 0 : math.pow(knob / unityVolume, 2).toDouble();
