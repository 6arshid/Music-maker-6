import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibDecoder;
import 'package:path/path.dart' as p;

import '../../model/project.dart';
import 'draft.dart';
import 'equivalents.dart';
import 'plugin_state.dart';
import 'samples.dart';
import 'xml.dart';

/// Reads an LMMS project: `.mmp` (XML) or `.mmpz` (the same, compressed).
DraftSong readLmms(Uint8List bytes, {required String folder, List<String> libraries = const []}) {
  // Compressed files start with the size as four bytes.
  final text = bytes.isNotEmpty && bytes.first == 0x3C
      ? bytes
      : const ZLibDecoder().decodeBytes(Uint8List.sublistView(bytes, 4));
  final root = parseXml(utf8.decode(text, allowMalformed: true));
  if (!root.name.contains('lmms-project')) throw const FormatException('not an LMMS project');
  return _Lmms(root, folder, libraries).read();
}

/// 48 ticks to a quarter note there.
const _tick = ppq ~/ 48;

class _Lmms {
  _Lmms(this.root, this.folder, List<String> libraries) {
    samples = SampleFinder(song, folder, libraries: libraries);
  }

  final XmlNode root;
  final String folder;
  final song = DraftSong('LMMS');
  late final SampleFinder samples;

  /// What an automatable value (by its id) is in our song.
  final targets = <String, ({DraftTarget target, double Function(double) map, String name})>{};

  /// Names of automated values that we have nothing for.
  final others = <String, String>{};
  final inserts = <int, DraftInsert>{};

  /// Channels with notes that have a length.
  final held = <DraftChannel>{};
  late final int keyShift;
  late final int bar;

  /// The value of [key], which is an attribute, or an element when the
  /// value is automated.
  static double? number(XmlNode? e, String key) => double.tryParse(e?[key] ?? e?.child(key)?['value'] ?? '');

  static double value(XmlNode? e, String key, double def) {
    final v = number(e, key);
    return v == null || !v.isFinite ? def : v;
  }

  /// Remembers what the automatable [key] of [e] controls.
  void link(XmlNode? e, String key, DraftTarget target, {double scale = 1, String name = ''}) {
    final id = e?.child(key)?['id'];
    if (id != null) targets[id] = (target: target, map: (v) => v * scale, name: name);
  }

  DraftSong read() {
    final head = root.child('head');
    song
      ..tempo = value(head, 'bpm', 140)
      ..beatsPerBar = value(head, 'timesig_numerator', 4).round().clamp(1, 32)
      ..beatUnit = value(head, 'timesig_denominator', 4).round().clamp(1, 32)
      ..master.gain = value(head, 'mastervol', 100) / 100;
    link(head, 'bpm', (owner: song, field: ''));
    bar = math.max(1, 192 * song.beatsPerBar ~/ song.beatUnit);
    // Old files count keys from an octave higher.
    keyShift = (int.tryParse(root['version'] ?? '') ?? 0) >= 20 ? 0 : 12;

    final body = root.child('song');
    final container = body?.child('trackcontainer');
    if (body == null || container == null) throw const FormatException('there is no song in it');
    _mixer(body.child('mixer') ?? body.child('fxmixer'));

    final beats = container.all('track').where((t) => t['type'] == '1').toList();
    final grid = beats
        .map((t) => (t.child('bbtrack') ?? t.child('patterntrack'))?.child('trackcontainer'))
        .nonNulls
        .firstOrNull;
    final beatPatterns = [for (final b in beats) DraftPattern(b['name'] ?? '', length: bar * _tick)];
    for (final t in grid?.all('track') ?? const <XmlNode>[]) {
      final channel = _instrument(t);
      if (channel == null) continue;
      for (final clip in _clipsOf(t)) {
        // Each pattern has a bar of its own in here.
        final k = value(clip, 'pos', 0) ~/ bar;
        if (k < beatPatterns.length) _notes(clip, channel, beatPatterns[k]);
      }
    }
    song.patterns.addAll(beatPatterns);

    var beat = 0;
    for (final t in container.all('track')) {
      switch (t['type']) {
        case '0':
          final channel = _instrument(t);
          if (channel == null) continue;
          final track = _track(t, channel.insert);
          for (final clip in _clipsOf(t)) {
            final pattern = DraftPattern(clip['name'] ?? '', shared: true);
            _notes(clip, channel, pattern);
            if (pattern.notes.isEmpty) continue;
            song.patterns.add(pattern);
            _place(clip, track, pattern);
          }
        case '1':
          final track = _track(t, null);
          final pattern = beatPatterns[beat++];
          for (final clip in _clipsOf(t)) {
            _place(clip, track, pattern);
          }
        case '2':
          _samples(t);
      }
    }
    // What only plays steps plays its sounds to the end.
    for (final c in song.channels.where((c) => !held.contains(c) && !c.params.looped)) {
      c.params = c.params.copyWith(oneShot: true);
    }
    for (final t in container.all('track').where((t) => t['type'] == '5' || t['type'] == '6')) {
      _automation(t);
    }
    // Songs whose global values are automated keep these next to the tracks.
    for (final t in body.all('track').where((t) => t['type'] == '6')) {
      _automation(t);
    }
    return song;
  }

  static Iterable<XmlNode> _clipsOf(XmlNode track) => track.children.where(
    (c) => const {
      'pattern',
      'midiclip',
      'bbtco',
      'patternclip',
      'sampletco',
      'sampleclip',
      'automationpattern',
      'automationclip', //
    }.contains(c.name),
  );

  DraftTrack _track(XmlNode t, DraftInsert? insert) {
    final track = DraftTrack(t['name'] ?? '')
      ..mute = t['muted'] == '1'
      ..solo = t['solo'] == '1'
      ..insert = insert;
    song.tracks.add(track);
    return track;
  }

  void _place(XmlNode clip, DraftTrack track, DraftPattern pattern) {
    final length = value(clip, 'len', 0).round() * _tick;
    final content = pattern.length > 0 ? pattern.length : _bars(pattern.lastTick ~/ _tick) * _tick;
    song.clips.add(
      DraftClip.pattern(
        track,
        pattern,
        start: value(clip, 'pos', 0).round() * _tick,
        length: length > 0 ? length : content,
        offset: math.max(0, -value(clip, 'off', 0).round() * _tick),
      )..muted = clip['muted'] == '1',
    );
  }

  int _bars(int ticks) => math.max(1, (ticks / bar).ceil()) * bar;

  void _notes(XmlNode clip, DraftChannel channel, DraftPattern pattern) {
    for (final n in clip.all('note')) {
      final length = value(n, 'len', 0).round();
      final key = value(n, 'key', 57).round() + keyShift;
      if (length > 0) held.add(channel);
      if (key < 0 || key > 127) continue;
      pattern.add(
        channel,
        Note(
          start: math.max(0, value(n, 'pos', 0).round()) * _tick,
          // Steps have no length: the sound plays to its end.
          length: length <= 0 ? stepTicks : length * _tick,
          key: key,
          velocity: (value(n, 'vol', 100) * defaultVelocity / 100).clamp(0.0, 1.0).toDouble(),
          pan: (value(n, 'pan', 0) / 100).clamp(-1.0, 1.0).toDouble(),
        ),
      );
    }
    final own = value(clip, 'len', 0).round();
    final steps = value(clip, 'steps', 16).round() * 12;
    final notes = (pattern.notes[channel] ?? const <Note>[]).fold(0, (m, n) => math.max(m, n.start + 1)) ~/ _tick;
    pattern.length = math.max(pattern.length, _bars(math.max(own, math.max(steps, notes))) * _tick);
  }

  // ---- Instruments --------------------------------------------------------------

  DraftChannel? _instrument(XmlNode t) {
    final it = t.child('instrumenttrack');
    if (it == null) return null;
    final name = t['name'] ?? '';
    final channel = DraftChannel(name);
    final baseKey = (value(it, 'basenote', 57).round() + keyShift).clamp(0, 127);
    channel
      ..gain = value(it, 'vol', 100) / 100
      ..insert = inserts[value(it, 'mixch', value(it, 'fxch', 0)).round()] ?? song.master
      ..params = ChannelParams(
        pan: (value(it, 'pan', 0) / 100).clamp(-1.0, 1.0).toDouble(),
        pitch: (value(it, 'pitch', 0) / 100).clamp(-48.0, 48.0).toDouble(),
        mute: t['muted'] == '1',
        solo: t['solo'] == '1',
        rootKey: baseKey,
      );
    link(it, 'vol', (owner: channel, field: 'vol'), scale: 1 / 100, name: name);
    link(it, 'pan', (owner: channel, field: 'pan'), scale: 1 / 100, name: name);
    link(it, 'pitch', (owner: channel, field: 'pitch'), scale: 1 / 100, name: name);

    final instrument = it.child('instrument');
    final kind = instrument?['name'] ?? '';
    final data = instrument?.child(kind) ?? instrument?.children.where((c) => c.name != 'key').firstOrNull;
    _sound(channel, kind, data, baseKey);
    _envelope(channel, it.child('eldata'));
    if (value(it.child('arpeggiator'), 'arp-enabled', 0) != 0) song.note(RemarkKind.dropped, '$name: Arpeggio');
    if (value(it.child('chordcreator'), 'chord-enabled', 0) != 0) song.note(RemarkKind.dropped, '$name: Chords');
    final effects = _effects(it.child('fxchain'));
    if (effects.isNotEmpty) {
      // Effects belong to the mixer here: the channel gets its own insert.
      final own = DraftInsert(name)
        ..routes = [DraftRoute(channel.insert ?? song.master)]
        ..effects = effects;
      song.inserts.add(own);
      channel.insert = own;
    }
    song.channels.add(channel);
    for (final e in it.descendants) {
      final id = e['id'];
      if (id != null && !targets.containsKey(id)) others[id] = '$name: ${e.name}';
    }
    return channel;
  }

  void _sound(DraftChannel c, String kind, XmlNode? data, int baseKey) {
    switch (kind) {
      case 'audiofileprocessor':
        final src = data?['src'] ?? '';
        if (src.isEmpty) return;
        final (path, isFactory) = _path(src);
        c
          ..sampleId = samples.idOf(path, factory: isFactory)
          ..gain *= value(data, 'amp', 100) / 100
          ..params = c.params.copyWith(
            reverse: value(data, 'reversed', 0) != 0,
            looped: value(data, 'looped', 0) != 0,
            oneShot: false,
          );
      case 'sf2player':
        final (path, _) = _path(data?['src'] ?? '');
        final id = samples.idOf(path);
        c.instrument = Instrument.soundFont(
          id.startsWith('file:') ? id.substring(5) : path,
          bank: value(data, 'bank', 0).round(),
          preset: value(data, 'patch', 0).round(),
        );
      case 'tripleoscillator':
        c.instrument = Instrument.trio({
          for (var o = 0; o < 3; o++) ...{
            'o${o + 1}.wave': const [
              0.0,
              3.0,
              1.0,
              2.0,
              1.0,
              1.0,
              4.0,
              1.0,
            ][value(data, 'wavetype$o', 0).round().clamp(0, 7)],
            'o${o + 1}.level': (value(data, 'vol$o', 33) / 100).clamp(0.0, 1.0).toDouble(),
            'o${o + 1}.oct': (value(data, 'coarse$o', 0) / 12).roundToDouble().clamp(-4.0, 4.0).toDouble(),
            'o${o + 1}.semi': value(data, 'coarse$o', 0) - 12 * (value(data, 'coarse$o', 0) / 12).roundToDouble(),
            'o${o + 1}.fine': value(data, 'finel$o', 0).clamp(-100.0, 100.0).toDouble(),
          },
          'filter': 0,
          'aA': 0.003,
          'aS': 1,
          'aR': 0.05,
        });
      case 'kicker':
        c
          ..sampleId = 'builtin:kick'
          ..params = c.params.copyWith(rootKey: baseKey);
        song.note(RemarkKind.replaced, 'Kicker', 'kick');
      case 'lb302':
        final acid = nearestInstrument('lb302').instrument!;
        c.instrument = acid
            .withValue('cutoff', 60 * math.pow(60, value(data, 'vcf_cut', .75).clamp(0, 1.5) / 1.5).toDouble())
            .withValue('res', (value(data, 'vcf_res', .75) / 1.25).clamp(0.0, 1.0).toDouble())
            .withValue('envAmt', value(data, 'vcf_mod', .1).clamp(0.0, 1.0).toDouble());
        song.note(RemarkKind.replaced, 'LB302', 'Trio');
      case 'vestige':
        c.plugin = _vst(data);
      case '':
        break;
      default:
        song.instrumentLike(c, kind);
    }
  }

  /// The path in a `src`, and whether the sound came with the program.
  (String, bool) _path(String src) {
    for (final (prefix, isFactory) in [
      ('factorysample:', true),
      ('factory:', true),
      ('usersample:', false),
      ('usersoundfont:', false),
      ('local:', false),
    ]) {
      if (src.startsWith(prefix)) return (src.substring(prefix.length), isFactory);
    }
    return (src, !p.isAbsolute(src));
  }

  DraftPlugin _vst(XmlNode? data) {
    final file = data?['plugin'] ?? '';
    final name = p.basenameWithoutExtension(SampleFinder.nameOf(file));
    // The file does not say which number the plugin has.
    return DraftPlugin(format: 'vst2', id: '', name: name.isEmpty ? 'VST' : name, path: file, state: _chunk(data));
  }

  static Uint8List? _chunk(XmlNode? data) {
    final text = data?['chunk'] ?? data?.child('chunk')?.text;
    if (text == null || text.isEmpty) return null;
    try {
      return vst2Bank(0, base64Decode(text.replaceAll(RegExp(r'\s'), '')));
    } on FormatException {
      return null;
    }
  }

  void _envelope(DraftChannel c, XmlNode? e) {
    if (e == null) return;
    var params = c.params;
    final vol = e.child('elvol');
    // Times are knob positions there; a full knob is five seconds.
    double seconds(String key) {
      final v = value(vol, key, 0);
      return (5 * v * v.abs()).clamp(0.0, 10.0).toDouble();
    }

    if (value(vol, 'amt', 0) >= 0.5) {
      final env = (
        a: seconds('att'),
        d: seconds('dec'),
        s: value(vol, 'sustain', .5).clamp(0.0, 1.0).toDouble(),
        r: seconds('rel'),
      );
      if (c.instrument.isSynth) {
        c.instrument = c.instrument
            .withValue('aA', env.a)
            .withValue('aD', env.d)
            .withValue('aS', env.s)
            .withValue('aR', env.r);
      } else {
        params = params.copyWith(attack: env.a, decay: env.d, sustain: env.s, release: env.r, oneShot: false);
      }
    }
    if (value(e, 'fwet', 0) >= 0.5) {
      final type = switch (value(e, 'ftype', 0).round()) {
        1 || 8 || 10 => FilterType.highPass,
        2 || 3 || 7 || 11 => FilterType.bandPass,
        4 => FilterType.notch,
        _ => FilterType.lowPass,
      };
      final cutoff = value(e, 'fcut', 14000).clamp(20.0, 20000.0).toDouble();
      final res = ((value(e, 'fres', .5) - 0.5) / 9.5).clamp(0.0, 1.0).toDouble();
      if (c.instrument.isSynth) {
        c.instrument = c.instrument
            .withValue('filter', switch (type) {
              FilterType.highPass => 3,
              FilterType.bandPass => 4,
              _ => 1,
            })
            .withValue('cutoff', cutoff)
            .withValue('res', res)
            .withValue('envAmt', 0);
      } else {
        params = params.copyWith(filter: type, cutoff: cutoff, resonance: res);
        link(e, 'fcut', (owner: c, field: 'cutoff'), name: c.name);
      }
    }
    c.params = params;
  }

  // ---- Effects and mixer ----------------------------------------------------------

  List<DraftEffect> _effects(XmlNode? chain) {
    if (chain == null || value(chain, 'enabled', 1) == 0) return [];
    return [for (final e in chain.all('effect')) ?_effect(e)];
  }

  DraftEffect? _effect(XmlNode e) {
    var name = e['name'] ?? '';
    final keys = {
      for (final a in e.child('key')?.all('attribute') ?? const <XmlNode>[]) a['name'] ?? '': a['value'] ?? '',
    };
    final DraftEffect fx;
    if (name == 'vsteffect') {
      final controls = e.child('vsteffectcontrols');
      final file = keys['file'] ?? controls?['plugin'] ?? '';
      fx = DraftEffect.plugin(
        DraftPlugin(
          format: 'vst2',
          id: '',
          name: p.basenameWithoutExtension(SampleFinder.nameOf(file)),
          path: file,
          state: _chunk(controls),
        ),
      );
    } else {
      if (name == 'ladspaeffect') name = keys['plugin'] ?? name;
      final shown = name == 'ladspaeffect' ? 'LADSPA' : name;
      final boost = e.child('bassboostercontrols');
      final like = song.effectLike(shown, values: boost == null ? const {} : {'mode': 0, 'drive': 3});
      if (like == null) return null;
      fx = like;
    }
    fx
      ..on = value(e, 'on', 1) != 0
      ..mix = value(e, 'wet', 1).clamp(0.0, 1.0).toDouble();
    link(e, 'wet', (owner: fx, field: 'mix'), name: name);
    return fx;
  }

  void _mixer(XmlNode? mixer) {
    if (mixer == null) return;
    final list = [...mixer.all('mixerchannel'), ...mixer.all('fxchannel')];
    inserts[0] = song.master;
    for (final x in list) {
      final num = value(x, 'num', 0).round();
      final insert = num == 0 ? song.master : DraftInsert(x['name'] ?? '');
      if (num != 0) song.inserts.add(insert);
      inserts[num] = insert;
      insert
        ..gain *= value(x, 'volume', 1)
        ..mute = value(x, 'muted', 0) != 0
        ..solo = value(x, 'soloed', 0) != 0
        ..effects = _effects(x.child('fxchain'));
      link(x, 'volume', (owner: insert, field: 'vol'), name: x['name'] ?? '');
    }
    for (final x in list) {
      final num = value(x, 'num', 0).round();
      if (num == 0) continue;
      inserts[num]!.routes = [
        for (final r in x.all('send'))
          if (inserts[value(r, 'channel', 0).round()] case final to?) DraftRoute(to, level: value(r, 'amount', 1)),
      ];
    }
  }

  // ---- Audio and automation ---------------------------------------------------------

  void _samples(XmlNode t) {
    final st = t.child('sampletrack');
    final out = inserts[value(st, 'mixch', value(st, 'fxch', 0)).round()] ?? song.master;
    final name = t['name'] ?? '';
    final own = DraftInsert(name)
      ..gain = value(st, 'vol', 100) / 100
      ..pan = (value(st, 'pan', 0) / 100).clamp(-1.0, 1.0).toDouble()
      ..routes = [DraftRoute(out)]
      ..effects = _effects(st?.child('fxchain'));
    final plain = own.gain == 1 && own.pan == 0 && own.effects.isEmpty;
    if (!plain) song.inserts.add(own);
    link(st, 'vol', (owner: own, field: 'vol'), scale: 1 / 100, name: name);
    final track = _track(t, plain ? out : own);
    for (final clip in _clipsOf(t)) {
      final src = clip['src'] ?? '';
      if (src.isEmpty) continue;
      final (path, isFactory) = _path(src);
      song.clips.add(
        DraftClip.audio(
            track,
            samples.idOf(path, factory: isFactory),
            start: value(clip, 'pos', 0).round() * _tick,
            length: math.max(1, value(clip, 'len', 192).round()) * _tick,
          )
          ..name = p.basenameWithoutExtension(SampleFinder.nameOf(path))
          ..sourceOffset = math.max(0, -value(clip, 'off', 0)) / 48 * 60 / song.tempo
          ..muted = clip['muted'] == '1',
      );
    }
  }

  void _automation(XmlNode t) {
    DraftTrack? track;
    for (final clip in _clipsOf(t)) {
      final times = clip.all('time').toList()..sort((a, b) => value(a, 'pos', 0).compareTo(value(b, 'pos', 0)));
      if (times.isEmpty) continue;
      final curve = switch (value(clip, 'prog', 0).round()) {
        0 => AutoCurve.step,
        1 => AutoCurve.linear,
        _ => AutoCurve.smooth,
      };
      for (final object in clip.all('object')) {
        final id = object['id'] ?? '';
        final target = targets[id];
        if (target == null) {
          if (others[id] case final name?) song.note(RemarkKind.automation, name);
          continue;
        }
        if (t['mute'] == '1' || t['muted'] == '1') continue;
        track ??= _track(t, null);
        final start = value(clip, 'pos', 0).round() * _tick;
        final last = value(times.last, 'pos', 0).round() * _tick;
        final length = value(clip, 'len', 0).round() * _tick;
        final points = <DraftPoint>[];
        for (final time in times) {
          final tick = value(time, 'pos', 0).round() * _tick;
          final arrives = target.map(value(time, 'value', 0));
          final leaves = target.map(value(time, 'outValue', value(time, 'value', 0)));
          points.add((tick: tick, value: arrives, curve: curve));
          if (leaves != arrives) points.add((tick: tick, value: leaves, curve: curve));
        }
        song.clips.add(
          DraftClip.automation(
            track,
            target.target,
            points,
            start: start,
            length: math.max(stepTicks, length > 0 ? length : last),
          )..name = target.name,
        );
      }
    }
  }
}
