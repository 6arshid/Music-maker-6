import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../model/project.dart';
import '../midi_file.dart';
import 'draft.dart';
import 'equivalents.dart';
import 'plugin_state.dart';
import 'samples.dart';

/// The project was saved by a trial version, which locks what it writes.
class LockedProject implements Exception {
  const LockedProject();
}

/// Reads an FL Studio project (`.flp`): a list of numbered events. Each
/// belongs to what the last of certain events announced: a channel, a
/// pattern, a mixer insert.
DraftSong readFlStudio(Uint8List bytes, {required String folder, List<String> libraries = const []}) =>
    _Flp(_Events.parse(bytes), folder, libraries).read();

/// Reads a preset (`.fst`): the same list of events, about one plugin, one
/// channel or one insert of the mixer. An instrument becomes the channels
/// of the song, effects those of its master insert. [name] is for what the
/// file gives no name.
DraftSong readFlPreset(
  Uint8List bytes, {
  required String folder,
  List<String> libraries = const [],
  String name = '',
}) => _Flp(_Events.parse(bytes), folder, libraries).readPreset(name);

/// Reads a score (`.fsc`): the notes of a piano roll, one part for each
/// channel.
MidiSong readFlScore(Uint8List bytes, {String name = ''}) {
  final events = _Events.parse(bytes);
  final parts = <int, List<MidiNote>>{};
  for (final (:id, value: _, :data) in events.list) {
    if (id != 0xE0) continue;
    for (var at = 0; at + 24 <= data.length; at += 24) {
      final key = data.u16(at + 12), length = data.u32(at + 8);
      if (key > 127) continue;
      (parts[data.u16(at + 6)] ??= []).add(
        MidiNote(
          start: data.u32(at),
          length: length == 0 ? math.max(1, events.resolution ~/ 4) : length,
          key: key,
          velocity: data.u8(at + 21).clamp(1, 127),
          pan: ((data.u8(at + 20) - 64) / 64).clamp(-1.0, 1.0).toDouble(),
          slide: data.u16(at + 4) & 8 != 0,
        ),
      );
    }
  }
  return MidiSong(
    ppq: events.resolution,
    name: name,
    parts: [
      for (final (i, notes) in parts.values.indexed)
        MidiPart(
          name: parts.length == 1 ? name : '',
          // The tenth is the drums of General MIDI.
          channel: i % 15 < 9 ? i % 15 : i % 15 + 1,
          notes: notes..sort((a, b) => a.start.compareTo(b.start)),
        ),
    ],
  );
}

typedef _Event = ({int id, int value, Uint8List data});

final _none = Uint8List(0);

class _Events {
  _Events(this.resolution, this.list);

  /// Ticks of the file to a quarter note.
  final int resolution;
  final List<_Event> list;

  static _Events parse(Uint8List b) {
    if (b.length < 22 || String.fromCharCodes(b, 0, 4) != 'FLhd') {
      throw const FormatException('not an FL Studio project');
    }
    final view = ByteData.sublistView(b);
    final head = 8 + view.getUint32(4, Endian.little);
    if (head + 8 > b.length || String.fromCharCodes(b, head, head + 4) != 'FLdt') {
      throw const FormatException('the project has no data');
    }
    final resolution = view.getUint16(12, Endian.little);
    final end = math.min(b.length, head + 8 + view.getUint32(head + 4, Endian.little));
    final list = <_Event>[];
    var i = head + 8;
    while (i < end) {
      final id = b[i++];
      final int size;
      if (id == 0xAC) {
        // One that breaks the rule below.
        size = 3;
      } else if (id < 64) {
        size = 1;
      } else if (id < 128) {
        size = 2;
      } else if (id < 192) {
        size = 4;
      } else {
        var length = 0, shift = 0;
        while (true) {
          if (i >= end || shift > 28) throw const FormatException('the project is damaged');
          final x = b[i++];
          length |= (x & 0x7F) << shift;
          shift += 7;
          if (x < 0x80) break;
        }
        size = length;
      }
      if (i + size > end) throw const FormatException('the project ends too early');
      if (id < 192) {
        var value = 0;
        for (var k = 0; k < size; k++) {
          value |= b[i + k] << 8 * k;
        }
        list.add((id: id, value: value, data: _none));
      } else {
        list.add((id: id, value: 0, data: Uint8List.sublistView(b, i, i + size)));
      }
      i += size;
    }
    return _Events(resolution <= 0 ? 96 : resolution, list);
  }
}

/// Numbers inside an event; what is beyond its end is nothing.
extension on Uint8List {
  int u8(int at) => at < length ? this[at] : 0;
  int u16(int at) => u8(at) | u8(at + 1) << 8;
  int u32(int at) => u16(at) | u16(at + 2) << 16;
  int i32(int at) => u32(at).toSigned(32);
  double f32(int at) {
    if (at + 4 > length) return 0;
    final v = ByteData.sublistView(this).getFloat32(at, Endian.little);
    return v.isFinite ? v : 0;
  }

  double f64(int at) {
    if (at + 8 > length) return 0;
    final v = ByteData.sublistView(this).getFloat64(at, Endian.little);
    return v.isFinite ? v : 0;
  }

  /// The [i]th number of a native plugin's settings.
  int n(int i) => i32(4 * i);

  String get ansi {
    final end = indexOf(0);
    return latin1.decode(end < 0 ? this : Uint8List.sublistView(this, 0, end));
  }

  String get utf16 {
    final units = [for (var i = 0; i + 1 < length; i += 2) u16(i)];
    final end = units.indexOf(0);
    return String.fromCharCodes(end < 0 ? units : units.take(end));
  }
}

class _Channel {
  _Channel(this.id);

  final int id;
  int type = 0;
  bool on = true;
  int insert = 0;
  bool wideInsert = false;
  String name = '';
  String plugin = '';
  String sample = '';
  Uint8List levels = _none;
  Uint8List settings = _none;
  Uint8List state = _none;
  Uint8List curve = _none;
  final List<Uint8List> envelopes = [];
  final List<int> layers = [];
  int root = 60;
  int cutoff = 1024;
  int resonance = 0;
  int effects = 0;

  DraftChannel? made;
  DraftInsert? own;

  bool get isAudio => type == 4 && plugin.isEmpty;
  double get volume => levels.isEmpty ? 10000 / 12800 : levels.u32(4) / 12800;
  double get pan => levels.isEmpty ? 0 : (levels.i32(0) / 6400 - 1).clamp(-1.0, 1.0).toDouble();
}

class _Pattern {
  String name = '';
  int length = 0;
  bool looped = false;
  bool controlled = false;
  Uint8List notes = _none;
  DraftPattern? made;
}

class _Arrangement {
  String name = '';
  Uint8List clips = _none;
  final List<({String name, bool on})> tracks = [];
  final List<({int at, int beats, int unit, String name})> markers = [];
}

class _Slot {
  String plugin = '';
  String name = '';
  Uint8List state = _none;

  /// How its window stands; in a preset it also says what the plugin is.
  Uint8List window = _none;
  DraftEffect? made;
}

class _Insert {
  String name = '';
  Uint8List flags = _none;
  Uint8List routes = _none;
  final Map<int, _Slot> slots = {};
  DraftInsert? made;
}

enum _Scope { none, channel, pattern, arrangement, mixer }

class _Flp {
  _Flp(this.events, this.folder, List<String> libraries) {
    samples = SampleFinder(song, folder, libraries: libraries);
  }

  final _Events events;
  final String folder;
  final song = DraftSong('FL Studio');
  late final SampleFinder samples;

  final channels = <int, _Channel>{};
  final patterns = <int, _Pattern>{};
  final arrangements = <int, _Arrangement>{};
  final inserts = <_Insert>[];
  final links = <Uint8List>[];
  Uint8List mixer = _none;
  var version = (0, 0);
  int shown = -1;

  /// What was said of a plugin after the last slot.
  var loose = _Slot();

  /// Where the numbers of the mixer begin.
  late final int base;

  int _ticks(num t) => (t * ppq / events.resolution).round();

  /// Text is in two bytes a letter since version 11.5; before, it was in the
  /// letters of the computer it was written on.
  String _text(Uint8List d) =>
      version != (0, 0) && (version.$1 < 11 || version.$1 == 11 && version.$2 < 5) ? d.ansi : d.utf16;

  /// What a preset is called, which says more than the instrument.
  String hint = '';

  DraftSong readPreset(String name) {
    hint = name;
    _collect();
    _setBase();
    // What is left of it belongs to no slot: it is the preset of a plugin.
    final plugin = loose;
    if (plugin.plugin.isNotEmpty && channels.isEmpty && inserts.isEmpty) {
      if (plugin.window.u32(16) & 0x10 != 0) {
        channels[0] = _Channel(0)
          ..plugin = plugin.plugin
          ..name = plugin.name
          ..state = plugin.state;
      } else {
        inserts.add(_Insert()..slots[0] = plugin);
      }
    }
    for (final c in channels.values) {
      c
        ..insert = 0
        ..on = true;
      if (c.name.isEmpty) c.name = name;
    }
    _makeInserts();
    _makeChannels();
    song.master.name = inserts.first.name;
    // The empty shell of a plugin, without one in it.
    song.master.effects.removeWhere((fx) => _hollow(fx.plugin));
    song.channels.removeWhere((c) => _hollow(c.plugin));
    return song;
  }

  static bool _hollow(DraftPlugin? x) => x != null && x.format.isEmpty && x.path.isEmpty && x.state == null;

  void _setBase() => base = version.$1 > 24 || (version.$1 == 24 && version.$2 >= 2) ? 0x7000 : 0x2000;

  DraftSong read() {
    _collect();
    _setBase();
    _makeInserts();
    _makeChannels();
    _makePatterns();
    _makePlaylist();
    return song;
  }

  // ---- Reading ----------------------------------------------------------------------

  void _collect() {
    var scope = _Scope.none;
    _Channel? channel;
    _Pattern? pattern;
    _Arrangement? arrangement;
    var insert = _Insert();
    var slot = _Slot();
    var tempo = 0.0;
    var licensed = true;
    for (final (:id, :value, :data) in events.list) {
      switch (id) {
        case 0x1C:
          licensed = value != 0;
        case 0x11:
          song.beatsPerBar = value.clamp(1, 32);
        case 0x12:
          song.beatUnit = value.clamp(1, 32);
        case 0x9C:
          tempo = value / 1000;
        case 0x42 when tempo == 0:
          tempo = value.toDouble();
        case 0x5D when tempo == tempo.truncateToDouble():
          tempo += value / 1000;
        case 0xC7:
          final parts = String.fromCharCodes(data.where((c) => c != 0)).split('.');
          version = (int.tryParse(parts.first) ?? 0, parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);

        case 0x40:
          scope = _Scope.channel;
          channel = channels[value] ??= _Channel(value);
        case 0x41:
          scope = _Scope.pattern;
          pattern = patterns[value] ??= _Pattern();
        case 0x63:
          scope = _Scope.arrangement;
          arrangement = arrangements[value] ??= _Arrangement();
        case 0x64:
          shown = value;

        case 0xC9:
          scope == _Scope.channel ? channel!.plugin = _text(data) : slot.plugin = _text(data);
        case 0xCB:
          scope == _Scope.channel ? channel!.name = _text(data) : slot.name = _text(data);
        case 0xD5:
          scope == _Scope.channel ? channel!.state = data : slot.state = data;

        // Patterns.
        case 0xC1:
          pattern?.name = _text(data);
        case 0xA4:
          pattern?.length = value;
        case 0x1A:
          pattern?.looped = value != 0;
        case 0xE0:
          pattern?.notes = data;
        case 0xDF:
          pattern?.controlled = data.isNotEmpty;

        // The playlist; before version 12.9 there was only one.
        case 0xE9:
          scope = _Scope.arrangement;
          (arrangement ??= arrangements[0] = _Arrangement()).clips = data;
        case 0xEE:
          scope = _Scope.arrangement;
          (arrangement ??= arrangements[0] = _Arrangement()).tracks.add((name: '', on: data.u8(12) != 0));
        case 0xEF:
          final tracks = arrangement?.tracks;
          if (tracks != null && tracks.isNotEmpty) tracks.last = (name: _text(data), on: tracks.last.on);
        case 0xF1:
          arrangement?.name = _text(data);
        case 0x94:
          scope = _Scope.arrangement;
          final at = value & 0x07FFFFFF;
          final beats = value & 0x08000000 != 0 ? song.beatsPerBar : 0;
          (arrangement ??= arrangements[0] = _Arrangement()).markers.add((at: at, beats: beats, unit: 4, name: ''));
        case 0x21 || 0x22 || 0xCD:
          final markers = arrangement?.markers;
          if (scope != _Scope.arrangement || markers == null || markers.isEmpty) continue;
          final m = markers.last;
          markers.last = (
            at: m.at,
            beats: id == 0x21 && m.beats > 0 ? value : m.beats,
            unit: id == 0x22 ? value : m.unit,
            name: id == 0xCD ? _text(data) : m.name,
          );

        // The mixer. What is inside a slot or an insert comes before the
        // event that ends it.
        case 0xEC:
          scope = _Scope.mixer;
          insert.flags = data;
        case 0xCC:
          scope = _Scope.mixer;
          insert.name = _text(data);
        case 0xEB:
          insert.routes = data;
        case 0x62:
          scope = _Scope.mixer;
          if (slot.plugin.isNotEmpty || slot.state.isNotEmpty) insert.slots[value] = slot;
          slot = _Slot();
        case 0xD4 when scope != _Scope.channel:
          slot.window = data;
        case 0x93:
          scope = _Scope.mixer;
          inserts.add(insert);
          insert = _Insert();
        case 0xE1:
          mixer = data;

        case 0xE3:
          if (data.length >= 12) links.add(data);

        case _ when scope == _Scope.channel:
          _channelEvent(channel!, id, value, data);
      }
    }
    loose = slot;
    // The preset of an insert does not say where it ends.
    if (insert.slots.isNotEmpty || insert.flags.isNotEmpty) inserts.add(insert);
    if (tempo > 0) song.tempo = tempo;
    // A trial writes numbers that make no sense.
    final odd =
        tempo > 1000 || (tempo > 0 && tempo < 5) || channels.values.any((c) => c.levels.isNotEmpty && c.volume > 4);
    if (!licensed && odd) throw const LockedProject();
  }

  void _channelEvent(_Channel c, int id, int value, Uint8List data) {
    switch (id) {
      case 0x00:
        c.on = value != 0;
      case 0x15:
        c.type = value;
      case 0x16 when !c.wideInsert:
        c.insert = value > 127 ? 0 : value;
      case 0x68:
        // Newer files have room for more inserts.
        c
          ..wideInsert = true
          ..insert = value == 0xFFFF ? 0 : value;
      case 0xC4:
        c.sample = _text(data);
      case 0xDB:
        c.levels = data;
      case 0xD7:
        c.settings = data;
      case 0xDA:
        c.envelopes.add(data);
      case 0xEA:
        c.curve = data;
      case 0x5E:
        c.layers.add(value);
      case 0x87:
        c.root = value.clamp(0, 127);
      case 0x47:
        c.cutoff = value;
      case 0x53:
        c.resonance = value;
      case 0x46:
        c.effects = value;
    }
  }

  // ---- Levels -----------------------------------------------------------------------

  /// The volume knob of a channel stands where ours does.
  static double _knob(double v) => math.pow(math.max(0, v) / unityVolume, 2).toDouble();

  /// A fader gives no change at four fifths and 5.6 dB at its top.
  static double _fader(double v) => math.pow(math.max(0, v) / 0.8, 2.89).toDouble();

  static double _hz(double part) => (20 * math.pow(1000, part.clamp(0, 1))).toDouble();

  // ---- Mixer ------------------------------------------------------------------------

  void _makeInserts() {
    // The last one is not part of the song: it plays what is selected.
    if (inserts.length > 2) inserts.removeLast();
    if (inserts.isEmpty) inserts.add(_Insert());
    for (final (i, x) in inserts.indexed) {
      final made = x.made = i == 0 ? song.master : DraftInsert(x.name);
      if (i > 0) song.inserts.add(made);
      final flags = x.flags.isEmpty ? 0x0C : x.flags.u32(4);
      made
        ..invert = flags & 1 != 0
        ..mute = flags & 8 == 0
        ..solo = flags & 0x1000 != 0;
    }

    final levels = <(int, int), int>{};
    final bands = <int, Map<int, int>>{};
    final slots = <int, Map<int, int>>{};
    for (var at = 0; at + 12 <= mixer.length; at += 12) {
      final id = mixer.u8(at + 4), target = mixer.u16(at + 6), value = mixer.i32(at + 8);
      if (target == 0x4000) {
        // The main volume, on top of the master's fader.
        if (id == 0) song.master.gain *= _knob(value / 12800 * unityVolume);
        continue;
      }
      if (target < base) continue;
      final i = (target - base) >> 6;
      if (i >= inserts.length) continue;
      final made = inserts[i].made!;
      switch (id) {
        case 0 || 1:
          (slots[(i << 6) | (target & 0x3F)] ??= {})[id] = value;
        case >= 64 && < 192:
          levels[(i, id - 64)] = value;
        case 192:
          made.gain *= _fader(value / 16000);
        case 193:
          made.pan = (value / 6400).clamp(-1.0, 1.0).toDouble();
        case 194:
          // To the right is towards mono.
          made.width = (1 - value / 64).clamp(0.0, 2.0).toDouble();
        case >= 208 && <= 226:
          (bands[i] ??= {})[id] = value;
      }
    }

    for (final (i, x) in inserts.indexed) {
      final made = x.made!;
      final equalizer = _insertEq(bands[i] ?? const {});
      for (final k in x.slots.keys.toList()..sort()) {
        final slot = x.slots[k]!;
        final fx = _effect(slot, made, i);
        if (fx == null) continue;
        final state = slots[(i << 6) | k] ?? const {};
        fx
          ..on = (state[0] ?? 1) != 0
          ..mix = fx.mix * ((state[1] ?? 12800) / 12800).clamp(0.0, 1.0).toDouble();
        slot.made = fx;
        made.effects.add(fx);
      }
      // Its own equalizer comes after the effects.
      if (equalizer != null) made.effects.add(equalizer);
      if (i == 0) continue;
      for (final (to, on) in x.routes.indexed) {
        if (on == 0 || to >= inserts.length || to == i) continue;
        final level = levels[(i, to)] ?? 12800;
        // Sent without being heard: it only controls something there.
        made.routes.add(
          DraftRoute(inserts[to].made!, level: level == 0 ? 1 : _fader(level / 16000), sidechain: level == 0),
        );
      }
      if (x.routes.isEmpty) made.routes.add(DraftRoute(song.master));
    }
  }

  /// The three bands every insert has.
  static DraftEffect? _insertEq(Map<int, int> v) {
    if ((v[208] ?? 0) == 0 && (v[209] ?? 0) == 0 && (v[210] ?? 0) == 0) return null;
    double hz(int? value) {
      // Where its knobs stand at first, and the pitch they then have.
      const known = [(0.0, 10.0), (5777.0, 90.0), (33145.0, 1500.0), (55825.0, 8000.0), (65536.0, 16000.0)];
      final x = (value ?? 0).clamp(0, 65536).toDouble();
      for (var i = 1; i < known.length; i++) {
        final (a, fa) = known[i - 1];
        final (b, fb) = known[i];
        if (x <= b) return fa * math.pow(fb / fa, (x - a) / (b - a));
      }
      return 16000;
    }

    return DraftEffect('Contour', {
      for (var b = 0; b < 3; b++) ...{
        'b${b + 1}On': 1,
        'b${b + 1}Type': const [1.0, 0.0, 2.0][b],
        'b${b + 1}Freq': hz(v[216 + b] ?? const [5777, 33145, 55825][b]),
        'b${b + 1}Gain': (v[208 + b] ?? 0) / 100,
        'b${b + 1}Q': _width((v[224 + b] ?? 17500) / 65536),
      },
    });
  }

  /// The quality of a band from how wide it was set (0..1).
  static double _width(double w) => (0.5 * math.pow(2, (0.6 - w) * 5)).clamp(0.1, 18.0).toDouble();

  DraftEffect? _effect(_Slot slot, DraftInsert insert, int index) {
    final d = slot.state;
    if (slot.plugin == 'Fruity Wrapper') return DraftEffect.plugin(_plugin(d, slot.name));
    final name = slot.plugin.isEmpty ? slot.name : slot.plugin;
    DraftEffect ours(String kind, Map<String, double> values, {double mix = 1}) {
      song.note(RemarkKind.replaced, name, kind);
      return song.effect(kind, values: values, send: true)..mix = mix.clamp(0.0, 1.0).toDouble();
    }

    switch (name.toLowerCase()) {
      case 'fruity parametric eq 2' when d.length >= 148:
        return ours('Contour', {
          for (var b = 0; b < 7; b++) ..._band(b, d.n(1 + b), d.n(8 + b), d.n(15 + b), d.n(22 + b), d.n(29 + b)),
          'output': d.n(36) / 100,
        });
      case 'fruity reeverb 2' when d.length >= 56:
        final dry = d.n(11) / 128, wet = d.n(13) / 128;
        return ours('Nave', {
          'lowCut': d.n(1).toDouble(),
          'highCut': d.n(2) * 100,
          'predelay': d.n(3).toDouble(),
          'size': d.n(4) / 100,
          'diffusion': d.n(5) / 100,
          'decay': d.n(6) / 10,
          'damping': d.n(7) * 100,
          'early': d.n(12) / 128,
        }, mix: wet + dry <= 0 ? 0 : wet / (wet + dry));
      case 'fruity delay 2' when d.length >= 32:
        final wet = d.n(1) / 128, dry = d.n(2) / 128;
        final division = _division(d.n(4) / 48);
        return ours('Relay', {
          'sync': 1,
          'divL': division,
          'divR': division,
          'feedback': (d.n(3) / 128).clamp(0.0, 1.0).toDouble(),
          'mode': d.n(6) == 2 ? 1 : 0,
        }, mix: wet + dry <= 0 ? 1 : wet / (wet + dry));
      case 'fruity limiter' when d.length >= 80:
        if (d.n(10) > 0) {
          final ratio = d.n(10) / 1000;
          return ours('Press', {
            'threshold': dbOfGain(d.n(9) / 1000),
            'ratio': ratio >= 0.95 ? 20 : 1 / (1 - ratio),
            'makeup': dbOfGain(d.n(1) / 1000),
            'mix': 1,
          });
        }
        return ours('Ceiling', {
          'gain': math.max(0, dbOfGain(d.n(1) / 1000)),
          'ceiling': math.min(0, dbOfGain(d.n(3) / 1000)),
        });
      case 'fruity compressor' when d.length >= 24:
        return ours('Press', {
          'threshold': d.n(0) / 10,
          'ratio': d.n(1) / 10,
          'makeup': d.n(2) / 10,
          'attack': d.n(3) / 10,
          'release': d.n(4).toDouble(),
          'mix': 1,
        });
      case 'fruity fast dist' when d.length >= 20:
        final limit = d.n(1).clamp(1, 10) / 10;
        return ours('Ember', {
          'mode': d.n(2) == 0 ? 2 : 1,
          'drive': dbOfGain(d.n(0) / 128 / limit).clamp(0.0, 48.0).toDouble(),
          'output': dbOfGain(d.n(4) / 128 * limit),
        }, mix: d.n(3) / 128);
      case 'fruity blood overdrive' when d.length >= 28:
        return ours('Ember', {'mode': 1, 'drive': (d.n(1) / 10000 * 24).clamp(0.0, 48.0).toDouble()});
      case 'fruity soft clipper' when d.length >= 8:
        return ours('Ceiling', {'ceiling': math.min(0, dbOfGain(d.n(1) / 160)), 'gain': 0});
      case 'soundgoodizer' when d.length >= 12:
        return ours('Press', {'threshold': -20, 'ratio': 2.5, 'makeup': 5, 'mix': 1}, mix: d.n(2) / 1000);
      case 'fruity balance' when d.length >= 8:
        insert.pan = (insert.pan + d.n(0) / 128).clamp(-1.0, 1.0).toDouble();
        if (d.n(1) == 256) return null;
        return ours('Span', {'width': 1, 'output': dbOfGain(d.n(1) / 256)});
      case 'fruity stereo enhancer' when d.length >= 16:
        return ours('Span', {'width': (1 - d.n(2) / 512).clamp(0.0, 2.0).toDouble(), 'output': dbOfGain(d.n(1) / 256)});
      case 'fruity filter' when d.length >= 20:
        final kinds = [(d.n(2), 0.0), (d.n(3), 4.0), (d.n(4), 2.0)]..sort((a, b) => b.$1.compareTo(a.$1));
        final steep = d.length >= 24 && d.n(5) != 0;
        return ours('Sweep', {
          'mode': kinds.first.$2 + (steep && kinds.first.$2 != 4 ? 1 : 0),
          'cutoff': _hz(d.n(0) / 1024),
          'resonance': (d.n(1) / 1024).clamp(0.0, 1.0).toDouble(),
        });
      case 'fruity send' when d.length >= 16:
        final to = d.n(3);
        if (to >= 0 && to < inserts.length && to != index) {
          insert.routes.add(DraftRoute(inserts[to].made!, level: d.n(2) / 256));
        }
        return null;
    }
    final like = song.effectLike(name);
    if (like?.kind == 'Nave' || like?.kind == 'Relay') {
      return DraftEffect(like!.kind!, {...like.values, 'mix': 1})..mix = 0.3;
    }
    return like;
  }

  static Map<String, double> _band(int b, int gain, int freq, int width, int type, int order) {
    // 0 off, 1 low pass, 2 band pass, 3 high pass, 4 notch, 5 low shelf,
    // 6 bell, 7 high shelf.
    final kind = const [0.0, 4.0, 6.0, 3.0, 5.0, 1.0, 0.0, 2.0][type.clamp(0, 7)];
    return {
      'b${b + 1}On': type == 0 || (type >= 5 && gain == 0) ? 0 : 1,
      'b${b + 1}Type': kind,
      'b${b + 1}Freq': _hz(freq / 65536),
      'b${b + 1}Gain': gain / 100,
      'b${b + 1}Q': _width(width / 65536),
      'b${b + 1}Slope': (order / 2).round().clamp(0, 3).toDouble(),
    };
  }

  /// The division of our delay nearest to a number of steps.
  static double _division(double steps) {
    const known = [0.5, 2 / 3, 1.0, 1.5, 4 / 3, 2.0, 3.0, 8 / 3, 4.0, 6.0, 16 / 3, 8.0, 12.0, 16.0];
    var best = 0;
    for (var i = 1; i < known.length; i++) {
      if ((known[i] - steps).abs() < (known[best] - steps).abs()) best = i;
    }
    return best.toDouble();
  }

  // ---- Plugins ----------------------------------------------------------------------

  /// A plugin from elsewhere: records of a number, a size and data.
  static DraftPlugin _plugin(Uint8List d, String shown) {
    final records = <int, Uint8List>{};
    for (var at = 4; at + 12 <= d.length;) {
      final size = d.u32(at + 4);
      if (d.u32(at + 8) != 0 || at + 12 + size > d.length) break;
      records[d.u32(at)] = Uint8List.sublistView(d, at + 12, at + 12 + size);
      at += 12 + size;
    }
    String text(int id) => String.fromCharCodes(records[id] ?? const []).replaceAll('\x00', '');
    final name = text(54).isEmpty ? shown : text(54);
    final path = text(55), vendor = text(56);
    final state = records[53] ?? _none;
    DraftPlugin make(String format, String id, Uint8List? state) =>
        DraftPlugin(format: format, id: id, name: name, vendor: vendor, path: path, state: state);

    final clap = text(58);
    if (clap.isNotEmpty) return make('clap', clap, state.length > 4 ? Uint8List.sublistView(state, 4) : null);
    final number = records[51]?.u32(0) ?? 0;
    if (number != 0) return make('vst2', vst2Id(number), _vst2(number, state));
    final long = records[52];
    // One for the Mac has no path.
    if (long == null || long.length < 16 || path.isEmpty) return make('', '', null);
    final id = vst3Id(long);
    for (var at = 4; at + 12 <= state.length;) {
      final size = state.u32(at + 4);
      if (state.u32(at + 8) != 0 || at + 12 + size > state.length) break;
      if (state.u32(at) == 3) {
        return make('vst3', id, vst3Preset(id, Uint8List.sublistView(state, at + 12, at + 12 + size)));
      }
      at += 12 + size;
    }
    return make('vst3', id, null);
  }

  static Uint8List? _vst2(int id, Uint8List d) {
    const header = 21;
    if (d.length <= header) return null;
    final size = d.u32(9);
    return size == 0 || header + size > d.length ? null : vst2Bank(id, Uint8List.sublistView(d, header, header + size));
  }

  // ---- Channels ---------------------------------------------------------------------

  static final _variable = RegExp('^%([^%]*)%');

  String _sample(_Channel c) {
    final path = c.sample.replaceFirst(_variable, '').replaceFirst(RegExp(r'^[\\/]+(?=.)'), '');
    final variable = _variable.firstMatch(c.sample)?[1] ?? '';
    return samples.idOf(variable.isEmpty ? c.sample : path, factory: variable.contains('FactoryData'));
  }

  void _makeChannels() {
    final driven = {for (final l in links) l.u16(10)};
    for (final c in channels.values) {
      if (c.type == 5 || c.type == 3) continue;
      final out = c.insert < inserts.length ? inserts[c.insert].made! : song.master;
      final name = c.name.isEmpty ? (c.plugin.isEmpty ? 'Sampler' : c.plugin) : c.name;
      if (c.isAudio) {
        // A sound on the playlist goes straight to the mixer: what is set on
        // its channel needs an insert of its own.
        if (c.pan.abs() > 0.02 || driven.contains(c.id)) {
          c.own = DraftInsert(name)
            ..gain = _knob(c.volume)
            ..pan = c.pan
            ..routes = [DraftRoute(out)];
          song.inserts.add(c.own!);
        }
        continue;
      }
      _channel(c, name, out);
    }
  }

  DraftChannel _channel(_Channel c, String name, DraftInsert out) {
    final made = c.made = DraftChannel(name)
      ..insert = out
      ..gain = _knob(c.volume);
    song.channels.add(made);
    final volume = c.envelopes.length > 1 ? c.envelopes[1] : _none;
    final shaped = volume.n(1) != 0;
    // A full knob is taken as ten seconds; the middle is about two.
    double seconds(int i) => math.pow(((volume.n(i) - 100) / 65436).clamp(0.0, 1.0), 2) * 10.0;
    made.params = made.params.copyWith(
      pan: c.pan,
      pitch: (c.levels.i32(8) / 100).clamp(-48.0, 48.0).toDouble(),
      mute: !c.on,
      rootKey: c.root,
      // Without an envelope the sound always plays to its end.
      oneShot: !shaped,
      attack: shaped ? seconds(3) : 0,
      decay: shaped ? seconds(5) : 0,
      sustain: shaped ? (volume.n(6) / 128).clamp(0.0, 1.0).toDouble() : 1,
      release: shaped ? math.max(0.01, seconds(7)) : 0.01,
      reverse: c.effects & 2 != 0,
      filter: c.plugin.isEmpty && c.cutoff < 1024 ? FilterType.lowPass : FilterType.off,
      cutoff: _hz(c.cutoff / 1024),
      resonance: (c.resonance / 1024).clamp(0.0, 1.0).toDouble(),
    );
    if (c.plugin == 'Fruity Wrapper') {
      made.plugin = _plugin(c.state, c.name);
    } else if (c.plugin.isEmpty) {
      if (c.sample.isNotEmpty) made.sampleId = _sample(c);
    } else {
      _native(made, c);
    }
    return made;
  }

  void _native(DraftChannel made, _Channel c) {
    final name = c.plugin.toLowerCase();
    if (name == 'fpc' || name.contains('drum') && !name.contains('synth')) {
      made.instrument = Instrument.kit();
      song.note(RemarkKind.replaced, c.plugin, 'Kitbox');
      return;
    }
    if (name.contains('soundfont')) {
      final font = RegExp(r'[^\x00-\x1f]{3,}\.sf2', caseSensitive: false).firstMatch(String.fromCharCodes(c.state))?[0];
      if (font != null) {
        final id = samples.idOf(font);
        made.instrument = Instrument.soundFont(id.startsWith('file:') ? id.substring(5) : font);
        return;
      }
    }
    if (c.sample.isNotEmpty) {
      made.sampleId = _sample(c);
      song.note(RemarkKind.replaced, c.plugin, 'Sampler');
      return;
    }
    song.instrumentLike(made, c.plugin, hint: hint);
    made.params = made.params.copyWith(filter: FilterType.off);
  }

  /// Everything that sounds when [id] is played: a layer plays others.
  List<DraftChannel> _sounding(int id, [int depth = 0]) {
    final c = channels[id];
    if (c == null || depth > 4) return const [];
    if (c.type == 3) return [for (final l in c.layers) ..._sounding(l, depth + 1)];
    if (c.made case final made?) return [made];
    if (c.type == 5 || c.sample.isEmpty) return const [];
    // A sound of the playlist that is played by notes as well.
    final out = c.own ?? (c.insert < inserts.length ? inserts[c.insert].made! : song.master);
    return [_channel(c, c.name, out)];
  }

  // ---- Patterns ---------------------------------------------------------------------

  void _makePatterns() {
    for (final id in patterns.keys.toList()..sort()) {
      final x = patterns[id]!;
      if (x.notes.isEmpty && x.name.isEmpty && !x.controlled) continue;
      final made = x.made = DraftPattern(x.name, length: x.length > 0 ? _ticks(x.length) : 0);
      for (var at = 0; at + 24 <= x.notes.length; at += 24) {
        final length = x.notes.u32(at + 8);
        final key = x.notes.u16(at + 12);
        if (key > 127) continue;
        final note = Note(
          start: _ticks(x.notes.u32(at)),
          length: length == 0 ? stepTicks : math.max(1, _ticks(length)),
          key: key,
          velocity: (x.notes.u8(at + 21) / 128).clamp(0.0, 1.0).toDouble(),
          pan: ((x.notes.u8(at + 20) - 64) / 64).clamp(-1.0, 1.0).toDouble(),
          slide: x.notes.u16(at + 4) & 8 != 0,
        );
        for (final channel in _sounding(x.notes.u16(at + 6))) {
          made.add(channel, note);
        }
      }
      if (x.controlled) song.note(RemarkKind.automation, x.name.isEmpty ? '$id' : x.name);
      song.patterns.add(made);
    }
  }

  // ---- Playlist ---------------------------------------------------------------------

  static int _recordSize(Uint8List d) {
    for (final size in const [88, 80, 60, 32]) {
      if (d.length % size != 0) continue;
      var fits = true;
      for (var at = 0; at < d.length && fits; at += size) {
        fits = d.u16(at + 4) == 20480;
      }
      if (fits) return size;
    }
    throw const FormatException('the playlist is not readable');
  }

  void _makePlaylist() {
    final chosen = arrangements[shown] ?? arrangements.values.firstOrNull;
    if (chosen == null) return;
    for (final a in arrangements.values) {
      if (a != chosen && a.clips.isNotEmpty) song.note(RemarkKind.dropped, a.name);
    }
    for (final m in chosen.markers) {
      if (m.beats == 0) {
        song.markers.add((tick: _ticks(m.at), name: m.name));
      } else if (m.at == 0) {
        song
          ..beatsPerBar = m.beats.clamp(1, 32)
          ..beatUnit = m.unit.clamp(1, 32);
      } else if (m.beats != song.beatsPerBar || m.unit != song.beatUnit) {
        song.note(RemarkKind.signature, '${m.beats}/${m.unit}');
      }
    }
    final d = chosen.clips;
    if (d.isEmpty) return;
    final size = _recordSize(d);
    final count = version.$1 > 12 || (version.$1 == 12 && version.$2 >= 9) || chosen.tracks.length > 199 ? 499 : 198;
    final records = [for (var at = 0; at < d.length; at += size) (at: at, row: count - d.u16(at + 12))]
        .where((r) => r.row >= 0)
        .toList();
    if (records.isEmpty) return;
    final used = {for (final r in records) r.row};
    // Rows as they are, but without a long way of empty ones.
    final last = used.reduce(math.max);
    final shownRows = last < 64 ? [for (var i = 0; i <= last; i++) i] : (used.toList()..sort());
    final rows = {
      for (final i in shownRows)
        i: DraftTrack(i < chosen.tracks.length ? chosen.tracks[i].name : '')
          ..mute = i < chosen.tracks.length && !chosen.tracks[i].on,
    };
    final more = <(int, DraftInsert), DraftTrack>{};

    /// Sounds of one row may go to different inserts here: each gets a row.
    DraftTrack rowFor(int row, DraftInsert insert) {
      final first = rows[row]!;
      first.insert ??= insert;
      if (first.insert == insert) return first;
      return more[(row, insert)] ??= DraftTrack(first.name)
        ..mute = first.mute
        ..insert = insert;
    }

    for (final (:at, :row) in records) {
      final item = d.u16(at + 6);
      final start = _ticks(d.u32(at));
      final length = math.max(1, _ticks(d.u32(at + 8)));
      final off = d.u16(at + 18) & 0x2000 != 0;
      if (item > 20480) {
        _patternClip(item - 20480, rows[row]!, start, length, d.u32(at + 24), off);
        continue;
      }
      final c = channels[item];
      if (c == null) continue;
      if (c.type == 5) {
        _curves(c, rows[row]!, start, length, d.f32(at + 24), off);
        continue;
      }
      if (c.sample.isEmpty) continue;
      final insert = c.own ?? (c.insert < inserts.length ? inserts[c.insert].made! : song.master);
      final clip = DraftClip.audio(rowFor(row, insert), _sample(c), start: start, length: length)
        ..name = c.name
        ..muted = off || !c.on
        ..gain = c.own == null ? _knob(c.volume) : 1;
      // Times are those of the song, after stretching.
      final from = math.max(0, d.f32(at + 24)) / 1000;
      _stretch(clip, c, from);
      if (size >= 60) {
        final ticksPerMs = song.tempo * ppq / 60000;
        final fadeIn = d.f32(at + 36), fadeOut = d.f32(at + 44), gain = d.f32(at + 52);
        if (fadeIn > 0) clip.fadeIn = math.min(length, (fadeIn * ticksPerMs).round());
        if (fadeOut > 0) clip.fadeOut = math.min(length, (fadeOut * ticksPerMs).round());
        if (gain > 0 && gain < 10) clip.gain *= gain;
      }
      song.clips.add(clip);
    }
    for (final i in shownRows) {
      song.tracks.add(rows[i]!);
      song.tracks.addAll([
        for (final MapEntry(:key, :value) in more.entries)
          if (key.$1 == i) value,
      ]);
    }
  }

  void _stretch(DraftClip clip, _Channel c, double from) {
    final s = c.settings;
    final pitch = s.i32(100) / 100;
    final whole = s.f32(96);
    final scale = math.pow(2, s.i32(104) / 10000).toDouble();
    final keeps = s.i32(108) != 0;
    clip
      ..pitch = pitch + c.levels.i32(8) / 100
      ..sourceOffset = from;
    if (whole > 0) {
      // The whole file was fitted to a length; how long it is by itself is
      // only known once it has been opened.
      clip
        ..mode = keeps ? StretchMode.stretch : StretchMode.resample
        ..fitSeconds = whole / events.resolution * 60 / song.tempo * scale
        ..guessSeconds = _guess(c.sample, whole / events.resolution);
    } else if ((scale - 1).abs() > 0.0005) {
      clip
        ..mode = keeps ? StretchMode.stretch : StretchMode.resample
        ..timeRatio = scale
        ..sourceOffset = from / scale;
    }
  }

  /// Seconds that [beats] of a loop last when its name says its tempo.
  static double _guess(String path, double beats) {
    final name = p.basenameWithoutExtension(SampleFinder.nameOf(path));
    final told =
        RegExp(r'(\d{2,3})\s*bpm', caseSensitive: false).firstMatch(name) ??
        RegExp(r'(?:^|[ _-])(\d{2,3})(?=$|[ _-])').allMatches(name).where((m) {
          final v = int.parse(m[1]!);
          return v >= 70 && v <= 190;
        }).firstOrNull;
    final bpm = int.tryParse(told?[1] ?? '') ?? 0;
    return bpm < 50 ? 0 : beats * 60 / bpm;
  }

  void _patternClip(int id, DraftTrack row, int start, int length, int from, bool off) {
    final x = patterns[id];
    final made = x?.made;
    if (made == null || made.notes.isEmpty) return;
    final offset = from == 0xFFFFFFFF ? 0 : _ticks(from);
    var shown = length;
    if (!x!.looped) {
      // Beyond its end there is nothing, unless it was told to repeat.
      final bar = math.max(stepTicks, song.beatsPerBar * ppq * 4 ~/ song.beatUnit);
      final own = made.length > 0 ? made.length : math.max(1, (made.lastTick / bar).ceil()) * bar;
      shown = math.min(length, own - offset);
      if (shown <= 0) return;
    }
    song.clips.add(DraftClip.pattern(row, made, start: start, length: shown, offset: offset)..muted = off);
  }

  // ---- Automation -------------------------------------------------------------------

  void _curves(_Channel c, DraftTrack row, int start, int length, double from, bool off) {
    final d = c.curve;
    final low = c.levels.u32(0) / 12800, high = c.levels.u32(4) / 12800;
    final raw = <(int, double, AutoCurve)>[];
    var beat = 0.0;
    for (var i = 0, at = 21; i < d.u32(17) && at + 24 <= d.length; i++, at += 24) {
      beat += math.max(0, d.f64(at));
      raw.add((
        (beat * ppq).round(),
        (low + d.f64(at + 8).clamp(0, 1) * (high - low)).clamp(0.0, 1.0).toDouble(),
        // How it gets here from the point before.
        switch (d.u8(at + 20)) {
          1 => AutoCurve.smooth,
          2 => AutoCurve.step,
          _ => AutoCurve.linear,
        },
      ));
    }
    if (raw.isEmpty) return;
    final offset = from > 0 ? (from * song.tempo * ppq / 60000).round() : 0;
    for (final link in links.where((l) => l.u16(2) == c.id)) {
      final what = _target(link.u16(8), link.u16(10));
      if (what == null) {
        song.note(RemarkKind.automation, c.name);
        continue;
      }
      song.clips.add(
        DraftClip.automation(
            row,
            what.$1,
            [
              for (final (i, x) in raw.indexed)
                (tick: x.$1, value: what.$2(x.$2), curve: i + 1 < raw.length ? raw[i + 1].$3 : AutoCurve.linear),
            ],
            start: start,
            length: length,
            offset: offset,
          )
          ..name = c.name
          ..title = c.name
          ..muted = off,
      );
    }
  }

  /// What a link controls, and the value there for a knob position.
  (DraftTarget, double Function(double))? _target(int parameter, int target) {
    double bipolar(double v) => v * 2 - 1;
    final native = parameter & 0x8000 != 0;
    final index = parameter & 0x7FFF;
    if (target == 0x4000 && !native) {
      return switch (index) {
        0 => ((owner: song.master, field: 'vol'), (v) => _knob(v * unityVolume)),
        5 => ((owner: song, field: ''), (v) => 10 + v * 512),
        _ => null,
      };
    }
    if (target >= base) {
      final i = (target - base) >> 6, k = target & 0x3F;
      if (i >= inserts.length) return null;
      final insert = inserts[i];
      if (!native) {
        final slot = insert.slots[k]?.made;
        return switch (index - 0x1F00) {
          1 when slot != null => ((owner: slot, field: 'mix'), (v) => v),
          192 => ((owner: insert.made!, field: 'vol'), _fader),
          193 => ((owner: insert.made!, field: 'pan'), bipolar),
          194 => ((owner: insert.made!, field: 'width'), (v) => 1 - bipolar(v)),
          _ => null,
        };
      }
      final slot = insert.slots[k];
      final fx = slot?.made;
      if (fx == null) return null;
      if (fx.plugin case final plugin?) {
        return _indexed(plugin, index) ? ((owner: fx, field: '$index'), (v) => v) : null;
      }
      return switch ((slot!.plugin.toLowerCase(), index)) {
        ('fruity parametric eq 2', < 7) => ((owner: fx, field: 'b${index + 1}Gain'), (v) => v * 36 - 18),
        ('fruity parametric eq 2', < 14) => ((owner: fx, field: 'b${index - 6}Freq'), _hz),
        ('fruity parametric eq 2', < 21) => ((owner: fx, field: 'b${index - 13}Q'), _width),
        ('fruity filter', 0) => ((owner: fx, field: 'cutoff'), _hz),
        ('fruity filter', 1) => ((owner: fx, field: 'resonance'), (v) => v),
        _ => null,
      };
    }
    final c = channels[target];
    if (c == null) return null;
    if (c.own case final own? when !native) {
      return switch (index) {
        0 => ((owner: own, field: 'vol'), _knob),
        1 => ((owner: own, field: 'pan'), bipolar),
        _ => null,
      };
    }
    final made = c.made;
    if (made == null) return null;
    if (native) {
      final plugin = made.plugin;
      return plugin != null && _indexed(plugin, index) ? ((owner: made, field: '$index'), (v) => v) : null;
    }
    return switch (index) {
      0 => ((owner: made, field: 'vol'), _knob),
      1 => ((owner: made, field: 'pan'), bipolar),
      // Two semitones each way, unless the range was changed.
      4 => ((owner: made, field: 'pitch'), (v) => bipolar(v) * 2),
      _ => null,
    };
  }

  /// Only for VST2 the number of a parameter is also its name; the others
  /// count them in an order that only the plugin knows.
  static bool _indexed(DraftPlugin plugin, int index) {
    if (plugin.format != 'vst2') return false;
    plugin.params[index] = PluginParamRange('$index', 0, 1);
    return true;
  }
}
