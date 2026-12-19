import 'dart:convert';

import 'dart:math' as math;

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../../core/os.dart';
import '../../model/project.dart';
import '../project_file.dart' show extractMedia;
import '../zip_streams.dart';
import 'draft.dart';
import 'equivalents.dart';
import 'plugin_state.dart';
import 'reaper.dart' show TempoMap;
import 'samples.dart';
import 'xml.dart';

/// Reads a DAWproject file (`.dawproject`), the open format that several
/// programs write to pass songs on: a ZIP file of XML, sounds and plugin
/// settings. The sounds go to [mediaDir].
DraftSong readDawProject(String path, {required String mediaDir, List<String> libraries = const []}) {
  final input = zipInput(path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    final file = archive.findFile('project.xml');
    if (file == null) throw const FormatException('there is no project in it');
    final root = parseXml(_decode(file.content));
    if (root.name != 'Project') throw const FormatException('not a DAWproject file');
    return _Daw(root, archive, p.dirname(p.absolute(path)), mediaDir, libraries).read();
  } finally {
    input.closeSync();
  }
}

/// UTF-8, or UTF-16 when it says so at its start.
String _decode(List<int> b) {
  if (b.length > 2 && (b[0] == 0xFF && b[1] == 0xFE || b[0] == 0xFE && b[1] == 0xFF)) {
    final low = b[0] == 0xFF ? 0 : 1;
    return String.fromCharCodes([for (var i = 2; i + 1 < b.length; i += 2) b[i + low] | b[i + 1 - low] << 8]);
  }
  return utf8.decode(b, allowMalformed: true);
}

double? _num(String? s) {
  final v = double.tryParse(s ?? '');
  return v == null || !v.isFinite ? null : v;
}

extension on XmlNode {
  double n(String attribute, [double def = 0]) => _num(this[attribute]) ?? def;
  bool get yes => this['value'] == 'true' || this['value'] == '1';
}

typedef _Map = double Function(double value, String unit);
typedef _Target = ({DraftTarget target, _Map map, String unit, String name});

/// What a time is counted in.
enum _Unit {
  beats,
  seconds;

  static _Unit of(String? s, _Unit otherwise) => switch (s) {
    'beats' => beats,
    'seconds' => seconds,
    _ => otherwise,
  };
}

class _Track {
  _Track(this.name, this.insert);

  final String name;
  final DraftInsert insert;
  final List<DraftChannel> channels = [];
  DraftTrack? row;
}

/// A part of the song where something is shown, in quarter notes: [start]
/// in the song, [from] in what is shown.
typedef _Window = ({double start, double length, double from});

class _Daw {
  _Daw(this.root, this.archive, String folder, this.mediaDir, List<String> libraries) {
    samples = SampleFinder(song, folder, libraries: libraries);
    for (final x in root.descendants) {
      if (x['id'] case final id?) byId[id] = x;
    }
  }

  final XmlNode root;
  final Archive archive;
  final String mediaDir;
  final byId = <String, XmlNode>{};
  final song = DraftSong('DAWproject');
  late final SampleFinder samples;

  final tracks = <String, _Track>{};

  /// The inserts by the id of their channel, and every channel with its own.
  final inserts = <String, DraftInsert>{};
  final channels = <(XmlNode, DraftInsert)>[];
  final targets = <String, _Target>{};
  final sounds = <String, String?>{};

  /// Null when the tempo never changes.
  TempoMap? tempoMap;

  DraftSong read() {
    final transport = root.child('Transport');
    if (transport?.child('Tempo') case final x?) {
      song.tempo = x.n('value', 120).clamp(10, 1000).toDouble();
      _link(x, _tempo.target, _tempo.map, _tempo.name);
    }
    if (transport?.child('TimeSignature') case final x?) _signature(x);
    for (final x in root.child('Structure')?.children ?? const <XmlNode>[]) {
      _structure(x, null);
    }
    for (final (node, insert) in channels) {
      _route(node, insert);
    }
    if (root.child('Arrangement') case final x?) _arrangement(x);
    if (root.child('Scenes') case final x?) _scenes(x);
    return song;
  }

  late final _Target _tempo = (target: (owner: song, field: ''), map: _same, unit: 'bpm', name: 'Tempo');

  void _signature(XmlNode x) => song
    ..beatsPerBar = x.n('numerator', 4).round().clamp(1, 32)
    ..beatUnit = x.n('denominator', 4).round().clamp(1, 32);

  static String _join(String a, String b) => a.isEmpty || b.isEmpty ? '$a$b' : '$a: $b';

  // ---- Values -----------------------------------------------------------------------

  static double _same(double v, String unit) => v;

  static double _gain(double v, String unit) => switch (unit) {
    'decibel' => v <= -140 ? 0.0 : gainOfDb(v),
    'percent' => v / 100,
    _ => v,
  }.clamp(0.0, 16.0).toDouble();

  static double _pan(double v, String unit) => switch (unit) {
    'linear' => v,
    'percent' => v / 100,
    _ => v * 2 - 1,
  }.clamp(-1.0, 1.0).toDouble();

  static double _hz(double v, String unit) => switch (unit) {
    'semitones' => 440 * math.pow(2, (v - 69) / 12).toDouble(),
    'normalized' => 20 * math.pow(1000, v.clamp(0, 1)).toDouble(),
    _ => v,
  };

  static double _dbs(double v, String unit) => switch (unit) {
    'linear' || 'normalized' => dbOfGain(v),
    'percent' => dbOfGain(v / 100),
    _ => v,
  };

  static double _ms(double v, String unit) => unit == 'seconds' ? v * 1000 : v;

  /// As a part of what is above the threshold, or as `n : 1`.
  static double _ratio(double v, String unit) {
    final part = switch (unit) {
      'percent' => v / 100,
      'normalized' => v,
      _ => null,
    };
    return part == null ? v : (part >= 0.95 ? 20 : 1 / (1 - math.max(0, part)));
  }

  void _link(XmlNode x, DraftTarget target, _Map map, String name) {
    if (x['id'] case final id?) targets[id] = (target: target, map: map, unit: x['unit'] ?? '', name: name);
  }

  // ---- Mixer ------------------------------------------------------------------------

  void _structure(XmlNode x, DraftInsert? parent) {
    final name = x['name'] ?? '';
    if (x.name == 'Channel') {
      _channel(x, name, parent);
      return;
    }
    if (x.name != 'Track') return;
    final channel = x.child('Channel');
    final track = channel == null ? _Track(name, parent ?? song.master) : _channel(channel, name, parent);
    if (x['id'] case final id?) tracks[id] = track;
    for (final inner in x.all('Track')) {
      _structure(inner, channel == null ? parent : track.insert);
    }
  }

  _Track _channel(XmlNode c, String name, DraftInsert? parent) {
    final master = c['role'] == 'master' && !channels.any((x) => x.$2 == song.master);
    final insert = master ? song.master : DraftInsert(name);
    if (!master) {
      song.inserts.add(insert);
      // Unless it says where it goes.
      insert.routes = [DraftRoute(parent ?? song.master)];
    }
    if (c['id'] case final id?) inserts[id] = insert;
    channels.add((c, insert));
    insert.solo = c['solo'] == 'true';
    if (c.child('Volume') case final x?) {
      insert.gain = _gain(x.n('value', 1), x['unit'] ?? '');
      _link(x, (owner: insert, field: 'vol'), _gain, name);
    }
    if (c.child('Pan') case final x?) {
      insert.pan = _pan(x.n('value', x['unit'] == 'linear' ? 0 : 0.5), x['unit'] ?? '');
      _link(x, (owner: insert, field: 'pan'), _pan, name);
    }
    insert.mute = c.child('Mute')?.yes ?? false;
    final track = _Track(name, insert);
    _devices(c.child('Devices'), track, send: c['role'] == 'effect');
    return track;
  }

  void _route(XmlNode c, DraftInsert insert) {
    if (insert == song.master) return;
    final to = inserts[c['destination']];
    if (to != null && to != insert) insert.routes = [DraftRoute(to)];
    for (final s in c.child('Sends')?.all('Send') ?? const <XmlNode>[]) {
      final to = inserts[s['destination']];
      final volume = s.child('Volume');
      final level = _gain(volume?.n('value') ?? 0, volume?['unit'] ?? '');
      if (to == null || to == insert || level <= 0.0001 || !(s.child('Enable')?.yes ?? true)) continue;
      insert.routes.add(DraftRoute(to, level: level));
    }
  }

  // ---- Devices ----------------------------------------------------------------------

  void _devices(XmlNode? list, _Track track, {required bool send}) {
    for (final d in list?.children ?? const <XmlNode>[]) {
      final name = d['name'] ?? d['deviceName'] ?? d.name;
      final on = d.child('Enabled')?.yes ?? true;
      switch (d['deviceRole']) {
        case 'noteFX':
          if (on) song.note(RemarkKind.dropped, _join(track.name, name));
        case 'analyzer':
          break;
        case 'instrument':
          final channel = DraftChannel(track.channels.isEmpty ? track.name : _join(track.name, name))
            ..insert = track.insert;
          song.channels.add(channel);
          track.channels.add(channel);
          if (_isPlugin(d)) {
            final plugin = channel.plugin = _plugin(d, name);
            _parameters(d, channel, plugin);
          } else {
            song.instrumentLike(channel, d['deviceName'] ?? name, hint: '${d['name'] ?? ''} ${track.name}');
          }
          if (!on) channel.params = channel.params.copyWith(mute: true);
        case _:
          final fx = _effect(d, name, send: send);
          if (fx == null) continue;
          fx.on = on;
          track.insert.effects.add(fx);
      }
    }
  }

  static bool _isPlugin(XmlNode d) => const {'Vst2Plugin', 'Vst3Plugin', 'ClapPlugin', 'AuPlugin'}.contains(d.name);

  DraftPlugin _plugin(XmlNode d, String shown) {
    final name = d['deviceName'] ?? shown, vendor = d['deviceVendor'] ?? '', id = d['deviceID'] ?? '';
    final path = d.child('State')?['path'] ?? '';
    final bytes = path.isEmpty ? null : archive.findFile(path)?.readBytes();
    final state = bytes == null || bytes.isEmpty ? null : bytes;
    switch (d.name) {
      case 'Vst3Plugin':
        final plain = id.replaceAll(RegExp('[^0-9a-fA-F]'), '').toUpperCase();
        return DraftPlugin(
          format: 'vst3',
          id: plain.length == 32 ? plain : '',
          name: name,
          vendor: vendor,
          state: state,
        );
      case 'Vst2Plugin':
        final number = int.tryParse(id) ?? 0;
        return DraftPlugin(
          format: 'vst2',
          id: number == 0 ? '' : vst2Id(number),
          name: name,
          vendor: vendor,
          state: state,
        );
      case 'ClapPlugin':
        // Every program packs these settings in its own way: the plugin
        // starts with those it has by itself.
        if (state != null) song.note(RemarkKind.freshPlugin, name, 'CLAP');
        return DraftPlugin(format: 'clap', id: id, name: name, vendor: vendor);
    }
    return DraftPlugin(format: '', id: '', name: name, vendor: vendor);
  }

  void _parameters(XmlNode d, Object owner, DraftPlugin plugin) {
    if (plugin.format.isEmpty) return;
    for (final x in d.child('Parameters')?.children ?? const <XmlNode>[]) {
      final number = int.tryParse(x['parameterID'] ?? '') ?? -1;
      if (number < 0) continue;
      final low = x.n('min'), high = x.n('max', 1);
      // A CLAP plugin takes values as they are, the others a part of one.
      final plain = plugin.format == 'clap' || high <= low;
      _link(
        x,
        (owner: owner, field: '$number'),
        (v, _) => plain ? v : ((v - low) / (high - low)).clamp(0.0, 1.0).toDouble(),
        '${plugin.name}: ${x['name'] ?? number}',
      );
    }
  }

  DraftEffect? _effect(XmlNode d, String name, {required bool send}) {
    if (_isPlugin(d)) {
      final plugin = _plugin(d, name);
      final fx = DraftEffect.plugin(plugin);
      _parameters(d, fx, plugin);
      return fx;
    }
    double v(String child, _Map map, double def) {
      final x = d.child(child);
      final value = _num(x?['value']);
      return value == null ? def : map(value, x!['unit'] ?? '');
    }

    DraftEffect ours(String kind, Map<String, double> values, List<(String, String, _Map)> links) {
      song.note(RemarkKind.replaced, name, kind);
      final fx = song.effect(kind, values: values, send: send);
      for (final (child, key, map) in links) {
        if (d.child(child) case final x?) _link(x, (owner: fx, field: key), map, name);
      }
      return fx;
    }

    switch (d.name) {
      case 'Equalizer':
        return _equalizer(d, name, output: v('OutputGain', _dbs, 0) + v('InputGain', _dbs, 0));
      case 'Compressor':
        return ours(
          'Press',
          {
            'threshold': v('Threshold', _dbs, -18),
            'ratio': v('Ratio', _ratio, 2),
            'attack': v('Attack', _ms, 10),
            'release': v('Release', _ms, 120),
            'makeup': v('OutputGain', _dbs, 0),
            'mix': 1,
          },
          [('Threshold', 'threshold', _dbs), ('Ratio', 'ratio', _ratio), ('OutputGain', 'makeup', _dbs)],
        );
      case 'Limiter':
        return ours(
          'Ceiling',
          {
            'gain': v('InputGain', _dbs, 0),
            'ceiling': math.min(0, v('Threshold', _dbs, -0.3)),
            'release': v('Release', _ms, 60),
          },
          [('InputGain', 'gain', _dbs), ('Threshold', 'ceiling', _dbs)],
        );
      case 'NoiseGate':
        return ours(
          'Sluice',
          {
            'threshold': v('Threshold', _dbs, -60),
            'range': v('Range', _dbs, -60),
            'attack': v('Attack', _ms, 1),
            'release': v('Release', _ms, 150),
          },
          [('Threshold', 'threshold', _dbs)],
        );
    }
    return song.effectLike(d['deviceName'] ?? name, send: send);
  }

  DraftEffect _equalizer(XmlNode d, String name, {required double output}) {
    const room = 8;
    song.note(RemarkKind.replaced, name, 'Contour');
    final bands = [...d.all('Band')]..sort((a, b) => a.n('order').compareTo(b.n('order')));
    for (final (i, _) in bands.indexed.skip(room)) {
      song.note(RemarkKind.dropped, '$name: ${i + 1}');
    }
    final values = <String, double>{'output': output, for (var b = 1; b <= room; b++) 'b${b}On': 0};
    final fx = DraftEffect('Contour', values);
    for (final (i, x) in bands.take(room).indexed) {
      final key = 'b${i + 1}';
      final freq = x.child('Freq'), gain = x.child('Gain'), q = x.child('Q');
      values['${key}On'] = x.child('Enabled')?.yes ?? true ? 1 : 0;
      values['${key}Type'] = switch (x['type']) {
        'lowShelf' => 1,
        'highShelf' => 2,
        'highPass' => 3,
        'lowPass' => 4,
        'notch' => 5,
        'bandPass' => 6,
        _ => 0,
      };
      for (final (node, field, map) in [(freq, 'Freq', _hz), (gain, 'Gain', _dbs), (q, 'Q', _same)]) {
        final value = _num(node?['value']);
        if (node == null || value == null) continue;
        values['$key$field'] = map(value, node['unit'] ?? '');
        _link(node, (owner: fx, field: '$key$field'), map, name);
      }
    }
    return fx;
  }

  // ---- Time -------------------------------------------------------------------------

  static int _ticks(double beats) => (beats * ppq).round();

  /// Quarter notes at a time of the song.
  double _at(double time, _Unit unit) => switch ((unit, tempoMap)) {
    (_Unit.beats, _) => time,
    (_, null) => time * song.tempo / 60,
    (_, final map?) => map.tick(time) / ppq,
  };

  /// Quarter notes of a time inside a clip: there seconds are counted at the
  /// tempo the song begins with.
  double _inside(double time, _Unit unit) => unit == _Unit.beats ? time : time * song.tempo / 60;

  double _seconds(double beats) => beats * 60 / song.tempo;

  // ---- Arrangement ------------------------------------------------------------------

  void _arrangement(XmlNode x) {
    final changes = x.child('TempoAutomation');
    if (changes != null) _tempoChanges(changes);
    final lanes = x.child('Lanes');
    final unit = _Unit.of(lanes?['timeUnit'] ?? x['timeUnit'], _Unit.beats);
    if (lanes != null) _timeline(lanes, null, unit, null);
    if (x.child('Markers') case final list?) {
      for (final m in list.all('Marker')) {
        final at = _at(m.n('time'), _Unit.of(list['timeUnit'], unit));
        song.markers.add((tick: _ticks(at), name: m['name'] ?? ''));
      }
    }
    for (final s in x.child('TimeSignatureAutomation')?.all('TimeSignaturePoint') ?? const <XmlNode>[]) {
      final beats = s.n('numerator').round(), part = s.n('denominator').round();
      if (s.n('time') <= 0) {
        _signature(s);
      } else if (beats != song.beatsPerBar || part != song.beatUnit) {
        song.note(RemarkKind.signature, '$beats/$part');
      }
    }
    // Curves last: they reach to the end of the song.
    if (changes != null) _curve(changes, _Unit.of(changes['timeUnit'], unit), '', otherwise: _tempo);
    for (final (points, unit, name) in curves) {
      _curve(points, unit, name);
    }
  }

  final curves = <(XmlNode, _Unit, String)>[];

  void _tempoChanges(XmlNode changes) {
    final points = [...changes.all('RealPoint')]..sort((a, b) => a.n('time').compareTo(b.n('time')));
    if (points.isEmpty) return;
    final unit = _Unit.of(changes['timeUnit'], _Unit.beats);
    final out = <(double, double, bool)>[];
    var second = 0.0;
    for (final (i, x) in points.indexed) {
      final bpm = x.n('value', song.tempo).clamp(10, 1000).toDouble();
      if (i == 0) {
        song.tempo = bpm;
      } else {
        final (_, before, glides) = out.last;
        final gone = x.n('time') - points[i - 1].n('time');
        second += unit == _Unit.seconds ? gone : gone * 60 / (glides ? (before + bpm) / 2 : before);
      }
      out.add((second, bpm, x['interpolation'] != 'hold'));
    }
    if (out.length > 1) tempoMap = TempoMap(song.tempo, out);
  }

  /// Clips, notes and curves at any depth. [window] is null outside of any
  /// clip.
  void _timeline(XmlNode x, _Track? track, _Unit unit, _Window? window, {String name = '', bool muted = false}) {
    final here = tracks[x['track']] ?? track;
    final own = _Unit.of(x['timeUnit'], unit);
    switch (x.name) {
      case 'Lanes':
        for (final inner in x.children) {
          _timeline(inner, here, own, window, name: name, muted: muted);
        }
      case 'Clips' when here != null:
        for (final clip in x.all('Clip')) {
          _clip(clip, here, own, window, around: name, muted: muted);
        }
      case 'Notes' when here != null:
        // Outside of a clip they reach as far as the last one.
        final all = (start: 0.0, length: _inside(_length(x), own), from: 0.0);
        _notes(x, here, own, window ?? all, name: name, muted: muted);
      case 'Audio' || 'Warps' when here != null && window != null:
        _audio(x, here, own, window, name: name, muted: muted);
      case 'Points':
        if (window == null) {
          curves.add((x, own, here?.name ?? ''));
        } else if (x.children.where((c) => c.name.endsWith('Point')).length > 1) {
          song.note(RemarkKind.automation, _join(here?.name ?? '', name));
        }
      case 'Video':
        song.note(RemarkKind.dropped, _join(here?.name ?? '', 'Video'));
    }
  }

  static const _contents = {'Clips', 'Notes', 'Audio', 'Warps', 'Lanes', 'Points', 'Video'};

  /// [unit] is what its place is counted in, [window] the part that the clip
  /// around it shows, [around] the name of that.
  void _clip(XmlNode c, _Track track, _Unit unit, _Window? window, {String around = '', bool muted = false}) {
    final content = byId[c['reference']] ?? c.children.where((x) => _contents.contains(x.name)).firstOrNull;
    if (content == null) return;
    final off = muted || c['enable'] == 'false';
    final inside = _Unit.of(c['contentTimeUnit'] ?? content['timeUnit'], unit);
    final at = c.n('time'), from = c.n('playStart');
    double place(double time) => window == null ? _at(time, unit) : _inside(time, unit);
    var start = place(at);
    var length = switch (_num(c['duration'])) {
      final own? => place(at + own) - start,
      null => _inside((_num(c['playStop']) ?? _length(content)) - from, inside),
    };
    var skip = _inside(from, inside);
    if (window != null) {
      // Only what the clip around it shows.
      final first = math.max(start, window.from);
      final end = math.min(start + length, window.from + window.length);
      skip += first - start;
      length = end - first;
      start = window.start + first - window.from;
    }
    if (length <= 1e-6) return;

    final name = c['name'] ?? around;
    final low = _inside(c.n('loopStart'), inside), high = _inside(c.n('loopEnd'), inside);
    final before = song.clips.length;
    if (high - low <= 1e-6) {
      _timeline(content, track, inside, (start: start, length: length, from: skip), name: name, muted: off);
    } else {
      if (skip >= high) skip = low + (skip - low) % (high - low);
      // Every time around is a clip of its own, but notes repeat by
      // themselves.
      for (var done = 0.0; length - done > 1e-6 && song.clips.length - before < 4000;) {
        final repeats = content.name == 'Notes' && skip >= low;
        final part = repeats ? length - done : math.min(high - skip, length - done);
        final shown = (start: start + done, length: part, from: skip);
        if (repeats) {
          _notes(content, track, inside, shown, name: name, muted: off, loop: (low, high));
        } else {
          _timeline(content, track, inside, shown, name: name, muted: off);
        }
        done += part;
        skip = low;
      }
    }
    _fades(c, unit, before, start, length);
  }

  /// How long something is by itself, in its own unit.
  static double _length(XmlNode x) {
    double last(Iterable<XmlNode> list) => list.fold(0, (m, c) => math.max(m, c.n('time') + c.n('duration')));
    return switch (x.name) {
      'Audio' || 'Video' => x.n('duration'),
      'Warps' => last(x.all('Warp')),
      'Notes' => last(x.all('Note')),
      'Clips' => last(x.all('Clip')),
      'Lanes' => x.children.fold(0, (m, c) => math.max(m, _length(c))),
      _ => 0,
    };
  }

  void _fades(XmlNode c, _Unit unit, int before, double start, double length) {
    final own = _Unit.of(c['fadeTimeUnit'], unit);
    final fadeIn = _ticks(_inside(c.n('fadeInTime'), own)), fadeOut = _ticks(_inside(c.n('fadeOutTime'), own));
    final first = _ticks(start), last = _ticks(start + length);
    for (final x in song.clips.skip(before).where((x) => x.sampleId != null)) {
      if (fadeIn > 0 && x.start <= first + 1) x.fadeIn = math.max(x.fadeIn, fadeIn);
      if (fadeOut > 0 && x.start + x.length >= last - 1) x.fadeOut = math.max(x.fadeOut, fadeOut);
    }
  }

  DraftTrack _row(_Track track) {
    if (track.row case final known?) return known;
    final row = track.row = DraftTrack(track.name)..insert = track.insert;
    song.tracks.add(row);
    return row;
  }

  // ---- Notes ------------------------------------------------------------------------

  void _notes(
    XmlNode x,
    _Track track,
    _Unit unit,
    _Window window, {
    required String name,
    required bool muted,
    (double, double)? loop,
  }) {
    final own = _Unit.of(x['timeUnit'], unit);
    final (low, high) = loop ?? (0.0, window.from + window.length);
    final length = _ticks(high - low);
    if (length <= 0 || window.length <= 0) return;
    final notes = <Note>[];
    for (final n in x.all('Note')) {
      final at = _inside(n.n('time'), own), key = n.n('key', -1).round();
      if (at < low - 1e-6 || at >= high - 1e-6 || key < 0 || key > 127) continue;
      notes.add(
        Note(
          start: math.max(0, _ticks(at - low)),
          length: math.max(1, _ticks(_inside(n.n('duration'), own))),
          key: key,
          velocity: n.n('vel', 0.8).clamp(0.0, 1.0).toDouble(),
        ),
      );
    }
    if (notes.isEmpty) return;
    if (track.channels.isEmpty) {
      // Nothing plays them: they may go to a device outside.
      final channel = DraftChannel(track.name)..insert = track.insert;
      song
        ..channels.add(channel)
        ..silent(channel);
      track.channels.add(channel);
    }
    final pattern = DraftPattern(name.isEmpty ? track.name : name, length: length, shared: true);
    for (final channel in track.channels) {
      for (final note in notes) {
        pattern.add(channel, note);
      }
    }
    song.patterns.add(pattern);
    song.clips.add(
      DraftClip.pattern(
        _row(track),
        pattern,
        start: _ticks(window.start),
        length: math.max(1, _ticks(window.length)),
        offset: math.max(0, _ticks(window.from - low)),
      )..muted = muted,
    );
  }

  // ---- Sounds -----------------------------------------------------------------------

  String? _sound(XmlNode? file) {
    final path = file?['path'] ?? '';
    if (path.isEmpty) return null;
    return sounds[path] ??= () {
      if (file!['external'] != 'true') {
        final inside = archive.findFile(path) ?? archive.findFile(path.replaceAll(r'\', '/'));
        final out = inside == null ? null : extractMedia(inside, mediaDir, null);
        if (out != null) return 'file:$out';
      }
      if (!path.startsWith('file:')) return samples.idOf(path);
      try {
        return samples.idOf(Uri.parse(path).toFilePath(windows: Os.isWindows));
      } on Object {
        return samples.idOf(path.substring(5));
      }
    }();
  }

  void _audio(XmlNode x, _Track track, _Unit unit, _Window window, {required String name, required bool muted}) {
    final audio = x.name == 'Audio' ? x : x.descendants.where((a) => a.name == 'Audio').firstOrNull;
    final id = _sound(audio?.child('File'));
    if (audio == null || id == null) return;

    // Seconds of the file at a number of quarter notes inside the clip.
    var seconds = _seconds;
    if (x.name == 'Warps') {
      final content = _Unit.of(x['contentTimeUnit'], _Unit.seconds);
      final points = [
        for (final w in x.all('Warp'))
          (
            _inside(w.n('time'), _Unit.of(x['timeUnit'], unit)),
            content == _Unit.seconds ? w.n('contentTime') : _seconds(w.n('contentTime')),
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      if (points.length > 1 && points.last.$1 - points.first.$1 > 1e-6) {
        seconds = (beats) {
          var i = 1;
          while (i < points.length - 1 && points[i].$1 < beats) {
            i++;
          }
          final (a, sa) = points[i - 1];
          final (b, sb) = points[i];
          return b - a <= 1e-9 ? sa : sa + (beats - a) * (sb - sa) / (b - a);
        };
      }
    }
    var from = seconds(window.from);
    var start = window.start, length = window.length;
    final to = seconds(window.from + length);
    if (to - from <= 1e-6) return;
    // How much longer it lasts than the file.
    final ratio = _seconds(length) / (to - from);
    double beats(double second) => second * ratio * song.tempo / 60;
    if (from < 0) {
      // Its clip begins before it does.
      start += beats(-from);
      length -= beats(-from);
      from = 0;
    }
    final whole = audio.n('duration');
    if (whole > 0) length = math.min(length, beats(whole - from));
    if (length <= 1e-6) return;
    final clip = DraftClip.audio(_row(track), id, start: _ticks(start), length: math.max(1, _ticks(length)))
      ..name = name.isEmpty ? track.name : name
      ..muted = muted
      ..sourceOffset = from;
    if ((ratio - 1).abs() > 0.002) {
      clip
        ..timeRatio = ratio
        ..mode = const {'raw', 'repitch', 'resample'}.contains(audio['algorithm']?.toLowerCase())
            ? StretchMode.resample
            : StretchMode.stretch;
    }
    song.clips.add(clip);
  }

  // ---- Automation -------------------------------------------------------------------

  void _curve(XmlNode x, _Unit unit, String track, {_Target? otherwise}) {
    final id = x.child('Target')?['parameter'];
    final what = targets[id] ?? otherwise;
    final points = [
      for (final c in x.children)
        if (c.name.endsWith('Point')) c,
    ];
    if (points.length < 2) return;
    if (what == null) {
      song.note(RemarkKind.automation, _join(track, byId[id]?['name'] ?? byId[id]?.name ?? ''));
      return;
    }
    final measure = x['unit'] ?? what.unit;
    final made = <DraftPoint>[
      for (final c in points)
        (
          tick: math.max(0, _ticks(_at(c.n('time'), unit))),
          value: what.map(c.n('value', c['value'] == 'true' ? 1 : 0), measure),
          curve: c.name == 'RealPoint' && c['interpolation'] != 'hold' ? AutoCurve.linear : AutoCurve.step,
        ),
    ]..sort((a, b) => a.tick.compareTo(b.tick));
    if (made.every((c) => c.value == made.first.value)) return;
    final (:owner, :field) = what.target;
    final plugin = switch (owner) {
      final DraftChannel c => c.plugin,
      final DraftEffect fx => fx.plugin,
      _ => null,
    };
    if (plugin != null && int.tryParse(field) != null) {
      final plain = plugin.format == 'clap';
      final low = plain ? byId[id]?.n('min') ?? 0 : 0.0, high = plain ? byId[id]?.n('max', 1) ?? 1 : 1.0;
      plugin.params[int.parse(field)] = PluginParamRange(what.name.split(': ').last, low, math.max(low, high));
    }
    final end = song.clips.where((c) => c.target == null).fold(ppq * 4, (m, c) => math.max(m, c.start + c.length));
    final row = DraftTrack(what.name.isEmpty ? field : what.name);
    song.tracks.add(row);
    song.clips.add(
      DraftClip.automation(row, what.target, made, start: 0, length: math.max(end, made.last.tick + 1))
        ..name = what.name,
    );
  }

  // ---- Scenes -----------------------------------------------------------------------

  /// Clips that are not in the arrangement. When there is none at all, the
  /// scenes are put one after another.
  void _scenes(XmlNode scenes) {
    final rows = <(String, List<(XmlNode, _Track)>)>[];
    for (final s in scenes.all('Scene')) {
      final clips = <(XmlNode, _Track)>[];
      void look(XmlNode x, _Track? track) {
        final here = tracks[x['track']] ?? track;
        for (final c in x.children) {
          if (c.name == 'Clip') {
            if (here != null) clips.add((c, here));
          } else if (const {'Lanes', 'ClipSlot', 'Clips'}.contains(c.name)) {
            look(c, here);
          }
        }
      }

      look(s, null);
      if (clips.isNotEmpty) rows.add((s['name'] ?? '', clips));
    }
    if (rows.isEmpty) return;
    if (song.clips.isNotEmpty) {
      song.note(RemarkKind.sessionLeft, '${rows.fold(0, (n, r) => n + r.$2.length)}');
      return;
    }
    final bar = song.beatsPerBar * 4 / song.beatUnit;
    var at = 0.0;
    for (final (i, (name, clips)) in rows.indexed) {
      final before = song.clips.length;
      for (final (c, track) in clips) {
        _clip(c, track, _Unit.beats, null);
      }
      var end = 0;
      for (final c in song.clips.skip(before)) {
        end = math.max(end, c.start + c.length);
        c.start += _ticks(at);
      }
      if (rows.length > 1) song.markers.add((tick: _ticks(at), name: name.isEmpty ? '${i + 1}' : name));
      at += math.max(1, (end / ppq / bar - 0.001).ceil()) * bar;
    }
    song.note(RemarkKind.session);
  }
}
