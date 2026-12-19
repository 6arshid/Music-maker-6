import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipDecoder;
import 'package:path/path.dart' as p;

import '../../model/project.dart';
import 'draft.dart';
import 'equivalents.dart';
import 'plugin_state.dart';
import 'samples.dart';
import 'xml.dart';

/// Reads an Ableton Live set (`.als`): compressed XML, with positions in
/// quarter notes.
DraftSong readAbleton(Uint8List bytes, {required String folder, List<String> libraries = const []}) {
  final packed = bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B;
  final root = parseXml(utf8.decode(packed ? const GZipDecoder().decodeBytes(bytes) : bytes, allowMalformed: true));
  final set = root.child('LiveSet');
  if (root.name != 'Ableton' || set == null) throw const FormatException('not a Live set');
  return _Ableton(set, folder, libraries).read();
}

int _ticks(double beats) => (beats * ppq).round();

/// A value that can be automated: in a `Manual` next to the number its
/// automation refers to; until Live 8 the automation itself was in here.
String? _setting(XmlNode? x) {
  if (x == null) return null;
  return x.child('Manual')?['Value'] ?? x.at('ArrangerAutomation/Events')?.children.firstOrNull?['Value'] ?? x['Value'];
}

double _number(XmlNode? x, String path, [double def = 0]) {
  final v = double.tryParse(_setting(x?.at(path)) ?? '');
  return v == null || !v.isFinite ? def : v;
}

bool _flag(XmlNode? x, String path, [bool def = false]) => switch (_setting(x?.at(path))) {
  'true' => true,
  'false' => false,
  _ => def,
};

String _nameOf(XmlNode x) {
  final name = x.child('Name');
  for (final s in [name?.child('EffectiveName')?['Value'], name?.child('UserName')?['Value'], name?['Value']]) {
    if (s != null && s.isNotEmpty) return s;
  }
  return '';
}

String _join(String a, String b) => a.isEmpty || b.isEmpty ? '$a$b' : '$a: $b';

/// Something that sounds when a key between [low] and [high] is played.
class _Voice {
  _Voice(DraftChannel this.channel, {this.fixed})
    : slices = const [],
      first = 0,
      sample = '',
      gain = 1,
      whole = false,
      insert = null;

  /// Parts of a sound, the first on the key [first]. With [tuned] there is
  /// one part that all keys play, at the pitch of the key.
  _Voice.slices(
    this.sample,
    this.slices, {
    required this.first,
    required this.gain,
    required this.whole,
    required this.insert,
    this.tuned = false,
  }) : channel = null,
       fixed = null;

  int low = 0;
  int high = 127;
  int shift = 0;

  final DraftChannel? channel;

  /// The key it plays, whatever was pressed.
  final int? fixed;

  final String sample;
  final List<(double, double)> slices;
  final int first;
  double gain;

  /// Plays to its end even when the key is let go.
  final bool whole;
  final DraftInsert? insert;
  bool tuned = false;

  int? key(int pressed) {
    final k = pressed + shift;
    return k < low || k > high || k < 0 || k > 127 ? null : fixed ?? k;
  }
}

class _Track {
  _Track(this.node, this.name, this.insert);

  final XmlNode node;
  final String name;
  final DraftInsert insert;
  List<_Voice> voices = [];
  DraftTrack? row;
  final Map<DraftInsert, DraftTrack> sliceRows = {};

  bool get isMidi => node.name == 'MidiTrack';
  String get id => node['Id'] ?? '';
}

class _Ableton {
  _Ableton(this.set, String folder, List<String> libraries) {
    samples = SampleFinder(song, folder, libraries: libraries);
  }

  final XmlNode set;
  final song = DraftSong('Ableton Live');
  late final SampleFinder samples;
  final tracks = <_Track>[];

  /// What the number of an automatable value is in our song.
  final targets = <String, ({DraftTarget target, double Function(double) map, String name})>{};

  /// Automation that was found next to its value (Live 8).
  final inline = <(XmlNode, ({DraftTarget target, double Function(double) map, String name}))>[];
  final keyed = <(String, DraftInsert)>[];

  DraftSong read() {
    final master = set.child('MasterTrack') ?? set.child('MainTrack');
    final masterMixer = master?.at('DeviceChain/Mixer');
    song.tempo = _number(masterMixer, 'Tempo', 120);
    if (masterMixer?.child('TimeSignature') case final x?) {
      final (beats, unit) = _signature(_number(x, 'Manual', double.tryParse(_setting(x) ?? '') ?? 201).round());
      song
        ..beatsPerBar = beats
        ..beatUnit = unit;
    }
    _link(masterMixer?.child('Tempo'), (owner: song, field: ''), name: 'Tempo');
    if (master != null) _strip(master, song.master, '');

    final nodes = set.child('Tracks')?.children ?? const <XmlNode>[];
    for (final t in nodes) {
      if (!const {'MidiTrack', 'AudioTrack', 'GroupTrack', 'ReturnTrack'}.contains(t.name)) continue;
      final insert = DraftInsert(_nameOf(t));
      song.inserts.add(insert);
      tracks.add(_Track(t, insert.name, insert));
    }
    final byId = {for (final t in tracks) t.id: t};
    final returns = tracks.where((t) => t.node.name == 'ReturnTrack').toList();
    for (final t in tracks) {
      _strip(t.node, t.insert, t.name);
      final chain = t.node.child('DeviceChain');
      final to = _out(chain?.at('AudioOutputRouting/Target')?['Value'] ?? '', t, byId);
      if (to != null) t.insert.routes.add(DraftRoute(to));
      for (final (i, s) in (chain?.at('Mixer/Sends')?.children ?? const <XmlNode>[]).indexed) {
        final level = _number(s, 'Send');
        // The knob never reaches nothing: this is what it calls off.
        if (i < returns.length && level > 0.00032 && returns[i] != t) {
          t.insert.routes.add(DraftRoute(returns[i].insert, level: level));
        }
      }
      t.voices = _devices(
        chain?.at('DeviceChain/Devices'),
        t.insert,
        t.name,
        midi: t.isMidi,
        send: t.node.name == 'ReturnTrack',
      );
    }
    for (final (from, insert) in keyed) {
      byId[from]?.insert.routes.add(DraftRoute(insert, sidechain: true));
    }

    final arranged = [
      for (final t in tracks)
        for (final c in _clipsOf(t))
          if (!c.session) (t, c.node),
    ];
    if (arranged.isEmpty) {
      _scenes(byId);
    } else {
      for (final (t, c) in arranged) {
        final start = _number(c, 'CurrentStart', double.tryParse(c['Time'] ?? '') ?? 0);
        _clip(t, c, start, _number(c, 'CurrentEnd') - start, byId);
      }
      final left = tracks.fold(0, (n, t) => n + _clipsOf(t).where((c) => c.session).length);
      if (left > 0) song.note(RemarkKind.sessionLeft, '$left');
    }
    for (final m in (set.at('Locators/Locators')?.children ?? const <XmlNode>[])) {
      song.markers.add((tick: _ticks(_number(m, 'Time')), name: m.child('Name')?['Value'] ?? ''));
    }
    for (final t in [?master, ...tracks.map((t) => t.node)]) {
      _envelopes(t);
    }
    for (final (events, target) in inline) {
      _automation(events, target);
    }
    return song;
  }

  static (int, int) _signature(int code) => ((code % 99 + 1).clamp(1, 32), 1 << (code ~/ 99).clamp(0, 4));

  static final _trackId = RegExp(r'Track\.(\d+)');

  DraftInsert? _out(String target, _Track t, Map<String, _Track> byId) {
    if (target.startsWith('AudioOut/None')) return null;
    if (target.startsWith('AudioOut/GroupTrack')) {
      final group = t.node.child('TrackGroupId')?['Value'];
      return byId[group]?.insert ?? song.master;
    }
    final other = byId[_trackId.firstMatch(target)?[1]];
    return other != null && other != t ? other.insert : song.master;
  }

  /// Level, pan and mute of a track.
  void _strip(XmlNode track, DraftInsert insert, String name) {
    final mixer = track.at('DeviceChain/Mixer');
    insert
      ..gain = _number(mixer, 'Volume', 1)
      ..pan = _number(mixer, 'Pan')
      ..mute = !_flag(mixer, 'Speaker', true);
    _link(mixer?.child('Volume'), (owner: insert, field: 'vol'), name: name);
    _link(mixer?.child('Pan'), (owner: insert, field: 'pan'), name: name);
    if (insert == song.master) _devices(track.at('DeviceChain/DeviceChain/Devices'), insert, name, midi: false);
  }

  static double _same(double v) => v;

  void _link(XmlNode? x, DraftTarget target, {double Function(double) map = _same, String name = ''}) {
    final id = x?.child('AutomationTarget')?['Id'];
    final what = (target: target, map: map, name: name);
    if (id != null) targets[id] = what;
    final events = x?.at('ArrangerAutomation/Events');
    if (events != null && events.children.length > 1) inline.add((events, what));
  }

  // ---- Devices ----------------------------------------------------------------------

  /// Puts the effects of a chain on [insert]; what plays the notes is
  /// returned, when [midi] notes come in.
  List<_Voice> _devices(XmlNode? devices, DraftInsert insert, String name, {required bool midi, bool send = false}) {
    final voices = <_Voice>[];
    var shift = 0;
    for (final d in devices?.children ?? const <XmlNode>[]) {
      final on = _flag(d, 'On', true);
      final waiting = midi && voices.isEmpty;
      if (d.name.startsWith('Midi') || d.name == 'MxDeviceMidiEffect') {
        if (!on) continue;
        if (d.name == 'MidiPitcher') {
          shift += _number(d, 'Pitch').round();
        } else {
          song.note(RemarkKind.dropped, _join(name, _shown(d)));
        }
        continue;
      }
      switch (d.name) {
        case 'AudioEffectGroupDevice':
          final branches = d.child('Branches')?.children ?? const <XmlNode>[];
          for (final (i, b) in branches.indexed) {
            final inner = b.at('DeviceChain/AudioToAudioDeviceChain/Devices');
            if (i == 0) {
              final from = insert.effects.length;
              _devices(inner, insert, name, midi: false, send: send);
              for (final fx in insert.effects.skip(from)) {
                fx.on = fx.on && on;
              }
            } else if (inner?.children.isNotEmpty ?? false) {
              // Chains next to each other would need a mixer of their own.
              song.note(RemarkKind.dropped, _join(name, _nameOf(b)));
            }
          }
        case 'InstrumentGroupDevice' when waiting:
          voices.addAll(_rack(d, insert, name));
        case 'DrumGroupDevice' when waiting:
          voices.addAll(_drums(d, insert, name));
        case 'OriginalSimpler' || 'MultiSampler' when waiting:
          voices.add(_sampler(d, insert, name));
        case _ when waiting && _plays(d):
          final channel = _channel(name, insert);
          if (_isPlugin(d)) {
            final plugin = channel.plugin = _plugin(d);
            _parameters(d, channel, plugin);
          } else {
            song.instrumentLike(channel, _shown(d));
          }
          voices.add(_Voice(channel));
        case _:
          final fx = _effect(d, insert, name, send: send);
          if (fx == null) continue;
          fx.on = on;
          insert.effects.add(fx);
      }
      if (waiting && !on) {
        for (final v in voices) {
          if (v.channel case final c?) c.params = c.params.copyWith(mute: true);
        }
      }
    }
    for (final v in voices) {
      v.shift += shift;
    }
    return voices;
  }

  DraftChannel _channel(String name, DraftInsert insert) {
    final channel = DraftChannel(name)..insert = insert;
    song.channels.add(channel);
    return channel;
  }

  static const _instruments = {
    'UltraAnalog': 'Analog',
    'Operator': 'Operator',
    'StringStudio': 'Tension',
    'LoungeLizard': 'Electric',
    'Collision': 'Collision',
    'InstrumentVector': 'Wavetable',
    'InstrumentMeld': 'Meld',
    'Drift': 'Drift',
    'InstrumentImpulse': 'Impulse',
    'ProxyInstrumentDevice': 'External Instrument',
    'MxDeviceInstrument': 'Max Instrument',
  };

  static const _effects = {
    'Eq8': 'EQ Eight',
    'FilterEQ3': 'EQ Three',
    'ChannelEq': 'Channel EQ',
    'Compressor2': 'Compressor',
    'GlueCompressor': 'Glue Compressor',
    'MultibandDynamics': 'Multiband Dynamics',
    'StereoGain': 'Utility',
    'Hybrid': 'Hybrid Reverb',
    'Tube': 'Dynamic Tube',
    'DrumBuss': 'Drum Buss',
    'CrossDelay': 'Simple Delay',
    'MxDeviceAudioEffect': 'Max Audio Effect',
    'ProxyAudioEffectDevice': 'External Audio Effect',
    'PhaserNew': 'Phaser-Flanger',
    'Transmute': 'Spectral Resonator',
    'Spectral': 'Spectral Time',
  };

  static bool _isPlugin(XmlNode d) => d.name == 'PluginDevice' || d.name == 'AuPluginDevice';

  static bool _plays(XmlNode d) {
    if (!_isPlugin(d)) return _instruments.containsKey(d.name);
    final info = d.child('PluginDesc')?.children.firstOrNull;
    final kind = info?.child('DeviceType')?['Value'] ?? info?.child('Category')?['Value'];
    // An effect says so; what says nothing stands first on a MIDI track
    // because it plays.
    return info?.name == 'VstPluginInfo' ? kind != '1' : kind != '2';
  }

  static String _shown(XmlNode d) {
    final own = d.child('UserName')?['Value'] ?? '';
    final name =
        _instruments[d.name] ??
        _effects[d.name] ??
        d.name.replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceFirst(RegExp(r'\d+$'), '');
    return d.name.startsWith('Mx') && own.isNotEmpty ? own : name;
  }

  // ---- Instruments ------------------------------------------------------------------

  /// Instruments next to each other play together.
  List<_Voice> _rack(XmlNode d, DraftInsert insert, String name) {
    final out = <_Voice>[];
    final branches = d.child('Branches')?.children ?? const <XmlNode>[];
    for (final b in branches) {
      final devices = b.at('DeviceChain/MidiToAudioDeviceChain/Devices');
      if (devices == null || devices.children.isEmpty) continue;
      final to = branches.length == 1 ? insert : _own(b, devices, insert, _join(name, _nameOf(b)), instruments: 1);
      final voices = _devices(devices, to, branches.length == 1 ? name : _join(name, _nameOf(b)), midi: true);
      _mix(b, voices, strip: to == insert);
      final zone = b.at('ZoneSettings/KeyRange');
      for (final v in voices) {
        v
          ..low = math.max(v.low, _number(zone, 'Min').round())
          ..high = math.min(v.high, _number(zone, 'Max', 127).round());
      }
      out.addAll(voices);
    }
    return out;
  }

  /// An insert for a chain of a rack that has effects of its own, else the
  /// one of the track.
  DraftInsert _own(XmlNode branch, XmlNode devices, DraftInsert insert, String name, {required int instruments}) {
    final effects = devices.children.where((d) => !d.name.startsWith('Midi') && !isSilentEffect(_shown(d)));
    if (effects.length <= instruments) return insert;
    final mixer = branch.child('MixerDevice');
    final own = DraftInsert(name)
      ..gain = _number(mixer, 'Volume', 1)
      ..pan = _number(mixer, 'Panorama')
      ..mute = !_flag(mixer, 'Speaker', true)
      ..routes = [DraftRoute(insert)];
    song.inserts.add(own);
    _link(mixer?.child('Volume'), (owner: own, field: 'vol'), name: name);
    return own;
  }

  /// Level and pan of a chain without an insert of its own.
  void _mix(XmlNode branch, List<_Voice> voices, {required bool strip}) {
    if (!strip) return;
    final mixer = branch.child('MixerDevice');
    final on = _flag(mixer, 'Speaker', true);
    for (final v in voices) {
      final gain = _number(mixer, 'Volume', 1);
      v.gain = on ? v.gain * gain : 0;
      if (v.channel case final c?) {
        c
          ..gain *= gain
          ..params = c.params.copyWith(
            pan: (c.params.pan + _number(mixer, 'Panorama')).clamp(-1.0, 1.0).toDouble(),
            mute: c.params.mute || !on,
          );
      }
    }
  }

  /// Pads with nothing but a sound go into one drum machine; the others
  /// become channels.
  List<_Voice> _drums(XmlNode d, DraftInsert insert, String name) {
    final out = <_Voice>[];
    final pads = List<KitPad?>.filled(kitPadCount, null);
    final plain = <(int, KitPad)>[];
    DraftChannel? kit;
    for (final b in d.child('Branches')?.children ?? const <XmlNode>[]) {
      final key = 128 - _number(b, 'BranchInfo/ReceivingNote', 92).round();
      final devices = b.at('DeviceChain/MidiToAudioDeviceChain/Devices');
      if (key < 0 || key > 127 || devices == null || devices.children.isEmpty) continue;
      final sending = _number(b, 'BranchInfo/SendingNote', 60).round();
      final first = devices.children.first;
      final rest = devices.children.skip(1).where((x) => !isSilentEffect(_shown(x)));
      final simple = first.name == 'OriginalSimpler' || first.name == 'MultiSampler';
      final pad = simple && rest.isEmpty ? _pad(first, b, sending) : null;
      if (pad != null) {
        plain.add((key, pad));
        continue;
      }
      final shown = _join(name, _nameOf(b));
      final to = _own(b, devices, insert, shown, instruments: 1);
      final voices = _devices(devices, to, shown, midi: true);
      _mix(b, voices, strip: to == insert);
      for (final v in voices) {
        v
          ..shift += sending - key
          ..low = math.max(v.low, sending)
          ..high = math.min(v.high, sending);
      }
      out.addAll(voices);
    }
    // Each on its own key where the drum machine has it.
    plain.sort((a, b) => a.$1.compareTo(b.$1));
    final later = <(int, KitPad)>[];
    void put(int slot, int key, KitPad pad) {
      pads[slot] = pad;
      final channel = kit ??= _channel(name, insert);
      out.add(
        _Voice(channel, fixed: kitBaseKey + slot)
          ..low = key
          ..high = key,
      );
    }

    for (final (key, pad) in plain) {
      final slot = key - kitBaseKey;
      if (slot >= 0 && slot < kitPadCount && pads[slot] == null) {
        put(slot, key, pad);
      } else {
        later.add((key, pad));
      }
    }
    for (final (key, pad) in later) {
      final slot = pads.indexOf(null);
      if (slot >= 0) {
        put(slot, key, pad);
        continue;
      }
      final channel = _channel(SampleFinder.nameOf(pad.sampleId ?? name), insert)
        ..sampleId = pad.sampleId
        ..gain = math.pow(pad.level / unityVolume, 2).toDouble();
      channel.params = channel.params.copyWith(pan: pad.pan, pitch: pad.tune);
      out.add(
        _Voice(channel, fixed: 60)
          ..low = key
          ..high = key,
      );
    }
    kit?.instrument = Instrument.kit([for (final p in pads) p ?? const KitPad()]);
    return out;
  }

  static XmlNode? _part(XmlNode d) {
    final parts = d.at('Player/MultiSampleMap/SampleParts')?.children ?? const <XmlNode>[];
    if (parts.isEmpty) return null;
    // Of many, the one that plays the middle of the keyboard.
    double off(XmlNode x) => (_number(x, 'RootKey', 60) - 60).abs();
    return parts.reduce((a, b) => off(b) < off(a) ? b : a);
  }

  /// Where the part of the file that plays starts and ends, in seconds;
  /// null when it is (nearly) all of it.
  static (double, double)? _cut(XmlNode part) {
    final rate = _number(part, 'SampleRef/DefaultSampleRate', 44100);
    if (rate <= 0) return null;
    final start = _number(part, 'SampleStart') / rate, end = _number(part, 'SampleEnd') / rate;
    return start < 0.005 || end <= start ? null : (start, end);
  }

  static bool _sliced(XmlNode d) => d.child('Globals')?.child('PlaybackMode')?['Value'] == '2';

  static double _tune(XmlNode d, XmlNode part) =>
      _number(d, 'Pitch/TransposeKey') + (_number(d, 'Pitch/TransposeFine') + _number(part, 'Detune')) / 100;

  static double _level(XmlNode d, XmlNode part) =>
      gainOfDb(_number(d, 'VolumeAndPan/Volume')) * _number(part, 'Volume', 1);

  KitPad? _pad(XmlNode d, XmlNode branch, int sending) {
    final part = _part(d);
    if (part == null || _cut(part) != null || _sliced(d) || !_flag(d, 'On', true)) return null;
    final id = _sample(part.child('SampleRef'));
    if (id == null) return null;
    final mixer = branch.child('MixerDevice');
    final tune = sending - _number(part, 'RootKey', 60) + _tune(d, part);
    if (tune.abs() > 24) return null;
    return KitPad(
      sampleId: id,
      tune: tune,
      level: _flag(mixer, 'Speaker', true) ? knobOfGain(_level(d, part) * _number(mixer, 'Volume', 1)) : 0,
      pan: (_number(d, 'VolumeAndPan/Panorama') + _number(mixer, 'Panorama')).clamp(-1.0, 1.0).toDouble(),
      choke: _number(branch, 'BranchInfo/ChokeGroup').round().clamp(0, 8),
    );
  }

  _Voice _sampler(XmlNode d, DraftInsert insert, String name) {
    final part = _part(d);
    final id = part == null ? null : _sample(part.child('SampleRef'));
    if (part == null || id == null) {
      final channel = _channel(name, insert);
      song.instrumentLike(channel, name);
      return _Voice(channel);
    }
    final whole = d.child('Globals')?.child('PlaybackMode')?['Value'] == '1';
    final root = _number(part, 'RootKey', 60).round();
    final tune = _tune(d, part);
    if (_sliced(d)) {
      final slices = _slices(part);
      if (slices.isNotEmpty) {
        return _Voice.slices(id, slices, first: 36, gain: _level(d, part), whole: true, insert: insert);
      }
    }
    if (_cut(part) case final cut?) {
      return _Voice.slices(
        id,
        [cut],
        first: root - tune.round(),
        gain: _level(d, part),
        whole: whole,
        insert: insert,
        tuned: true,
      );
    }
    final channel = _channel(name, insert)
      ..sampleId = id
      ..gain = _level(d, part);
    final env = d.at('VolumeAndPan/Envelope');
    final hold = d.child('Globals')?.child('IsSimpler')?['Value'] == 'true'
        ? _flag(d, 'Player/LoopModulators/LoopOn')
        : _number(part, 'SustainLoop/Mode') > 0;
    final filter = d.at('Filter/Slot/Value')?.children.firstOrNull;
    final cutoff = _number(filter, 'Freq', 20000);
    final filtered = _flag(d, 'Filter/IsOn') && filter != null && (cutoff < 19000 || _number(filter, 'Type') > 0);
    double seconds(String key, double def) {
      final s = _number(env, key, def) / 1000;
      return s < 0.001 ? 0 : s.clamp(0.0, 10.0).toDouble();
    }

    channel.params = channel.params.copyWith(
      rootKey: root.clamp(0, 127),
      pitch: tune.clamp(-48.0, 48.0).toDouble(),
      pan: _number(d, 'VolumeAndPan/Panorama').clamp(-1.0, 1.0).toDouble(),
      oneShot: whole,
      looped: !whole && hold,
      reverse: _flag(d, 'Player/Reverse'),
      attack: seconds('AttackTime', 0),
      decay: seconds('DecayTime', 600),
      sustain: _number(env, 'SustainLevel', 1).clamp(0.0, 1.0).toDouble(),
      release: math.max(0.01, seconds('ReleaseTime', 50)),
      filter: !filtered
          ? FilterType.off
          : switch (_number(filter, 'Type').round()) {
              1 => FilterType.highPass,
              2 => FilterType.bandPass,
              3 => FilterType.notch,
              _ => FilterType.lowPass,
            },
      cutoff: cutoff.clamp(20.0, 20000.0).toDouble(),
      resonance: (_number(filter, 'Res') / 1.25).clamp(0.0, 1.0).toDouble(),
    );
    if (filtered) _link(filter.child('Freq'), (owner: channel, field: 'cutoff'), name: name);
    return _Voice(channel);
  }

  static List<(double, double)> _slices(XmlNode part) {
    final from = switch (_number(part, 'SlicingStyle').round()) {
      1 => 'BeatSlicePoints',
      2 => 'RegionSlicePoints',
      3 => 'ManualSlicePoints',
      _ => 'SlicePoints',
    };
    final points = [
      for (final x in part.child(from)?.children ?? const <XmlNode>[]) double.tryParse(x['TimeInSeconds'] ?? '') ?? 0,
    ]..sort();
    final rate = math.max(1, _number(part, 'SampleRef/DefaultSampleRate', 44100));
    final end = _number(part, 'SampleEnd') / rate;
    return [
      for (final (i, at) in points.indexed)
        if ((i + 1 < points.length ? points[i + 1] : end) - at > 0.001)
          (at, i + 1 < points.length ? points[i + 1] : end),
    ];
  }

  /// The sound a `SampleRef` names. Files say where it was, and how to get
  /// there from the set.
  String? _sample(XmlNode? ref) {
    final file = ref?.child('FileRef');
    if (file == null) return null;
    final name = file.child('Name')?['Value'] ?? '';
    String joined(Iterable<XmlNode> dirs) => [
      for (final d in dirs)
        if (d.name == 'RelativePathElement') (d['Dir'] ?? '').isEmpty ? '..' : d['Dir']!,
      name,
    ].join('/');

    final relative = file.child('RelativePath');
    final hint = file.at('SearchHint/PathHint');
    final paths = [
      file.child('Path')?['Value'] ?? '',
      _stored(file.child('Data')?.text ?? '') ?? '',
      if (hint != null && name.isNotEmpty) _absolute(joined(hint.children)),
      relative?['Value'] ?? (relative != null && name.isNotEmpty ? joined(relative.children) : ''),
    ].where((x) => x.isNotEmpty).toList();
    if (paths.isEmpty) return null;
    final pack = file.child('LivePackName')?['Value'] ?? '';
    return samples.idOf(paths.first, also: paths.skip(1).toList(), factory: pack.isNotEmpty);
  }

  static String _absolute(String path) => RegExp('^[A-Za-z]:').hasMatch(path) ? path : '/$path';

  /// On Windows older sets keep the path as UTF-16 text.
  static String? _stored(String text) {
    final bytes = unhex(text);
    if (bytes == null || bytes.length < 8) return null;
    final units = [for (var i = 0; i + 1 < bytes.length; i += 2) bytes[i] | bytes[i + 1] << 8];
    final end = units.indexOf(0);
    final path = String.fromCharCodes(end < 0 ? units : units.take(end));
    return RegExp(r'^([A-Za-z]:|\\\\)').hasMatch(path) ? path : null;
  }

  // ---- Plugins ----------------------------------------------------------------------

  DraftPlugin _plugin(XmlNode d) {
    final info = d.child('PluginDesc')?.children.firstOrNull;
    final name = info?.child('Name')?['Value'] ?? '';
    switch (info?.name) {
      case 'Vst3PluginInfo':
        final preset = info!.at('Preset/Vst3Preset');
        final uid = info.child('Uid') ?? preset?.child('Uid');
        final id = [
          for (var i = 0; i < 4; i++)
            (int.tryParse(uid?.child('Fields.$i')?['Value'] ?? '') ?? 0)
                .toUnsigned(32)
                .toRadixString(16)
                .padLeft(8, '0'),
        ].join().toUpperCase();
        final component = unhex(preset?.child('ProcessorState')?.text ?? '');
        final controller = unhex(preset?.child('ControllerState')?.text ?? '');
        return DraftPlugin(
          format: 'vst3',
          id: uid == null ? '' : id,
          name: name,
          state: component == null || component.isEmpty ? null : vst3Preset(id, component, controller ?? const []),
        );
      case 'VstPluginInfo':
        final id = int.tryParse(info!.child('UniqueId')?['Value'] ?? '') ?? 0;
        final preset = info.at('Preset/VstPreset');
        final chunk = unhex(preset?.child('Buffer')?.text ?? '');
        final path = info.child('Path')?['Value'] ?? '';
        return DraftPlugin(
          format: 'vst2',
          id: id == 0 ? '' : vst2Id(id),
          name: info.child('PlugName')?['Value'] ?? p.basenameWithoutExtension(SampleFinder.nameOf(path)),
          path: path,
          // Told apart by a flag: all of its programs, or only this one.
          state: chunk == null || chunk.isEmpty
              ? null
              : vst2Bank(id, chunk, program: preset?.child('Type')?['Value'] == '1'),
        );
      default:
        // One for the Mac: the same maker may have it here in another form.
        return DraftPlugin(format: '', id: '', name: name, vendor: info?.child('Manufacturer')?['Value'] ?? '');
    }
  }

  void _parameters(XmlNode d, Object owner, DraftPlugin plugin) {
    if (plugin.format.isEmpty) return;
    for (final x in d.child('ParameterList')?.children ?? const <XmlNode>[]) {
      final value = x.child('ParameterValue');
      final target = value?.child('AutomationTarget')?['Id'];
      final id = int.tryParse(x.child('ParameterId')?['Value'] ?? '') ?? -1;
      if (target == null || id < 0) continue;
      final name = x.child('ParameterName')?['Value'] ?? '$id';
      final low = _number(value, 'MidiControllerRange/Min'), high = _number(value, 'MidiControllerRange/Max', 1);
      final span = high - low;
      targets[target] = (
        target: (owner: owner, field: '$id'),
        map: (v) => span <= 0 ? v : ((v - low) / span).clamp(0.0, 1.0).toDouble(),
        name: '${plugin.name}: $name',
      );
    }
  }

  // ---- Effects ----------------------------------------------------------------------

  static const _sixteenths = [2.0, 5.0, 6.0, 8.0, 8.0, 9.0, 11.0, 13.0];

  DraftEffect? _effect(XmlNode d, DraftInsert insert, String name, {required bool send}) {
    if (_isPlugin(d)) {
      final plugin = _plugin(d);
      final fx = DraftEffect.plugin(plugin);
      _parameters(d, fx, plugin);
      return fx;
    }
    final shown = _shown(d);
    double n(String key, [double def = 0]) => _number(d, key, def);
    // A threshold is written as a gain, or in dB.
    double db(String key, double def) {
      final v = n(key, double.nan);
      return v.isNaN ? def : (v > 0 ? dbOfGain(v) : v);
    }

    final wet = d.child('DryWet') ?? d.child('MixDirect');
    final links = <(String, String, double Function(double))>[];
    final (String? kind, Map<String, double> values) = switch (d.name) {
      'Eq8' => ('Contour', _eq8(d, links)),
      'FilterEQ3' => (
        'Contour',
        {
          'b1On': 1.0, 'b1Type': 1.0, 'b1Freq': n('FreqLo', 250), 'b1Gain': dbOfGain(n('GainLo', 1)), //
          'b2On': 1.0, 'b2Type': 0.0, 'b2Freq': math.sqrt(n('FreqLo', 250) * n('FreqHi', 2500)), 'b2Q': 0.5, //
          'b2Gain': dbOfGain(n('GainMid', 1)),
          'b3On': 1.0, 'b3Type': 2.0, 'b3Freq': n('FreqHi', 2500), 'b3Gain': dbOfGain(n('GainHi', 1)), //
        },
      ),
      'ChannelEq' => (
        'Contour',
        {
          'b1On': _flag(d, 'HighpassOn') ? 1.0 : 0.0, 'b1Type': 3.0, 'b1Freq': 80.0, //
          'b2On': 1.0, 'b2Type': 1.0, 'b2Freq': 100.0, 'b2Gain': dbOfGain(n('LowShelfGain', 1)), //
          'b3On': 1.0, 'b3Type': 0.0, 'b3Freq': n('MidFrequency', 1500), 'b3Gain': dbOfGain(n('MidGain', 1)), //
          'b4On': 1.0, 'b4Type': 2.0, 'b4Freq': 8000.0, 'b4Gain': dbOfGain(n('HighShelfGain', 1)), //
          'output': dbOfGain(n('Gain', 1)),
        },
      ),
      'AutoFilter' => ('Sweep', _autoFilter(d, links)),
      'Compressor2' => (
        'Press',
        {
          'threshold': db('Threshold', -12),
          'ratio': n('Ratio', 4),
          'attack': n('Attack', 10),
          'release': n('Release', 100),
          'knee': n('Knee', 6),
          // With compensation on, it makes up for about half of what it takes.
          'makeup':
              n('Gain') +
              (_flag(d, 'GainCompensation') ? -db('Threshold', -12) * (1 - 1 / math.max(1, n('Ratio', 4))) / 2 : 0),
          'detect': n('Model', 1).round() == 0 ? 0 : 1,
          'mix': 1,
          'key': _key(d, insert),
        },
      ),
      'GlueCompressor' => (
        'Press',
        {
          'threshold': n('Threshold', -10),
          'ratio': const [2.0, 4.0, 10.0][n('Ratio', 1).round().clamp(0, 2)],
          'attack': const [0.01, 0.1, 0.3, 1.0, 3.0, 10.0, 30.0][n('Attack', 4).round().clamp(0, 6)],
          'release': const [100.0, 200.0, 400.0, 600.0, 800.0, 1200.0, 300.0][n('Release', 2).round().clamp(0, 6)],
          'makeup': n('Makeup'),
          'mix': 1,
          'key': _key(d, insert),
        },
      ),
      'Gate' => (
        'Sluice',
        {
          'threshold': db('Threshold', -40),
          'attack': n('Attack', 1.5),
          'hold': n('Hold', 10),
          'release': n('Release', 30),
          'key': _key(d, insert),
        },
      ),
      'Limiter' => ('Ceiling', {'gain': n('Gain'), 'ceiling': n('Ceiling', -0.3), 'release': n('Release', 300)}),
      'Reverb' => (
        'Nave',
        {
          'predelay': n('PreDelay', 2.5),
          'decay': n('DecayTime', 1200) / 1000,
          'size': (n('RoomSize', 100) / 200).clamp(0.2, 1.0).toDouble(),
          'damping': _flag(d, 'ShelfHighOn') ? n('ShelfHiFreq', 4500) : 12000,
          'width': n('StereoSeparation', 100) / 120,
          'early': (n('MixReflect', 1) * 0.4).clamp(0.0, 1.0).toDouble(),
        },
      ),
      'Delay' => (
        'Relay',
        {
          'sync': _flag(d, 'DelayLine_SyncL', true) ? 1 : 0,
          'divL': _division('DelayLine_SyncedSixteenthL', d),
          'divR': _division(
            _flag(d, 'DelayLine_Link') ? 'DelayLine_SyncedSixteenthL' : 'DelayLine_SyncedSixteenthR',
            d,
          ),
          'timeL': n('DelayLine_TimeL', 0.375) * 1000,
          'timeR': n(_flag(d, 'DelayLine_Link') ? 'DelayLine_TimeL' : 'DelayLine_TimeR', 0.375) * 1000,
          'mode': _flag(d, 'DelayLine_PingPong') ? 1 : 0,
          'feedback': n('Feedback', 0.5),
          ..._band(_flag(d, 'Filter_On', true), n('Filter_Frequency', 1000), n('Filter_Bandwidth', 8)),
        },
      ),
      'CrossDelay' => (
        'Relay',
        {
          'sync': _flag(d, 'SyncModeLeft', true) ? 1 : 0,
          'divL': _division('BeatDelayEnumL', d),
          'divR': _division('BeatDelayEnumR', d),
          'timeL': n('MsDelayLeft', 100),
          'timeR': n('MsDelayRight', 100),
          'mode': 0,
          'feedback': n('Feedback'),
          ..._band(false, 0, 0),
        },
      ),
      'PingPongDelay' => (
        'Relay',
        {
          'sync': _flag(d, 'DelayModeSwitch', true) ? 1 : 0,
          'divL': _division('BeatDelayTime', d),
          'divR': _division('BeatDelayTime', d),
          'timeL': n('MsDelayTime', 100),
          'timeR': n('MsDelayTime', 100),
          'mode': 1,
          'feedback': n('Feedback', 0.5),
          ..._band(true, n('MidFreq', 1000), n('BandWidth', 8)),
        },
      ),
      'Saturator' => (
        'Ember',
        {
          'mode': n('Type').round() == 5 ? 2 : (n('Type').round() == 4 ? 3 : 0),
          'drive': n('PreDrive').clamp(0.0, 36.0).toDouble(),
          'output': n('PostDrive') + math.min(0, n('PreDrive')),
        },
      ),
      'Overdrive' => ('Ember', {'mode': 1, 'drive': n('Drive', 50) * 0.3, 'tone': (n('Tone', 50) - 50) / 50}),
      'StereoGain' => (
        'Span',
        {
          'width': _flag(d, 'Mono') ? 0 : n('StereoWidth', 1),
          'monoBass': _flag(d, 'BassMono') ? n('BassMonoFrequency', 120) : 0,
          // Until Live 9 the level was in dB.
          'output': d.child('LegacyGain') == null ? n('Gain') : dbOfGain(n('Gain', 1)),
        },
      ),
      _ => (null, const {}),
    };
    final DraftEffect fx;
    if (kind == null) {
      final like = song.effectLike(shown, send: true);
      if (like == null) return null;
      fx = like;
    } else {
      song.note(RemarkKind.replaced, shown, kind);
      fx = song.effect(kind, values: values, send: true);
    }
    // The mix is that of the slot, which every effect has.
    if (wet != null) {
      fx.mix = (double.tryParse(_setting(wet) ?? '') ?? 1).clamp(0.0, 1.0).toDouble();
      _link(wet, (owner: fx, field: 'mix'), name: _join(name, shown));
    } else if (!send && (fx.kind == 'Nave' || fx.kind == 'Relay')) {
      fx.mix = 0.3;
    }
    for (final (path, field, map) in links) {
      _link(d.at(path), (owner: fx, field: field), map: map, name: _join(name, shown));
    }
    return fx;
  }

  static double _division(String key, XmlNode d) => _sixteenths[_number(d, key, 3).round().clamp(0, 7)];

  /// A band pass as the two cuts of our delay.
  static Map<String, double> _band(bool on, double center, double octaves) {
    if (!on || center <= 0) return const {'lowCut': 20, 'highCut': 20000};
    final half = math.pow(2, octaves / 2);
    return {
      'lowCut': (center / half).clamp(20.0, 2000.0).toDouble(),
      'highCut': (center * half).clamp(500.0, 20000.0).toDouble(),
    };
  }

  /// Whether another track controls the effect, which then needs a route
  /// from there.
  double _key(XmlNode d, DraftInsert insert) {
    final side = d.child('SideChain');
    if (!_flag(side, 'OnOff')) return 0;
    final from = _trackId.firstMatch(side?.at('RoutedInput/Routable/Target')?['Value'] ?? '')?[1];
    if (from == null) return 0;
    keyed.add((from, insert));
    return 1;
  }

  static Map<String, double> _eq8(XmlNode d, List<(String, String, double Function(double))> links) {
    final out = <String, double>{'output': _number(d, 'GlobalGain')};
    for (var i = 0; i < 8; i++) {
      final path = 'Bands.$i/ParameterA';
      final band = d.at(path);
      final mode = _number(band, 'Mode', 3).round();
      final b = 'b${i + 1}';
      out.addAll({
        '${b}On': _flag(band, 'IsOn') ? 1 : 0,
        '${b}Type': const [3.0, 3.0, 1.0, 0.0, 5.0, 2.0, 4.0, 4.0][mode.clamp(0, 7)],
        '${b}Slope': mode == 0 || mode == 7 ? 3 : 0,
        '${b}Freq': _number(band, 'Freq', 1000),
        '${b}Gain': _number(band, 'Gain'),
        '${b}Q': _number(band, 'Q', 0.71),
      });
      for (final key in const ['Freq', 'Gain', 'Q']) {
        links.add(('$path/$key', '$b$key', _same));
      }
    }
    return out;
  }

  static Map<String, double> _autoFilter(XmlNode d, List<(String, String, double Function(double))> links) {
    // The cutoff is a key of the keyboard.
    double hz(double key) => (440 * math.pow(2, (key - 69) / 12)).clamp(20.0, 20000.0).toDouble();
    links.add(('Cutoff', 'cutoff', hz));
    final steep = _flag(d, 'Slope');
    final type = _number(d, 'FilterType', _number(d, 'LegacyFilterType')).round();
    return {
      'mode': switch (type) {
        1 => steep ? 3 : 2,
        2 => 4,
        3 => 5,
        _ => steep ? 1 : 0,
      },
      'cutoff': hz(_number(d, 'Cutoff', 135)),
      'resonance': (_number(d, 'Resonance') / 1.25).clamp(0.0, 1.0).toDouble(),
      'drive': _number(d, 'Drive').clamp(0.0, 24.0).toDouble(),
      // Its movement is in eighths of the keyboard.
      'lfoDepth': (_number(d, 'LfoAmount') / 12).clamp(0.0, 4.0).toDouble(),
      'lfoRate': _number(d, 'Lfo/Frequency', 1).clamp(0.02, 20.0).toDouble(),
      'envAmount': (_number(d, 'ModHub') / 12).clamp(-4.0, 4.0).toDouble(),
    };
  }

  // ---- Clips ------------------------------------------------------------------------

  static Iterable<({XmlNode node, bool session, int slot})> _clipsOf(_Track t) sync* {
    final from = t.node.at('DeviceChain/MainSequencer');
    if (from == null) return;
    final slots = from.child('ClipSlotList')?.children ?? const <XmlNode>[];
    for (final (i, s) in slots.indexed) {
      for (final c in s.at('ClipSlot/Value')?.children ?? const <XmlNode>[]) {
        yield (node: c, session: true, slot: i);
      }
    }
    for (final path in const ['ClipTimeable/ArrangerAutomation/Events', 'Sample/ArrangerAutomation/Events']) {
      for (final c in from.at(path)?.children ?? const <XmlNode>[]) {
        yield (node: c, session: false, slot: 0);
      }
    }
  }

  static double _lengthOf(XmlNode clip) {
    final loop = clip.child('Loop');
    final length = _number(loop, 'LoopEnd') - _number(loop, 'LoopStart');
    return length > 0 ? length : _number(clip, 'CurrentEnd') - _number(clip, 'CurrentStart');
  }

  /// Nothing is arranged: the rows of the session one after another, each
  /// as long as its longest clip.
  void _scenes(Map<String, _Track> byId) {
    final rows = <int, List<(_Track, XmlNode)>>{};
    for (final t in tracks) {
      for (final c in _clipsOf(t)) {
        (rows[c.slot] ??= []).add((t, c.node));
      }
    }
    if (rows.isEmpty) return;
    final names = set.child('Scenes')?.children ?? set.child('SceneNames')?.children ?? const <XmlNode>[];
    final bar = song.beatsPerBar * 4 / song.beatUnit;
    var at = 0.0;
    for (final i in rows.keys.toList()..sort()) {
      final clips = rows[i]!;
      final beats = clips.fold(0.0, (m, c) {
        final unwarped = c.$2.name == 'AudioClip' && !_flag(c.$2, 'IsWarped', true);
        return math.max(m, _lengthOf(c.$2) * (unwarped ? song.tempo / 60 : 1));
      });
      final length = math.max(1, (beats / bar - 0.001).ceil()) * bar;
      for (final (t, c) in clips) {
        final own = c.name == 'AudioClip' && !_flag(c, 'IsWarped', true)
            ? _lengthOf(c) * song.tempo / 60
            : _lengthOf(c);
        _clip(t, c, at, _flag(c, 'Loop/LoopOn', true) ? length : math.min(own, length), byId);
      }
      if (rows.length > 1) {
        final scene = i < names.length ? names[i] : null;
        final name = scene == null ? '' : (scene.child('Name')?['Value'] ?? scene['Value'] ?? '');
        song.markers.add((tick: _ticks(at), name: name.trim().isEmpty ? '${i + 1}' : name.trim()));
      }
      at += length;
    }
    song.note(RemarkKind.session);
  }

  DraftTrack _row(_Track t) {
    if (t.row case final row?) return row;
    final row = DraftTrack(t.name)..insert = t.insert;
    song.tracks.add(row);
    return t.row = row;
  }

  void _clip(_Track t, XmlNode c, double start, double length, Map<String, _Track> byId) {
    if (length <= 0 || start + length <= 0) return;
    final off = _flag(c, 'Disabled');
    if (c.name == 'MidiClip') {
      _midi(t, c, start, length, off, byId);
    } else if (c.name == 'AudioClip') {
      _audio(t, c, start, length, off);
    }
    if (c.at('Envelopes/Envelopes')?.children.isNotEmpty ?? false) {
      song.note(RemarkKind.automation, _join(t.name, _nameOf(c)));
    }
  }

  // ---- Notes ------------------------------------------------------------------------

  List<_Voice> _voicesOf(_Track t, Map<String, _Track> byId) {
    if (t.voices.isNotEmpty) return t.voices;
    final to = byId[_trackId.firstMatch(t.node.at('DeviceChain/MidiOutputRouting/Target')?['Value'] ?? '')?[1]];
    if (to != null && to.voices.isNotEmpty) return to.voices;
    // It played something outside the program, or nothing.
    final channel = _channel(t.name, t.insert);
    song.silent(channel);
    return t.voices = [_Voice(channel)];
  }

  void _midi(_Track t, XmlNode c, double start, double length, bool off, Map<String, _Track> byId) {
    final notes = <(double, double, int, double)>[];
    for (final track in c.at('Notes/KeyTracks')?.children ?? const <XmlNode>[]) {
      final key = _number(track, 'MidiKey', 60).round();
      for (final n in track.child('Notes')?.children ?? const <XmlNode>[]) {
        if (n['IsEnabled'] == 'false') continue;
        double at(String k) => double.tryParse(n[k] ?? '') ?? 0;
        notes.add((at('Time'), at('Duration'), key, (at('Velocity') / 127).clamp(0.0, 1.0).toDouble()));
      }
    }
    if (notes.isEmpty) return;
    final loop = c.child('Loop');
    final from = _number(loop, 'LoopStart'), to = _number(loop, 'LoopEnd', from + length);
    final first = from + _number(loop, 'StartRelative');
    final name = _nameOf(c);
    // Pieces of (start in the song, length, from, to, offset).
    if (!_flag(loop, 'LoopOn') || to <= from) {
      _repeat(t, name, notes, start, length, first, first + length, 0, off, byId);
    } else if (first < from) {
      final lead = math.min(to - first, length);
      _repeat(t, name, notes, start, lead, first, first + lead, 0, off, byId);
      if (length > lead) _repeat(t, name, notes, start + lead, length - lead, from, to, 0, off, byId);
    } else {
      _repeat(t, name, notes, start, length, from, to, first - from, off, byId);
    }
  }

  /// The notes between [from] and [to], over and over from [start] on for
  /// [length], beginning [skip] after [from].
  void _repeat(
    _Track t,
    String name,
    List<(double, double, int, double)> notes,
    double start,
    double length,
    double from,
    double to,
    double skip,
    bool off,
    Map<String, _Track> byId,
  ) {
    final pattern = DraftPattern(name, length: math.max(1, _ticks(to - from)), shared: true);
    for (final v in _voicesOf(t, byId)) {
      for (final (at, duration, pressed, velocity) in notes) {
        if (at < from - 1e-6 || at >= to - 1e-6) continue;
        final key = v.key(pressed);
        if (key == null) continue;
        final end = math.min(at + duration, to);
        if (v.channel case final channel?) {
          pattern.add(
            channel,
            Note(
              start: math.max(0, _ticks(at - from)),
              length: math.max(1, _ticks(end - at)),
              key: key,
              velocity: velocity,
            ),
          );
        } else if (!off) {
          for (var turn = start - skip; turn < start + length; turn += to - from) {
            final when = turn + at - from;
            if (when >= start - 1e-6 && when < start + length) {
              _slice(t, v, key, when, math.min(end - at, start + length - when), velocity);
            }
          }
        }
      }
    }
    if (pattern.notes.isEmpty) return;
    song.patterns.add(pattern);
    song.clips.add(
      DraftClip.pattern(_row(t), pattern, start: _ticks(start), length: _ticks(length), offset: _ticks(skip))
        ..muted = off,
    );
  }

  /// One part of a sound, put on the timeline where it was played.
  void _slice(_Track t, _Voice v, int key, double at, double length, double velocity) {
    final i = v.tuned ? 0 : key - v.first;
    if (i < 0 || i >= v.slices.length || v.gain <= 0) return;
    final (from, to) = v.slices[i];
    final semitones = v.tuned ? (key - v.first).clamp(-24, 24) : 0;
    final ratio = math.pow(2, -semitones / 12).toDouble();
    final whole = (to - from) * ratio * song.tempo / 60;
    final row = t.sliceRows[v.insert!] ??= () {
      final row = DraftTrack(v.insert == t.insert ? t.name : v.insert!.name)..insert = v.insert;
      song.tracks.add(row);
      return row;
    }();
    song.clips.add(
      DraftClip.audio(
          row,
          v.sample,
          start: _ticks(at),
          length: math.max(1, _ticks(v.whole ? whole : math.min(length, whole))),
        )
        ..name = p.basenameWithoutExtension(SampleFinder.nameOf(v.sample))
        ..sourceOffset = from
        ..gain = v.gain * velocity
        ..fadeOut = 12
        ..mode = semitones == 0 ? StretchMode.off : StretchMode.resample
        ..timeRatio = ratio,
    );
  }

  // ---- Audio ------------------------------------------------------------------------

  void _audio(_Track t, XmlNode c, double start, double length, bool off) {
    final id = _sample(c.child('SampleRef'));
    if (id == null) return;
    final loop = c.child('Loop');
    final from = _number(loop, 'LoopStart'), to = _number(loop, 'LoopEnd');
    final first = from + _number(loop, 'StartRelative');
    final warped = _flag(c, 'IsWarped', true);
    final beat = 60 / song.tempo;
    final markers = <(double, double)>[
      if (warped)
        for (final w in c.child('WarpMarkers')?.children ?? const <XmlNode>[])
          (double.tryParse(w['BeatTime'] ?? '') ?? 0, double.tryParse(w['SecTime'] ?? '') ?? 0),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final mode = _number(c, 'WarpMode').round();
    final pitch = _number(c, 'PitchCoarse') + _number(c, 'PitchFine') / 100;
    final name = _nameOf(c);
    final made = <DraftClip>[];
    final row = _row(t);

    /// [at] and [piece] are beats of the song; [second] is a place in the
    /// file that takes [ratio] times as long as it was recorded.
    void add(double at, double piece, double second, double ratio) {
      final a = _ticks(at), b = _ticks(at + piece);
      if (b <= a) return;
      final plain = (ratio - 1).abs() < 0.0005;
      made.add(
        DraftClip.audio(row, id, start: a, length: b - a)
          ..name = name
          ..sourceOffset = second
          ..gain = _number(c, 'SampleVolume', 1)
          ..pitch = mode == 3 && warped ? 0 : pitch
          ..mode = plain ? StretchMode.off : (mode == 3 ? StretchMode.resample : StretchMode.stretch)
          ..timeRatio = plain ? 1 : ratio
          ..muted = off,
      );
    }

    /// From [inside] on, in the units of the loop.
    void play(double at, double piece, double inside) {
      if (!warped) {
        add(at, piece, inside, 1);
        return;
      }
      for (final (b0, b1, s0, slope) in _warps(markers, inside, inside + piece, beat)) {
        add(at + b0 - inside, b1 - b0, s0, beat / slope);
      }
    }

    // The loop of a sound that keeps its speed is in seconds.
    final unit = warped ? 1.0 : beat;
    if (!_flag(loop, 'LoopOn') || to <= from) {
      play(start, length, first);
    } else {
      var at = start, inside = first;
      while (at < start + length - 1e-6 && made.length < 8192) {
        final piece = math.min((to - inside) / unit, start + length - at);
        if (piece <= 1e-6) break;
        play(at, piece, inside);
        at += piece;
        inside = from;
      }
    }
    if (made.isEmpty) return;
    if (_flag(c, 'Fade', true)) {
      made.first.fadeIn = _ticks(_number(c, 'Fades/FadeInLength') * (warped ? 1 : song.tempo / 60));
      made.last.fadeOut = _ticks(_number(c, 'Fades/FadeOutLength') * (warped ? 1 : song.tempo / 60));
    }
    song.clips.addAll(made);
  }

  /// The beats from [from] to [to] as parts of even speed: (beat, beat,
  /// second of the file, seconds per beat).
  static List<(double, double, double, double)> _warps(
    List<(double, double)> markers,
    double from,
    double to,
    double beat,
  ) {
    if (markers.length < 2) {
      final (b, s) = markers.firstOrNull ?? (0.0, 0.0);
      return [(from, to, s + (from - b) * beat, beat)];
    }
    final out = <(double, double, double, double)>[];
    for (var i = 0; i + 1 < markers.length; i++) {
      final (b0, s0) = markers[i];
      final (b1, s1) = markers[i + 1];
      if (b1 <= b0 || s1 <= s0) continue;
      // The first and the last go on beyond their markers.
      final a = i == 0 ? from : math.max(from, b0);
      final b = i + 2 == markers.length ? to : math.min(to, b1);
      if (b <= a) continue;
      final slope = (s1 - s0) / (b1 - b0);
      final last = out.lastOrNull;
      // Parts of nearly the same speed are one.
      if (last != null && (last.$4 / slope - 1).abs() < 0.002) {
        out.last = (last.$1, b, last.$3, last.$4);
      } else {
        out.add((a, b, s0 + (a - b0) * slope, slope));
      }
    }
    return out;
  }

  // ---- Automation -------------------------------------------------------------------

  Map<String, String>? _names;

  /// What the automatable value with the number [id] was called.
  String? _called(String id) {
    final names = _names ??= {
      for (final x in set.descendants)
        if (x.name == 'AutomationTarget' && x['Id'] != null) x['Id']!: _calledAt(x),
    };
    return names[id];
  }

  static String _calledAt(XmlNode target) {
    final value = target.parent!;
    XmlNode? device;
    XmlNode? track;
    for (var x = value.parent; x != null; x = x.parent) {
      if (device == null && x.parent?.name == 'Devices') device = x;
      if (const {'MidiTrack', 'AudioTrack', 'GroupTrack', 'ReturnTrack'}.contains(x.name)) track = x;
    }
    final own = value.parent?.child('ParameterName')?['Value'] ?? value.name;
    return [if (track != null) _nameOf(track), if (device != null) _shown(device), own].join(': ');
  }

  void _envelopes(XmlNode track) {
    for (final e in track.at('AutomationEnvelopes/Envelopes')?.children ?? const <XmlNode>[]) {
      final id = e.at('EnvelopeTarget/PointeeId')?['Value'] ?? '';
      final events = e.at('Automation/Events');
      if (events == null || events.children.length < 2) continue;
      final target = targets[id];
      if (target != null) {
        _automation(events, target);
        continue;
      }
      final name = _called(id);
      if (name == null) continue;
      if (name.endsWith('TimeSignature')) {
        for (final x in events.children.skip(1)) {
          final (beats, unit) = _signature(int.tryParse(x['Value'] ?? '') ?? 201);
          if (beats != song.beatsPerBar || unit != song.beatUnit) song.note(RemarkKind.signature, '$beats/$unit');
        }
      } else {
        song.note(RemarkKind.automation, name);
      }
    }
  }

  void _automation(XmlNode events, ({DraftTarget target, double Function(double) map, String name}) what) {
    final points = <DraftPoint>[];
    for (final x in events.children) {
      final at = double.tryParse(x['Time'] ?? '');
      final value = double.tryParse(x['Value'] ?? '');
      if (at == null || value == null) continue;
      // The first one stands long before the song: the value it starts with.
      points.add((tick: math.max(0, _ticks(at)), value: what.map(value), curve: AutoCurve.linear));
    }
    if (points.length < 2 || points.every((x) => x.value == points.first.value)) return;
    final (:owner, :field) = what.target;
    if (owner is DraftChannel && owner.plugin != null) {
      owner.plugin!.params[int.parse(field)] = PluginParamRange(what.name.split(': ').last, 0, 1);
    }
    if (owner is DraftEffect && owner.plugin != null && int.tryParse(field) != null) {
      owner.plugin!.params[int.parse(field)] = PluginParamRange(what.name.split(': ').last, 0, 1);
    }
    final end = song.clips.where((c) => c.target == null).fold(ppq * 4, (m, c) => math.max(m, c.start + c.length));
    final row = DraftTrack(what.name.isEmpty ? field : what.name);
    song.tracks.add(row);
    song.clips.add(
      DraftClip.automation(row, what.target, points, start: 0, length: math.max(end, points.last.tick + 1))
        ..name = what.name,
    );
  }
}
