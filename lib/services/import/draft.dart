import 'dart:math' as math;
import 'dart:typed_data';

import '../../model/project.dart';
import '../../model/song_settings.dart';
import 'plugin_state.dart';

/// A song read from the project file of another program, before it becomes
/// one of ours. Things refer to each other directly, there may be any
/// number of mixer inserts and effects, patterns may be of any length, and
/// levels are plain gains: [DraftSong.finish] fits all of it into a
/// [Project].

/// What the user should know about an imported song.
enum RemarkKind {
  /// An instrument or effect of the other program, played by one of ours.
  replaced,

  /// Something of the other program that we have nothing for.
  dropped,

  /// A plugin that is not installed here. It stays, with its settings.
  missingPlugin,

  /// A plugin that is here, but not in the form the song used, so that its
  /// settings do not fit.
  freshPlugin,

  /// A sound that came with the other program, played by one of ours.
  sound,

  /// Mixer channels that were joined because there were too many.
  merged,

  /// Automation of parameters that we do not have.
  automation,

  /// Tempo or time signature changes that were left out.
  signature,

  /// Notes that nothing played there either.
  silent,

  /// Clips that were only in the session view were put one after another.
  session,

  /// Clips of the session view that are not part of the arrangement.
  sessionLeft,
}

/// [name] is what it is about, [by] what took its place.
typedef Remark = ({RemarkKind kind, String name, String by});

/// A plugin as the other program names it.
class DraftPlugin {
  DraftPlugin({
    required this.format,
    required this.id,
    required this.name,
    this.vendor = '',
    this.path = '',
    this.state,
  });

  /// `vst3`, `vst2`, `clap`, or '' when it is not known.
  final String format;

  /// The id the engine uses; '' when the file does not say.
  final String id;
  final String name;
  final String vendor;
  final String path;
  final Uint8List? state;

  /// Automated parameters.
  final Map<int, PluginParamRange> params = {};
}

class DraftChannel {
  DraftChannel(this.name);

  String name;
  int color = -1;

  /// An engine sample id (`file:…`, `builtin:…`).
  String? sampleId;
  Instrument instrument = const Instrument.sampler();
  DraftPlugin? plugin;
  ChannelParams params = const ChannelParams();

  /// Linear.
  double gain = 1;
  DraftInsert? insert;
}

class DraftPattern {
  DraftPattern(this.name, {this.length = 0, this.shared = false});

  final String name;

  /// Ticks; 0 = as long as its notes, in whole bars.
  int length;

  /// It is only a container for the notes of a clip: equal ones become one
  /// pattern.
  final bool shared;
  final Map<DraftChannel, List<Note>> notes = {};

  void add(DraftChannel channel, Note note) => (notes[channel] ??= []).add(note);

  int get lastTick => notes.values.fold(0, (m, l) => l.fold(m, (m, n) => math.max(m, n.end)));
}

class DraftTrack {
  DraftTrack(this.name);

  String name;
  int color = -1;
  bool mute = false;
  bool solo = false;
  DraftInsert? insert;
}

class DraftEffect {
  DraftEffect(String this.kind, [this.values = const {}]) : plugin = null;
  DraftEffect.plugin(DraftPlugin this.plugin) : kind = null, values = const {};

  /// Product name of one of our effects.
  final String? kind;
  final Map<String, double> values;
  final DraftPlugin? plugin;
  bool on = true;
  double mix = 1;
}

class DraftRoute {
  DraftRoute(this.to, {this.level = 1, this.sidechain = false});

  DraftInsert to;
  final double level;
  final bool sidechain;
}

class DraftInsert {
  DraftInsert(this.name);

  String name;
  int color = -1;

  /// Linear.
  double gain = 1;
  double pan = 0;
  double width = 1;
  bool invert = false;
  bool mute = false;
  bool solo = false;

  /// Where it goes; ignored for the master.
  List<DraftRoute> routes = [];
  List<DraftEffect> effects = [];
}

/// What an automation clip controls: a field (`vol`, `pan`, …) of a
/// [DraftChannel] or a [DraftInsert], a parameter of a [DraftEffect] (its
/// key or `mix`; a number for a plugin), the plugin of a channel, or the
/// tempo ([owner] is the song).
typedef DraftTarget = ({Object owner, String field});

/// A point of a curve; [value] is in the units of the parameter: a linear
/// gain for volumes, BPM, Hz, 0..1 for plugins.
typedef DraftPoint = ({int tick, double value, AutoCurve curve});

class DraftClip {
  DraftClip.pattern(this.track, DraftPattern this.pattern, {required this.start, required this.length, this.offset = 0})
    : sampleId = null,
      target = null,
      points = const [];

  DraftClip.audio(this.track, String this.sampleId, {required this.start, required this.length, this.offset = 0})
    : pattern = null,
      target = null,
      points = const [];

  DraftClip.automation(
    this.track,
    DraftTarget this.target,
    this.points, {
    required this.start,
    required this.length,
    this.offset = 0,
  }) : pattern = null,
       sampleId = null;

  final DraftTrack track;
  final DraftPattern? pattern;
  final String? sampleId;
  final DraftTarget? target;
  final List<DraftPoint> points;
  int start;
  int length;

  /// Ticks of the pattern or curve skipped at the start.
  int offset;

  /// Of an automation clip: what it controls, for the report. [title] is
  /// what the user sees; without one it is named after its parameter.
  String name = '';
  String title = '';
  bool muted = false;

  // Audio clips.
  /// Seconds of the file skipped at the start.
  double sourceOffset = 0;

  /// Linear.
  double gain = 1;
  int fadeIn = 0;
  int fadeOut = 0;
  double pitch = 0;
  StretchMode mode = StretchMode.off;
  double timeRatio = 1;
  double sourceBpm = 0;

  /// The whole file was made to last this long; 0 = [timeRatio] says it.
  /// [sourceOffset] is then in seconds after that. [guessSeconds] is how
  /// long the file probably is, for when it is not here.
  double fitSeconds = 0;
  double guessSeconds = 0;
}

/// Names for what has none, in the language of the app.
class DraftNames {
  const DraftNames({required this.pattern, required this.track, required this.parameter});

  final String Function(int number) pattern;
  final String Function(int number) track;

  /// The name of an automation target of the project.
  final String Function(Project project, String target) parameter;
}

class DraftSong {
  DraftSong(this.program);

  /// The program it comes from.
  final String program;
  double tempo = 120;
  int beatsPerBar = 4;
  int beatUnit = 4;
  double swing = 0;
  final List<DraftChannel> channels = [];
  final List<DraftPattern> patterns = [];
  final List<DraftTrack> tracks = [];
  final List<DraftClip> clips = [];
  final List<({int tick, String name})> markers = [];

  /// The first one is the master.
  final List<DraftInsert> inserts = [DraftInsert('')];
  final Set<Remark> remarks = {};

  DraftInsert get master => inserts.first;

  void note(RemarkKind kind, [String name = '', String by = '']) => remarks.add((kind: kind, name: name, by: by));

  /// Files whose length has to be known before [finish].
  Set<String> get unmeasured => {
    for (final c in clips)
      if (c.fitSeconds > 0) ?c.sampleId,
  };

  /// Turns the lengths that files were fitted to into time ratios.
  /// [seconds] are the lengths of the files by themselves.
  void fit(Map<String, double> seconds) {
    for (final c in clips.where((c) => c.fitSeconds > 0)) {
      final own = seconds[c.sampleId] ?? c.guessSeconds;
      final ratio = own > 0.001 ? c.fitSeconds / own : 1.0;
      c
        ..sourceOffset = c.sourceOffset / ratio
        ..fitSeconds = 0;
      if ((ratio - 1).abs() < 0.0005) {
        c.mode = StretchMode.off;
      } else {
        c.timeRatio = ratio;
      }
    }
  }

  /// The project. [find] looks for a plugin on this computer.
  ({Project project, SongSettings song}) finish({
    required DraftNames names,
    required PluginUse? Function(DraftPlugin plugin) find,
  }) => _Finisher(this, names, find).run();
}

/// Where a volume knob or fader stands for a linear gain (the engine's
/// `volume_to_gain` the other way round).
double knobOfGain(double gain) =>
    gain <= 0 || gain.isNaN ? 0 : (unityVolume * math.sqrt(gain)).clamp(0.0, 1.0).toDouble();

double dbOfGain(double gain) => gain <= 1e-6 ? minClipGainDb : 20 * math.log(gain) / math.ln10;

double gainOfDb(double db) => math.pow(10, db / 20).toDouble();

class _Finisher {
  _Finisher(this.s, this.names, this.find);

  final DraftSong s;
  final DraftNames names;
  final PluginUse? Function(DraftPlugin) find;
  int _id = 1;

  final _channelIds = <DraftChannel, int>{};
  final _insertIndex = <DraftInsert, int>{};
  final _effectIds = <DraftEffect, int>{};
  final _parts = <DraftPattern, List<int>>{};

  static const _longest = maxPatternSteps * stepTicks;

  ({Project project, SongSettings song}) run() {
    final song = SongSettings.fromJson({
      'tempo': s.tempo,
      'beatsPerBar': s.beatsPerBar,
      'beatUnit': s.beatUnit,
      'songMode': s.clips.isNotEmpty,
    });
    _fitInserts();
    final mixer = _mixer();
    final channels = [for (final c in s.channels) _channel(c)];
    final patterns = _patterns();
    if (patterns.isEmpty) patterns.add(Pattern(id: _id++, name: names.pattern(1)));
    final trackIds = <DraftTrack, int>{};
    final tracks = [
      for (final (i, t) in s.tracks.indexed)
        Track(
          id: trackIds[t] = _id++,
          name: t.name.isEmpty ? names.track(i + 1) : t.name,
          color: t.color < 0 ? i % 8 : t.color % 8,
          mute: t.mute,
          solo: t.solo,
          insert: _insertIndex[t.insert] ?? masterInsert,
        ),
    ];
    while (tracks.length < Project.initialTracks) {
      final n = tracks.length;
      tracks.add(Track(id: _id++, name: names.track(n + 1), color: n % 8));
    }
    final bare = Project(
      channels: List.unmodifiable(channels),
      patterns: List.unmodifiable(patterns),
      swing: s.swing.clamp(0, 1).toDouble(),
      mixer: mixer,
    );
    final clips = [for (final c in s.clips) ..._clip(c, trackIds[c.track], bare)];
    return (
      project: bare.copyWith(
        arrangement: Arrangement(tracks: List.unmodifiable(tracks)).withClips(clips).withMarkers([
          for (final m in s.markers)
            if (m.tick >= 0) Marker(id: _id++, tick: m.tick, name: m.name),
        ]),
        nextId: _id,
      ),
      song: song,
    );
  }

  // ---- Mixer ----------------------------------------------------------------

  /// Removes inserts that do nothing and joins others with where they go
  /// until there are no more than the mixer has.
  void _fitInserts() {
    final list = s.inserts;
    bool used(DraftInsert x) =>
        s.channels.any((c) => c.insert == x) ||
        s.tracks.any((t) => t.insert == x) ||
        x.effects.isNotEmpty ||
        list.any((o) => o != x && o.routes.any((r) => r.to == x)) ||
        s.clips.any((c) => c.target?.owner == x);
    if (list.length > mixerInsertCount) list.removeWhere((x) => x != s.master && !used(x));
    if (list.length <= mixerInsertCount) return;

    // What is lost by joining: effects, level and automation.
    int worth(DraftInsert x) =>
        x.effects.length * 4 +
        (x.routes.length > 1 ? 3 : 0) +
        (s.clips.any((c) => c.target?.owner == x) ? 3 : 0) +
        list.where((o) => o.routes.any((r) => r.to == x)).length * 6;
    var joined = 0;
    while (list.length > mixerInsertCount) {
      // The last of the least: songs start with what matters.
      var k = 1;
      for (var i = 2; i < list.length; i++) {
        if (worth(list[i]) <= worth(list[k])) k = i;
      }
      final x = list.removeAt(k);
      final to = x.routes.where((r) => !r.sidechain && r.to != x).firstOrNull?.to ?? s.master;
      for (final c in s.channels.where((c) => c.insert == x)) {
        c
          ..insert = to
          ..gain *= x.gain
          ..params = c.params.copyWith(
            pan: (c.params.pan + x.pan).clamp(-1.0, 1.0).toDouble(),
            mute: c.params.mute || x.mute,
          );
      }
      for (final t in s.tracks.where((t) => t.insert == x)) {
        t
          ..insert = to
          ..mute = t.mute || x.mute;
        for (final c in s.clips.where((c) => c.track == t && c.sampleId != null)) {
          c.gain *= x.gain;
        }
      }
      for (final o in list) {
        o.routes = [
          for (final r in o.routes)
            if (r.to != x)
              r
            else if (to != o && !o.routes.any((q) => q.to == to))
              DraftRoute(to, level: r.level, sidechain: r.sidechain),
        ];
      }
      for (final fx in x.effects) {
        s.note(RemarkKind.dropped, '${x.name}: ${fx.plugin?.name ?? fx.kind}');
      }
      joined++;
    }
    s.note(RemarkKind.merged, '$joined');
  }

  /// The faders of other programs go further up than ours: what is above
  /// it comes from an effect, unless the level is automated.
  void _louder(DraftInsert x) {
    final most = math.pow(1 / unityVolume, 2).toDouble();
    if (x.gain <= most || x.effects.length >= fxSlotCount) return;
    if (s.clips.any((c) => c.target?.owner == x && c.target?.field == 'vol')) return;
    x.effects.add(DraftEffect('Span', {'width': 1, 'output': dbOfGain(x.gain / most)}));
    x.gain = most;
  }

  Mixer _mixer() {
    for (final (i, x) in s.inserts.indexed) {
      _insertIndex[x] = i;
      _louder(x);
    }
    var m = const Mixer();
    for (final (i, x) in s.inserts.indexed) {
      for (final fx in x.effects.skip(fxSlotCount)) {
        s.note(RemarkKind.dropped, '${x.name}: ${fx.plugin?.name ?? fx.kind}');
      }
      m = m.update(i, (o) {
        var out = o.copyWith(
          name: i == masterInsert ? '' : x.name,
          color: x.color < 0 ? -1 : x.color % 8,
          volume: knobOfGain(x.gain),
          pan: x.pan.clamp(-1.0, 1.0).toDouble(),
          width: x.width.clamp(0.0, 2.0).toDouble(),
          invert: x.invert,
          mute: x.mute,
          solo: x.solo,
          routes: const [],
        );
        for (final (k, fx) in x.effects.take(fxSlotCount).indexed) {
          out = out.withSlot(k, _effect(fx));
        }
        return out;
      });
    }
    // Routes last: none may lead back.
    for (final (i, x) in s.inserts.indexed.skip(1)) {
      for (final r in x.routes) {
        final to = _insertIndex[r.to];
        if (to == null || m[i].route(to) != null || !m.canRoute(i, to)) continue;
        final route = MixerRoute(to: to, level: r.level.clamp(0.0, 2.0).toDouble(), sidechain: r.sidechain);
        m = m.update(i, (o) => o.copyWith(routes: List.unmodifiable([...o.routes, route])));
      }
    }
    return m;
  }

  EffectSlot? _effect(DraftEffect fx) {
    final id = _effectIds[fx] = _id++;
    if (fx.plugin case final plugin?) {
      return EffectSlot.plugin(id, _use(plugin)).copyWith(enabled: fx.on, mix: fx.mix.clamp(0.0, 1.0).toDouble());
    }
    final spec = fxKindByName(fx.kind);
    if (spec == null) return null;
    return EffectSlot(
      id: id,
      kind: spec.code,
      enabled: fx.on,
      mix: fx.mix.clamp(0.0, 1.0).toDouble(),
      params: List.unmodifiable([for (final p in spec.params) p.clamp(fx.values[p.key] ?? p.def)]),
    );
  }

  PluginUse _use(DraftPlugin d) {
    final found = find(d);
    if (found == null) s.note(RemarkKind.missingPlugin, d.name);
    final use =
        found ??
        PluginUse(
          ref: PluginRef(format: d.format.isEmpty ? 'vst3' : d.format, path: d.path, id: d.id.isEmpty ? d.name : d.id),
          name: d.name,
          vendor: d.vendor,
        );
    // Settings only mean something to the plugin that made them.
    final same =
        found == null ||
        (found.ref.format == d.format && (d.id.isEmpty || found.ref.id.toUpperCase() == d.id.toUpperCase()));
    if (!same && d.state != null) s.note(RemarkKind.freshPlugin, d.name, found.ref.format.toUpperCase());
    return use.copyWith(
      state: !same || d.state == null
          ? null
          : found != null && d.id.isEmpty && d.format == 'vst2'
          ? vst2StateOf(d.state!, found.ref.id)
          : d.state,
      params: same ? Map.unmodifiable(d.params) : const {},
    );
  }

  // ---- Channels and patterns --------------------------------------------------

  Channel _channel(DraftChannel c) {
    final n = _channelIds.length;
    final id = _channelIds[c] = _id++;
    return Channel(
      id: id,
      name: c.name,
      color: c.color < 0 ? n % 8 : c.color % 8,
      sampleId: c.plugin == null ? c.sampleId : null,
      instrument: c.plugin == null ? c.instrument : Instrument.plugin(_use(c.plugin!)),
      params: c.params.copyWith(
        volume: knobOfGain(c.gain),
        pan: c.params.pan.clamp(-1.0, 1.0).toDouble(),
        insert: _insertIndex[c.insert] ?? masterInsert,
      ),
    );
  }

  /// Makes the patterns, cutting those that are too long into parts.
  List<Pattern> _patterns() {
    final out = <Pattern>[];
    final known = <String, List<int>>{};
    final barTicks = math.max(stepTicks, s.beatsPerBar * ppq * 4 ~/ math.max(1, s.beatUnit));
    for (final p in s.patterns) {
      if (p.length <= 0) p.length = math.max(1, (p.lastTick / barTicks).ceil()) * barTicks;
      final parts = math.max(1, (p.length / _longest).ceil());
      final made = <Pattern>[];
      for (var k = 0; k < parts; k++) {
        final from = k * _longest;
        final length = math.min(_longest, p.length - from);
        final notes = <int, List<Note>>{};
        for (final MapEntry(key: channel, value: list) in p.notes.entries) {
          final id = _channelIds[channel];
          final here = [
            for (final n in list)
              if (n.start >= from && n.start < from + length)
                n.copyWith(start: n.start - from, length: math.max(1, n.length)),
          ];
          if (id != null && here.isNotEmpty) notes[id] = List.unmodifiable(sortNotes(here));
        }
        made.add(
          Pattern(
            id: 0,
            name: parts == 1 ? p.name : '${p.name} ${k + 1}'.trim(),
            steps: math.max(1, (length / stepTicks).ceil()),
            notes: Map.unmodifiable(notes),
          ),
        );
      }
      final key = p.shared ? '${p.length}|${made.map(_contents).join('|')}' : null;
      final same = known[key];
      if (same != null) {
        _parts[p] = same;
        continue;
      }
      final ids = <int>[];
      for (final x in made) {
        ids.add(_id);
        out.add(x.copyWith(id: _id++, name: x.name.isEmpty ? names.pattern(out.length + 1) : x.name));
      }
      _parts[p] = ids;
      if (key != null) known[key] = ids;
    }
    return out;
  }

  static String _contents(Pattern p) => [
    for (final e in p.notes.entries)
      '${e.key}:${e.value.map((n) => '${n.start},${n.length},${n.key},${n.velocity},${n.pan},${n.slide}').join(';')}',
  ].join('/');

  // ---- Clips ------------------------------------------------------------------

  Iterable<Clip> _clip(DraftClip c, int? track, Project project) {
    if (track == null || c.length <= 0) return const [];
    if (c.pattern case final pattern?) return _patternClips(c, pattern, track);
    if (c.sampleId case final sample?) {
      return [
        Clip(
          id: _id++,
          trackId: track,
          kind: ClipKind.audio,
          start: math.max(0, c.start),
          length: c.length,
          sampleId: sample,
          name: c.name,
          sourceOffset: math.max(0, c.sourceOffset),
          gainDb: dbOfGain(c.gain).clamp(minClipGainDb, maxClipGainDb).toDouble(),
          fadeIn: c.fadeIn.clamp(0, c.length),
          fadeOut: c.fadeOut.clamp(0, c.length),
          pitch: c.pitch.clamp(-maxClipPitch, maxClipPitch).toDouble(),
          mode: c.mode,
          timeRatio: c.timeRatio.clamp(minTimeRatio, maxTimeRatio).toDouble(),
          sourceBpm: math.max(0, c.sourceBpm),
          muted: c.muted,
        ),
      ];
    }
    return _automation(c, track, project);
  }

  Iterable<Clip> _patternClips(DraftClip c, DraftPattern pattern, int track) sync* {
    final parts = _parts[pattern];
    if (parts == null) return;
    Clip make(int start, int length, int part, int offset) => Clip(
      id: _id++,
      trackId: track,
      kind: ClipKind.pattern,
      patternId: parts[part],
      start: start,
      length: length,
      offset: offset,
      muted: c.muted,
    );
    // One clip repeats its pattern by itself, if the pattern ends on a step.
    if (parts.length == 1 && pattern.length % stepTicks == 0) {
      yield make(c.start, c.length, 0, c.offset % pattern.length);
      return;
    }
    var at = c.start;
    var inside = c.offset % pattern.length;
    while (at < c.start + c.length) {
      final part = inside ~/ _longest;
      final end = math.min((part + 1) * _longest, pattern.length);
      final length = math.min(end - inside, c.start + c.length - at);
      yield make(at, length, part, inside - part * _longest);
      at += length;
      inside = end >= pattern.length ? 0 : end;
    }
  }

  Iterable<Clip> _automation(DraftClip c, int track, Project project) {
    final (:owner, :field) = c.target!;
    final key = switch (owner) {
      DraftSong() => tempoTarget,
      final DraftChannel x when x.plugin != null && int.tryParse(field) != null =>
        _channelIds[x] == null ? null : pluginTarget(channelPluginKey(_channelIds[x]!), int.parse(field)),
      final DraftChannel x => _channelIds[x] == null ? null : channelTarget(_channelIds[x]!, field),
      final DraftInsert x => _insertIndex[x] == null ? null : insertTarget(_insertIndex[x]!, field),
      final DraftEffect x when _effectIds[x] == null => null,
      final DraftEffect x when field == 'mix' => fxMixTarget(_effectIds[x]!),
      final DraftEffect x when x.plugin != null => pluginTarget(
        effectPluginKey(_effectIds[x]!),
        int.tryParse(field) ?? -1,
      ),
      final DraftEffect x => fxTarget(
        _effectIds[x]!,
        fxKindByName(x.kind)?.params.indexWhere((p) => p.key == field) ?? -1,
      ),
      _ => null,
    };
    final target = key == null ? null : AutoTarget.resolve(key, project);
    if (target == null || c.points.isEmpty) {
      s.note(RemarkKind.automation, c.name);
      return const [];
    }
    final volume = field == 'vol' && owner is! DraftEffect;
    return [
      Clip(
        id: _id++,
        trackId: track,
        kind: ClipKind.automation,
        target: key,
        name: c.title.isNotEmpty ? c.title : names.parameter(project, key!),
        start: math.max(0, c.start),
        length: c.length,
        offset: math.max(0, c.offset),
        muted: c.muted,
        points: sortPoints([
          for (final p in c.points)
            AutoPoint(math.max(0, p.tick), target.map.norm(volume ? knobOfGain(p.value) : p.value), p.curve),
        ]),
      ),
    ];
  }
}
