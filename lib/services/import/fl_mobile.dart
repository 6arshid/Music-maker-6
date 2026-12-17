import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../model/project.dart';
import 'draft.dart';
import 'equivalents.dart';
import 'samples.dart';

/// Reads an FL Studio Mobile song (`.flm`): chunks with a name of four
/// letters and a size, some of which hold others. First come the racks
/// (devices and levels), then in the same order their channels (tracks and
/// clips).
DraftSong readFlMobile(Uint8List bytes, {required String folder, List<String> libraries = const []}) {
  if (bytes.length < 12 || ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != '10LF') {
    throw const FormatException('not an FL Studio Mobile song');
  }
  final chunks = _Chunk.list(bytes, 4);
  if (chunks == null) throw const FormatException('the song is damaged');
  return _Mobile(chunks, folder, libraries).read();
}

class _Chunk {
  _Chunk(this.tag, this.data);

  final String tag;
  final Uint8List data;

  /// What is in it. Some begin with numbers and letters of their own: the
  /// chunks start where they fill the rest without a gap.
  late final List<_Chunk> parts = () {
    for (var from = 0; from <= 24; from += 4) {
      if (list(data, from) case final found?) return found;
    }
    return const <_Chunk>[];
  }();

  Uint8List? operator [](String tag) => parts.where((x) => x.tag == tag).firstOrNull?.data;

  static bool _letter(int c) =>
      c >= 0x30 && c <= 0x39 || c >= 0x41 && c <= 0x5A || c >= 0x61 && c <= 0x7A || c == 0x20 || c == 0x5F;

  /// The chunks from [from] to the end; null when they do not end there.
  static List<_Chunk>? list(Uint8List d, int from) {
    final out = <_Chunk>[];
    var at = from;
    while (at + 8 <= d.length) {
      for (var i = 0; i < 4; i++) {
        if (!_letter(d[at + i])) return null;
      }
      final size = d.u32(at + 4);
      if (at + 8 + size > d.length) return null;
      out.add(_Chunk(String.fromCharCodes(d, at, at + 4), Uint8List.sublistView(d, at + 8, at + 8 + size)));
      at += 8 + size;
    }
    return out.isEmpty || at != d.length ? null : out;
  }
}

extension on Uint8List {
  int u8(int at) => at < length ? this[at] : 0;
  int u16(int at) => u8(at) | u8(at + 1) << 8;
  int u32(int at) => u16(at) | u16(at + 2) << 16;
  int i16(int at) => u16(at).toSigned(16);
  int i32(int at) => u32(at).toSigned(32);

  double f32(int at, [double def = 0]) {
    if (at + 4 > length) return def;
    final v = ByteData.sublistView(this).getFloat32(at, Endian.little);
    return v.isFinite ? v : def;
  }

  double f64(int at, [double def = 0]) {
    if (at + 8 > length) return def;
    final v = ByteData.sublistView(this).getFloat64(at, Endian.little);
    return v.isFinite ? v : def;
  }

  String text(int from) {
    if (from >= length) return '';
    final end = indexOf(0, from);
    return utf8.decode(sublist(from, end < 0 ? length : end), allowMalformed: true);
  }
}

/// What a rack holds, by the number of its kind.
const _instruments = {
  0x00: 'MiniSynth',
  0x01: 'DirectWave',
  0x02: 'GMS',
  0x13: 'Transistor Bass',
  0x17: 'SuperSaw',
  0x21: 'Slicer',
};
const _effects = {
  0x03: 'Equalizer',
  0x04: 'Multi FX',
  0x05: 'Limiter',
  0x06: 'Distortion',
  0x07: 'Graphic EQ',
  0x08: 'Compressor',
  0x09: 'Filter',
  0x0A: 'Auto Ducker',
  0x0B: 'Chorus',
  0x0C: 'Reverb',
  0x0D: 'Flanger',
  0x0E: 'Phaser',
  0x0F: 'Stereoizer',
  0x10: 'Trance Delay',
  0x12: 'Tape Delay',
  0x14: 'Leveler',
  0x1C: 'Limiter 2',
  0x1D: 'Auto Ducker 2',
  0x22: 'Spacer',
  0x23: 'Reverb 2',
  0x24: 'Multiband Compressor',
  0x28: 'Comb Filter',
  0x29: 'Waveshaper',
  0x2B: 'Wow & Flutter',
  0x2E: 'Tremolo',
};

class _Module {
  _Module(_Chunk c)
    : type = c.data.u32(0),
      id = c.data.u32(4),
      values = c['PRMS'] ?? Uint8List(0),
      group = c['DESC']?.text(0) ?? '',
      preset = c['DESC']?.text(256) ?? '';

  final int type;
  final int id;
  final Uint8List values;

  /// The folder and the name of the preset it was made from.
  final String group;
  final String preset;

  DraftChannel? channel;
  DraftEffect? effect;

  bool get plays => _instruments.containsKey(type);
  bool get on => v(0, 1) > 0.5;
  String get name => _instruments[type] ?? _effects[type] ?? '';

  /// Setting [i], mostly 0..1.
  double v(int i, [double def = 0.5]) => values.f32(4 * i, def);
}

class _Pad {
  _Pad(this.sample, this.name, this.values);

  final String sample;
  final String name;
  final Uint8List values;
  DraftChannel? channel;

  double v(int i, double def) => values.f32(4 * i, def);
}

class _Rack {
  _Rack(this.insert);

  final DraftInsert insert;
  int output = -1;
  final List<_Module> modules = [];
  final Map<int, _Pad> pads = {};
}

class _Mobile {
  _Mobile(this.chunks, String folder, List<String> libraries) {
    samples = SampleFinder(song, folder, libraries: libraries);
  }

  final List<_Chunk> chunks;
  final song = DraftSong('FL Studio Mobile');
  late final SampleFinder samples;

  /// Positions are in parts of a quarter note.
  static const _units = 128;
  static int _ticks(num units) => (units * ppq / _units).round();
  static int _beats(double beats) => (beats * ppq).round();

  DraftSong read() {
    final tempo = chunks.where((c) => c.tag == 'HEAD').firstOrNull?.data.f64(0x108) ?? 0;
    if (tempo >= 10 && tempo <= 1000) song.tempo = tempo;
    if (chunks.where((c) => c.tag == 'TDIV').firstOrNull?.data case final d?
        when d.length >= 2 && d[0] >= 1 && d[0] <= 32 && const {1, 2, 4, 8, 16, 32}.contains(d[1])) {
      song
        ..beatsPerBar = d[0]
        ..beatUnit = d[1];
    }
    final racks = chunks.where((c) => c.tag == 'RACK').toList();
    final channels = chunks.where((c) => c.tag == 'CHNL').toList();
    if (channels.isEmpty) throw const FormatException('the song has no channels');

    final made = <_Rack>[];
    final buses = <int, DraftInsert>{};
    for (final (i, c) in channels.indexed) {
      final head = c['CHHD'] ?? Uint8List(0);
      final kind = c.data.u32(0);
      final insert = kind == 0 && i == 0 ? song.master : DraftInsert(head.text(0));
      if (insert != song.master) song.inserts.add(insert);
      final rack = _Rack(insert);
      made.add(rack);
      if (i >= racks.length) continue;
      _levels(racks[i], rack);
      if (kind & 0x80 != 0) buses[racks[i]['RHED']?.i32(8) ?? -1] = insert;
    }
    for (final rack in made) {
      if (rack.insert != song.master) {
        final to = buses[rack.output];
        rack.insert.routes.add(DraftRoute(to == null || to == rack.insert ? song.master : to));
      }
      _devices(rack);
    }
    for (final (i, c) in channels.indexed) {
      _tracks(c, made[i]);
    }
    return song;
  }

  /// Decibels of a level that changes nothing at [unity]. Measured on
  /// presets that say theirs in their names (-12 to +6 dB).
  static double _db(double v, [double unity = 0.738]) => (v - unity) * 47;

  /// A fader, which is silent at its end.
  static double _gain(double v) => v <= 0 ? 0 : gainOfDb(_db(v, 0.853)) * math.min(1, v / 0.03);
  static double _pan(double v) => (v * 2 - 1).clamp(-1.0, 1.0).toDouble();
  static double _hz(double v) => (20 * math.pow(1000, v.clamp(0, 1))).toDouble();
  static double _bandHz(double v) => (32 * math.pow(545, v.clamp(0, 1))).toDouble();

  void _levels(_Chunk c, _Rack rack) {
    final head = c['RHED'], levels = c['RPRM'];
    rack.output = head?.i32(12) ?? -1;
    if (levels != null) {
      rack.insert
        ..gain = _gain(levels.f32(0, 0.853))
        ..pan = _pan(levels.f32(4, 0.5));
    }
    for (final x in c.parts) {
      if (x.tag == 'RMOd') rack.modules.add(_Module(x));
      if (x.tag != 'RSMP') continue;
      for (final s in x.parts.where((s) => s.tag == 'SMPl')) {
        final head = s['MAIN'];
        if (head == null) continue;
        final path = _path(s);
        if (path.isEmpty) continue;
        rack.pads[head.f64(4, -1).round()] = _Pad(path, head.text(12), s['PRMS'] ?? Uint8List(0));
      }
    }
  }

  /// Where a sound is. Those of the program begin with a mark for its folder.
  String _path(_Chunk s) {
    final d = s['PTH1'];
    if (d == null || d.length < 3) return '';
    final raw = utf8.decode(Uint8List.sublistView(d, 2), allowMalformed: true);
    return raw.replaceFirst('@R@', '').replaceAll('\x00', '').replaceFirst(RegExp(r'^[\\/]+'), '');
  }

  String _sample(String path) => samples.idOf(path, factory: path.startsWith('Drum Samples'));

  // ---- Devices ----------------------------------------------------------------------

  void _devices(_Rack rack) {
    final insert = rack.insert;
    for (final m in rack.modules) {
      if (m.plays) {
        final channel = m.channel = DraftChannel(
          rack.modules.where((x) => x.plays).length > 1 && m.preset.isNotEmpty && m.preset != 'Default'
              ? '${insert.name} · ${m.preset}'
              : insert.name,
        )..insert = insert;
        song.channels.add(channel);
        song.instrumentLike(channel, m.name, hint: '${m.group} ${m.preset} ${insert.name}');
        if (!m.on) channel.params = channel.params.copyWith(mute: true);
        continue;
      }
      final fx = m.effect = _effect(m, insert);
      if (fx == null) continue;
      fx.on = m.on;
      insert.effects.add(fx);
    }
  }

  DraftEffect? _effect(_Module m, DraftInsert insert) {
    final v = m.v;
    DraftEffect ours(String kind, Map<String, double> values, {double mix = 1}) {
      song.note(RemarkKind.replaced, m.name, kind);
      return song.effect(kind, values: values, send: true)..mix = mix.clamp(0.0, 1.0).toDouble();
    }

    switch (m.type) {
      case 0x03:
        return ours('Contour', {
          for (var b = 0; b < 4; b++) ..._band(b, v(1 + 4 * b), v(2 + 4 * b), v(3 + 4 * b), v(4 + 4 * b)),
          for (var b = 4; b < 7; b++) 'b${b + 1}On': 0,
        });
      case 0x07:
        return ours('Contour', {
          for (var b = 0; b < 8; b++) ...{
            'b${b + 1}On': 1,
            'b${b + 1}Type': b == 0
                ? (v(1) < 0.02 ? 3 : 1)
                : b == 7
                ? (v(8) < 0.02 ? 4 : 2)
                : 0,
            'b${b + 1}Freq': const [80.0, 170.0, 350.0, 750.0, 1600.0, 3400.0, 7000.0, 12000.0][b],
            'b${b + 1}Gain': (v(1 + b) - 0.5) * 36,
            'b${b + 1}Q': 1,
          },
        });
      case 0x04:
        return _pad(m, ours);
      case 0x05:
        // The lower the threshold, the louder it makes everything below it.
        return ours('Ceiling', {'gain': (1 - v(1, 1)).clamp(0.0, 1.0) * 18, 'ceiling': -0.3});
      case 0x06:
        final crush = v(2, 0);
        return crush > 0.02 && crush > v(1, 0)
            ? ours('Mosaic', {'bits': 16 - 12 * crush, 'downsample': 1 + 24 * crush * crush})
            : ours('Ember', {'mode': 1, 'drive': v(1, 0) * 36, 'output': -v(1, 0) * 9});
      case 0x09:
        final type = v(3, 0), steep = v(4, 0) > 0.25 ? 1 : 0;
        return ours('Sweep', {
          'mode': type < 0.25
              ? 0.0 + steep
              : type < 0.75
              ? 4
              : 2.0 + steep,
          'cutoff': _hz(v(1, 1)),
          'resonance': v(2, 0.2).clamp(0.0, 1.0).toDouble(),
        });
      case 0x0A || 0x1D:
        return ours('Tide', {'source': 1, 'rate': 2, 'depth': v(1, 1) * 30, 'shape': v(3).clamp(0.0, 1.0).toDouble()});
      case 0x0B:
        return ours('Tandem', {'rate': 0.1 + 2 * v(1) * v(1), 'depth': v(2), 'mix': 1}, mix: v(4, 0.7) / 2);
      case 0x0C:
        final size = v(1, 0.4);
        return ours('Nave', {'size': size, 'decay': 0.5 + 12 * size * size}, mix: v(3, 0.4) * 0.7);
      case 0x23:
        final size = v(3), dry = v(7, 0.8), wet = v(9);
        final part = math.pow(wet / math.max(0.05, dry), 4);
        return ours('Nave', {'size': size, 'decay': 0.3 + 8 * size * size}, mix: part / (1 + part));
      case 0x0F:
        return ours('Span', {'width': 1 + v(1) / 2});
      case 0x10 || 0x12:
        final trance = m.type == 0x10;
        final division = _division(0.5 * math.pow(trance ? 8 : 32, v(1)));
        return ours('Relay', {
          'sync': 1,
          'divL': division,
          'divR': division,
          'feedback': v(2, 0.4),
          'mode': trance ? 0 : 1,
        }, mix: v(3, 1) * 0.35);
      case 0x14:
        insert.pan = (insert.pan + _pan(v(2))).clamp(-1.0, 1.0).toDouble();
        return ours('Span', {'width': 1, 'output': _db(v(1, 0.738))});
    }
    final name = m.name;
    if (name.isEmpty) {
      song.note(RemarkKind.dropped, '${insert.name}: ${m.preset.isEmpty ? '?' : m.preset}');
      return null;
    }
    return song.effectLike(name);
  }

  /// One device with several effects on two axes; its first setting says
  /// which.
  DraftEffect? _pad(_Module m, DraftEffect Function(String, Map<String, double>, {double mix}) ours) {
    final v = m.v;
    final mix = v(4);
    switch ((v(1, 0) * 7).round()) {
      case 0:
        final division = _division(0.5 * math.pow(8, v(2)));
        return ours('Relay', {'sync': 1, 'divL': division, 'divR': division, 'feedback': v(3) * 0.8}, mix: mix);
      case 1:
        return ours('Nave', {'size': v(2), 'decay': 0.5 + 10 * v(2) * v(2)}, mix: mix);
      case 2:
        return ours('Sweep', {'mode': 1, 'cutoff': _hz(v(2)), 'resonance': v(3) / 2});
      case 3:
        return ours('Sweep', {'mode': 3, 'cutoff': _hz(v(2)) / 4, 'resonance': v(3) / 2});
      case 4:
        return ours('Jet', {'mix': 1}, mix: mix / 2);
      case 5:
        return ours('Swirl', {'mix': 1}, mix: mix / 2);
    }
    song.note(RemarkKind.dropped, m.name);
    return null;
  }

  static Map<String, double> _band(int b, double gain, double freq, double width, double type) {
    final low = type < 0.25, high = type > 0.75;
    // A shelf that is all the way down cuts.
    final cuts = gain < 0.02 && (low || high);
    return {
      'b${b + 1}On': (gain - 0.5).abs() < 0.004 ? 0 : 1,
      'b${b + 1}Type': low ? (cuts ? 3 : 1) : (high ? (cuts ? 4 : 2) : 0),
      'b${b + 1}Freq': _bandHz(freq),
      'b${b + 1}Gain': (gain - 0.5) * 36,
      'b${b + 1}Q': cuts ? 0.71 : (0.5 * math.pow(2, (0.7 - width) * 5)).clamp(0.1, 18.0).toDouble(),
    };
  }

  /// The division of our delay nearest to a number of steps.
  static double _division(num steps) {
    const known = [0.5, 2 / 3, 1.0, 1.5, 4 / 3, 2.0, 3.0, 8 / 3, 4.0, 6.0, 16 / 3, 8.0, 12.0, 16.0];
    var best = 0;
    for (var i = 1; i < known.length; i++) {
      if ((known[i] - steps).abs() < (known[best] - steps).abs()) best = i;
    }
    return best.toDouble();
  }

  /// The channel that plays a drum pad, made when a note needs it.
  DraftChannel? _padChannel(_Rack rack, int index) {
    final pad = rack.pads[index];
    if (pad == null) return null;
    if (pad.channel case final made?) return made;
    final name = pad.name.isNotEmpty ? pad.name : SampleFinder.nameOf(pad.sample).replaceFirst(RegExp(r'\.\w+$'), '');
    double seconds(double v) => 10 * v * v * v;
    final decay = pad.v(7, 1), sustain = pad.v(8, 1);
    final shaped = decay < 0.99 || sustain < 0.99;
    final channel = pad.channel = DraftChannel(name)
      ..insert = rack.insert
      ..sampleId = _sample(pad.sample)
      ..gain = _gain(pad.v(0, 0.853));
    channel.params = channel.params.copyWith(
      pan: _pan(pad.v(1, 0.5)),
      pitch: ((pad.v(2, 0.5) - 0.5) * 24).clamp(-48.0, 48.0).toDouble(),
      oneShot: !shaped,
      attack: shaped ? seconds(pad.v(6, 0)) : 0,
      decay: shaped ? math.max(0.01, seconds(decay)) : 0,
      sustain: shaped ? sustain.clamp(0.0, 1.0).toDouble() : 1,
      release: shaped ? math.max(0.01, seconds(pad.v(9, 0.3))) : 0.01,
    );
    song.channels.add(channel);
    return channel;
  }

  // ---- Tracks -----------------------------------------------------------------------

  void _tracks(_Chunk c, _Rack rack) {
    final name = rack.insert.name;
    for (final t in c.parts.where((t) => t.tag == 'TRKH')) {
      final head = t['DESc'];
      final clips = t.parts.where((x) => x.tag == 'CLIP').toList();
      if (head == null || clips.isEmpty) continue;
      final kind = head.u32(0) & 0xFF;
      final what = head.text(28);
      final row = DraftTrack(kind == 1 && what.isNotEmpty ? '$name · $what' : name)..insert = rack.insert;
      final before = song.clips.length;
      switch (kind) {
        case 0 || 3:
          for (final x in clips) {
            _notes(x, row, rack, drums: kind == 3);
          }
        case 1:
          _automation(clips, row, rack, head.i32(4), head.i32(8), what);
        case 2:
          for (final x in clips) {
            _audio(x, row);
          }
      }
      if (song.clips.length > before) song.tracks.add(row);
    }
  }

  /// Where a clip is: its place, how long it plays (0 = as long as it is),
  /// how long what it repeats is, and where in that it starts.
  static ({int start, int length, int whole, int offset, double own}) _place(_Chunk clip) {
    final h = clip['CLHd'] ?? Uint8List(0);
    final whole = math.max(0, _beats(h.f64(8)));
    final length = math.max(0, _beats(h.f64(0)));
    return (
      start: _ticks(clip.data.u32(0)),
      length: length == 0 ? whole : length,
      whole: whole,
      offset: math.max(0, _beats(h.f64(16))),
      own: math.max(0, h.f64(28)),
    );
  }

  /// The records of notes or points: the size of one, then all of them.
  static List<Uint8List> _records(_Chunk clip) {
    final d = clip['EVN2'];
    if (d == null) return const [];
    final size = d.u16(0);
    return [
      if (size >= 18)
        for (var at = 2; at + size <= d.length; at += size) Uint8List.sublistView(d, at, at + size),
    ];
  }

  void _notes(_Chunk clip, DraftTrack row, _Rack rack, {required bool drums}) {
    final (:start, :length, :whole, :offset, own: _) = _place(clip);
    final pattern = DraftPattern(row.name, length: whole, shared: true);
    for (final r in _records(clip)) {
      final key = r.i16(12);
      final at = _ticks(r.u32(0));
      if (key < 0 || key > 127 || (whole > 0 && at >= whole)) continue;
      final note = Note(
        start: at,
        length: math.max(1, _beats(r.f64(4))),
        key: drums ? 60 : key,
        velocity: r.u8(14) / 255,
      );
      if (drums) {
        if (_padChannel(rack, key) case final channel?) pattern.add(channel, note);
      } else {
        for (final m in rack.modules) {
          if (m.channel case final channel?) pattern.add(channel, note);
        }
      }
    }
    if (pattern.notes.isEmpty) return;
    final shown = length > 0 ? length : pattern.lastTick;
    if (shown <= 0) return;
    song.patterns.add(pattern);
    song.clips.add(DraftClip.pattern(row, pattern, start: start, length: shown, offset: offset));
  }

  void _audio(_Chunk clip, DraftTrack row) {
    final sound = clip.parts.where((x) => x.tag == 'CLSm').firstOrNull;
    final path = sound == null ? '' : _path(sound);
    if (path.isEmpty) return;
    final (:start, :length, :whole, :offset, :own) = _place(clip);
    final most = own > 0 ? _beats(own) - offset : length;
    final shown = (clip['CLHd']?.f64(0) ?? 0) > 0 ? math.min(length, most) : most;
    if (shown <= 0) return;
    final seconds = 60 / song.tempo;
    final values = sound!['PRMS'] ?? Uint8List(0);
    final rates = sound['STRC'] ?? Uint8List(0);
    final made = DraftClip.audio(row, _sample(path), start: start, length: shown)
      ..name = SampleFinder.nameOf(path).replaceFirst(RegExp(r'\.\w+$'), '')
      ..gain = _gain(values.f32(0, 0.853))
      ..pitch = (values.f32(8, 0.5) - 0.5) * 24
      ..sourceOffset = offset / ppq * seconds;
    // It says how long it is, which only matters when it was stretched.
    if (own > 0 && ((rates.f64(1, 1) - 1).abs() > 0.001 || (rates.f64(9, 1) - 1).abs() > 0.001)) {
      made
        ..mode = StretchMode.stretch
        ..fitSeconds = own * seconds;
    }
    song.clips.add(made);
  }

  // ---- Automation -------------------------------------------------------------------

  void _automation(List<_Chunk> clips, DraftTrack row, _Rack rack, int module, int parameter, String name) {
    final targets = _targets(rack, module, parameter);
    final shown = row.name;
    if (targets.isEmpty) {
      song.note(RemarkKind.automation, shown);
      return;
    }
    for (final clip in clips) {
      final (:start, :length, :whole, :offset, own: _) = _place(clip);
      final records = _records(clip)..sort((a, b) => a.u32(0).compareTo(b.u32(0)));
      if (records.isEmpty || length <= 0) continue;
      for (final (target, map) in targets) {
        final points = <DraftPoint>[
          for (final (i, r) in records.indexed)
            (
              tick: _ticks(r.u32(0)),
              value: map(r.u16(16) / 65535),
              // A point says how the curve got there: at once, or from the
              // one before.
              curve: i + 1 < records.length && records[i + 1].i16(12) < 0 ? AutoCurve.linear : AutoCurve.step,
            ),
        ];
        // It repeats, which clips of ours do not.
        final every = whole > 0 ? whole : offset + length;
        for (var from = 0; from < length;) {
          final inside = (offset + from) % every;
          final part = math.min(every - inside, length - from);
          song.clips.add(
            DraftClip.automation(row, target, points, start: start + from, length: part, offset: inside)
              ..name = shown
              ..title = name,
          );
          from += part;
        }
      }
    }
  }

  List<(DraftTarget, double Function(double))> _targets(_Rack rack, int module, int parameter) {
    double same(double v) => v;
    if (module <= 0) {
      return switch (parameter) {
        0 => [((owner: rack.insert, field: 'vol'), _gain)],
        1 => [((owner: rack.insert, field: 'pan'), _pan)],
        4 => [
          for (final m in rack.modules)
            if (m.channel case final channel?) ((owner: channel, field: 'pitch'), (v) => (v * 2 - 1) * 2),
        ],
        _ => const [],
      };
    }
    final m = rack.modules.where((m) => m.id == module).firstOrNull;
    if (m == null) return const [];
    if (m.channel case final channel?) {
      if (parameter != 0) return const [];
      // Turned on and off: its sound comes and goes.
      channel.params = channel.params.copyWith(mute: false);
      final full = channel.gain;
      return [((owner: channel, field: 'vol'), (v) => v > 0.5 ? full : 0)];
    }
    final fx = m.effect;
    if (fx == null) return const [];
    if (parameter == 0) {
      fx.on = true;
      final full = fx.mix;
      return [((owner: fx, field: 'mix'), (v) => v > 0.5 ? full : 0)];
    }
    final (String, double Function(double))? found = switch ((m.type, parameter)) {
      (0x03, _) when parameter <= 16 && parameter % 4 == 1 => ('b${parameter ~/ 4 + 1}Gain', (v) => (v - 0.5) * 36),
      (0x03, _) when parameter <= 16 && parameter % 4 == 2 => ('b${parameter ~/ 4 + 1}Freq', _bandHz),
      (0x07, >= 1 && <= 8) => ('b${parameter}Gain', (v) => (v - 0.5) * 36),
      (0x09, 1) => ('cutoff', _hz),
      (0x09, 2) => ('resonance', same),
      (0x0A || 0x1D, 1) => ('depth', (v) => v * 30),
      (0x0A || 0x1D, 3) => ('shape', same),
      (0x0C, 3) => ('mix', (v) => v * 0.7),
      (0x10 || 0x12, 2) => ('feedback', same),
      (0x10 || 0x12, 3) => ('mix', (v) => v * 0.35),
      (0x14, 1) => ('output', _db),
      (0x23, 9) => (
        'mix',
        (v) {
          final part = math.pow(v / math.max(0.05, m.v(7, 0.8)), 4);
          return part / (1 + part);
        },
      ),
      (0x04, 2) when fx.kind == 'Sweep' => ('cutoff', _hz),
      (0x04, 3) when fx.kind == 'Sweep' => ('resonance', (v) => v / 2),
      (0x04, 4) when fx.kind == 'Relay' || fx.kind == 'Nave' => ('mix', same),
      (0x06, 1) when fx.kind == 'Ember' => ('drive', (v) => v * 36),
      _ => null,
    };
    if (found == null) return const [];
    // A band that moves has to be heard.
    if (m.type == 0x03) fx.values['b${(parameter - 1) ~/ 4 + 1}On'] = 1;
    return [((owner: fx, field: found.$1), found.$2)];
  }
}
