import 'dart:math' as math;

import '../../core/digits.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart' show builtinSoundName;
import '../../model/song_settings.dart';

/// A project to start from, with its song settings.
typedef ProjectStart = ({Project project, SongSettings song});

/// The values of a factory preset, by its name.
Map<String, double> presetValues(List<SynthPreset> list, String name) =>
    list.firstWhere((p) => p.name == name, orElse: () => list.first).values;

/// Assembles a project that ships with the app, with consecutive ids and
/// names in the language of [l].
class ProjectBuilder {
  ProjectBuilder(this.l);

  final L10n l;
  int _id = 1;
  final _channels = <Channel>[];

  /// Notes of the first pattern when no pattern was made with [pattern].
  final _notes = <int, List<Note>>{};
  final _patterns = <Pattern>[];
  final _tracks = <Track>[];
  final _clips = <Clip>[];
  final _markers = <Marker>[];
  var _mixer = const Mixer();
  double swing = 0;
  String? _trackName;
  int _trackInsert = 0;

  String _digits(String s) => Digits.localize(s, l.localeName);

  Channel _channel(int id) => _channels.firstWhere((c) => c.id == id);

  String channelName(int id) => _channel(id).name;

  // ---- Channels -----------------------------------------------------------

  /// Kick, clap, closed hat and snare samplers (their ids).
  List<int> drums({bool withSnare = true}) => [
    for (final s in ['kick', 'clap', 'hat_closed', if (withSnare) 'snare']) drum(s),
  ];

  /// A sampler with the engine's own sound `builtin:`[sound].
  int drum(String sound, {double? volume, double pan = 0, double pitch = 0, int? color}) => _add(
    Channel(
      id: _id,
      name: builtinSoundName(l, 'builtin:$sound') ?? sound,
      sampleId: 'builtin:$sound',
      color: color ?? _channels.length % 8,
      params: const ChannelParams().copyWith(volume: volume, pan: pan, pitch: pitch),
    ),
  );

  int synth(Instrument instrument, String name, {double? volume, int? color}) => _add(
    Channel(
      id: _id,
      name: name,
      color: color ?? _channels.length % 8,
      instrument: instrument,
      params: const ChannelParams().copyWith(volume: volume),
    ),
  );

  int _add(Channel c) {
    _channels.add(c);
    return _id++;
  }

  void steps(int channel, List<int> steps, {double velocity = defaultVelocity}) =>
      _notes[channel] = List.unmodifiable([for (final s in steps) Note(start: s * stepTicks, velocity: velocity)]);

  void route(int channel, int insert) {
    final i = _channels.indexWhere((c) => c.id == channel);
    _channels[i] = _channels[i].copyWith(params: _channels[i].params.copyWith(insert: insert));
  }

  // ---- Mixer --------------------------------------------------------------

  /// Names insert [index] and fills its slots; returns [index].
  int insert(
    int index,
    String name, {
    List<EffectSlot> effects = const [],
    (int, double)? sendTo,
    (int, double)? alsoTo,
    bool input = false,
    double? volume,
  }) {
    _mixer = _mixer.update(index, (x) {
      var out = x.copyWith(
        name: name,
        volume: volume,
        routes: [
          const MixerRoute(to: masterInsert),
          for (final s in [?sendTo, ?alsoTo]) MixerRoute(to: s.$1, level: s.$2),
        ],
        inputLeft: input ? 0 : null,
        arm: input ? true : null,
      );
      for (final (slot, fx) in effects.indexed) {
        out = out.withSlot(slot, fx);
      }
      return out;
    });
    return index;
  }

  /// Effects on the master, from its first slot.
  void master(List<EffectSlot> effects) => _mixer = _mixer.update(masterInsert, (x) {
    var out = x;
    for (final (slot, fx) in effects.indexed) {
      out = out.withSlot(slot, fx);
    }
    return out;
  });

  /// Insert [from] only steers the compressor on [to]; it is not heard there.
  void sidechain(int from, int to) => _mixer = _mixer.update(
    from,
    (x) => x.copyWith(routes: List.unmodifiable([...x.routes, MixerRoute(to: to, sidechain: true)])),
  );

  EffectSlot effect(String name, [Map<String, double> values = const {}]) {
    final kind = fxKindSpecs.indexWhere((s) => s.name == name);
    var fx = EffectSlot.create(_id++, kind);
    final keys = [for (final p in fx.spec.params) p.key];
    final params = [...fx.params];
    for (final e in values.entries) {
      params[keys.indexOf(e.key)] = e.value;
    }
    fx = EffectSlot(id: fx.id, kind: kind, params: List.unmodifiable(params));
    return fx;
  }

  /// The parametric EQ with only its low cut on.
  EffectSlot lowCut(double hz) => effect('Contour', {'b1On': 1, 'b1Freq': hz});

  /// A reverb for a send insert: fully wet.
  EffectSlot reverbSend([Map<String, double> values = const {}]) => effect('Nave', {'mix': 1, ...values});

  // ---- Patterns and playlist ------------------------------------------------

  /// A pattern of [steps] sixteenths; returns its id.
  int pattern(String name, int steps, Map<int, List<Note>> notes) {
    _patterns.add(
      Pattern(
        id: _id,
        name: name,
        steps: steps,
        notes: Map.unmodifiable({for (final e in notes.entries) e.key: List<Note>.unmodifiable(sortNotes(e.value))}),
      ),
    );
    return _id++;
  }

  void firstTrack(String name, int insert) {
    _trackName = name;
    _trackInsert = insert;
  }

  /// The next playlist track; returns its id.
  int track(String name) {
    _tracks.add(Track(id: _id, name: name, color: _tracks.length % 8));
    return _id++;
  }

  /// Places pattern [pattern] at [bar] (4/4, from 0), repeated to fill
  /// [bars]. Its clips have the colour of the track.
  void place(int track, int pattern, {required num bar, required num bars}) {
    final length = _patterns.firstWhere((p) => p.id == pattern).lengthTicks;
    final end = ((bar + bars) * _barTicks).round();
    for (var at = (bar * _barTicks).round(); at < end; at += length) {
      _clips.add(
        Clip(
          id: _id++,
          trackId: track,
          kind: ClipKind.pattern,
          patternId: pattern,
          start: at,
          length: math.min(length, end - at),
        ),
      );
    }
  }

  /// An automation clip for [target]; [points] are (bar, value, curve)
  /// with values as the parameter shows them.
  void automate(
    int track,
    String target,
    String name, {
    required num bar,
    required num bars,
    required List<(num, double, AutoCurve)> points,
  }) {
    final map = AutoTarget.resolve(target, _project)!.map;
    _clips.add(
      Clip(
        id: _id++,
        trackId: track,
        kind: ClipKind.automation,
        target: target,
        name: name,
        start: (bar * _barTicks).round(),
        length: (bars * _barTicks).round(),
        points: sortPoints([
          for (final (at, value, curve) in points) AutoPoint((at * _barTicks).round(), map.norm(value), curve),
        ]),
      ),
    );
  }

  void marker(num bar, String name) => _markers.add(Marker(id: _id++, tick: (bar * _barTicks).round(), name: name));

  static const _barTicks = ppq * 4;

  Project get _project => Project(channels: _channels, mixer: _mixer);

  Project build() {
    if (_patterns.isEmpty) pattern(_digits(l.patternName(1)), 16, _notes);
    for (var i = _tracks.length; i < Project.initialTracks; i++) {
      final first = i == 0 && _trackName != null;
      _tracks.add(
        Track(
          id: _id++,
          name: first ? _trackName! : _digits(l.trackName(i + 1)),
          color: i % 8,
          insert: first ? _trackInsert : 0,
        ),
      );
    }
    return Project(
      channels: List.unmodifiable(_channels),
      patterns: List.unmodifiable(_patterns),
      swing: swing,
      arrangement: Arrangement(tracks: List.unmodifiable(_tracks)).withClips(_clips).withMarkers(_markers),
      mixer: _mixer,
      nextId: _id,
    );
  }
}
