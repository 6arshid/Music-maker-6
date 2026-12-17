import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../engine/engine_api.dart';
import 'project.dart';

/// Automation: the playlist's automation clips of one parameter form a
/// lane. Points hold knob positions (0..1); a [ValueMap] turns them into
/// parameter values exactly like the parameter's knob does.
///
/// The engine plays lanes (native/mm6_engine/src/automation.rs); the UI
/// evaluates them with the same rules to show automated knobs moving and
/// to keep the project in step when playback stops:
/// - inside clips: the clip that starts last among those under the tick
///   (equal starts: the later one in playlist order);
/// - between clips: the value at the end of the clip that ended last;
/// - before the first clip: the value at its start.
///
/// Targets are keys: `ch:<channel>:<field>`, `syn:<channel>:<param>`,
/// `pad:<channel>:<pad>:<field>`, `ins:<insert>:<field>`,
/// `send:<from>:<to>`, `fx:<effect>:<param>`, `fxmix:<effect>`,
/// `fxp:<effect>:<param>` and `chp:<channel>:<param>` (a plugin's
/// parameters), `swing`, `tempo`.

const String swingTarget = 'swing';
const String tempoTarget = 'tempo';

/// The tempo knob: 20..400 BPM, three decimals.
const ValueMap tempoMap = ValueMap(20, 400, step: 0.001);

String channelTarget(int channelId, String field) => 'ch:$channelId:$field';
String synthTarget(int channelId, String param) => 'syn:$channelId:$param';
String padTarget(int channelId, int pad, String field) => 'pad:$channelId:$pad:$field';
String insertTarget(int insert, String field) => 'ins:$insert:$field';
String sendTarget(int from, int to) => 'send:$from:$to';
String fxTarget(int effectId, int index) => 'fx:$effectId:$index';
String fxMixTarget(int effectId) => 'fxmix:$effectId';

/// The target of parameter [param] of the plugin [key] (`fx:…` or `ch:…`).
String pluginTarget(String key, int param) => '${key.replaceFirst(':', 'p:')}:$param';

/// The plugin and parameter that a target names; null for other targets.
({String key, int param})? pluginOfTarget(String target) => switch (target.split(':')) {
  ['fxp', final id, final p] when int.tryParse(p) != null => (key: 'fx:$id', param: int.parse(p)),
  ['chp', final id, final p] when int.tryParse(p) != null => (key: 'ch:$id', param: int.parse(p)),
  _ => null,
};

/// How a knob position becomes a value. The index is the engine's code.
enum MapCurve {
  linear,

  /// `min · (max / min)^t` (min > 0): frequencies, times.
  log,
  square,

  /// Envelope seconds (short times get most of the travel).
  cube,
}

/// Knob position (0..1) ↔ parameter value. Mirrors the engine's
/// `ValueMap`.
@immutable
class ValueMap {
  const ValueMap(this.min, this.max, {this.curve = MapCurve.linear, this.step = 0, this.table = const []});

  final double min;
  final double max;
  final MapCurve curve;

  /// Rounding step (0 = continuous).
  final double step;

  /// Engine values of a stepped parameter's positions (FM ratios, wave
  /// codes); empty = the value itself.
  final List<double> table;

  bool get _log => curve == MapCurve.log && min > 0 && max > 0;

  /// The value as the project stores it.
  double value(double n) {
    final t = n.isFinite ? n.clamp(0.0, 1.0) : 0.0;
    var v = switch (curve) {
      _ when _log => min * math.pow(max / min, t),
      MapCurve.square => min + (max - min) * t * t,
      MapCurve.cube => min + (max - min) * t * t * t,
      _ => min + (max - min) * t,
    }.toDouble();
    v = v.clamp(math.min(min, max), math.max(min, max)).toDouble();
    if (step > 0) {
      // Whole fractions round like the knobs do (×100 / 100), so values
      // come out identical.
      final inv = 1 / step;
      final whole = inv.roundToDouble();
      v = (inv - whole).abs() < 1e-9 ? (v * whole).roundToDouble() / whole : (v / step).roundToDouble() * step;
    }
    return v;
  }

  /// The value the engine sets (the table entry of a stepped choice).
  double engineValue(double n) {
    final v = value(n);
    if (table.isEmpty) return v;
    return table[v.round().clamp(0, table.length - 1)];
  }

  /// Knob position of a stored value.
  double norm(double v) {
    if (!v.isFinite || max == min) return 0;
    final double t;
    if (_log) {
      t = math.log(math.max(v, 1e-12) / min) / math.log(max / min);
    } else {
      final f = (v - min) / (max - min);
      t = switch (curve) {
        MapCurve.square => math.sqrt(math.max(0, f)),
        MapCurve.cube => math.pow(math.max(0, f), 1 / 3).toDouble(),
        _ => f,
      };
    }
    return t.clamp(0.0, 1.0);
  }

  ValueMapDto toDto() =>
      ValueMapDto(curve: curve.index, min: min, max: max, step: step, table: Float32List.fromList(table));

  @override
  bool operator ==(Object other) =>
      other is ValueMap &&
      min == other.min &&
      max == other.max &&
      curve == other.curve &&
      step == other.step &&
      listEquals(table, other.table);

  @override
  int get hashCode => Object.hash(min, max, curve, step, Object.hashAll(table));
}

/// Engine codes of the Trio LFO waves the editor offers (S&H is 5).
const List<double> trioLfoWaveCodes = [0, 1, 2, 3, 5];

typedef _Field<T> = ({ValueMap map, double Function(T) read, T Function(T, double) write});

final Map<String, _Field<ChannelParams>> _channelFields = {
  'vol': (map: const ValueMap(0, 1), read: (x) => x.volume, write: (x, v) => x.copyWith(volume: v)),
  'pan': (map: const ValueMap(-1, 1), read: (x) => x.pan, write: (x, v) => x.copyWith(pan: v)),
  'pitch': (map: const ValueMap(-24, 24, step: 0.01), read: (x) => x.pitch, write: (x, v) => x.copyWith(pitch: v)),
  'attack': (
    map: const ValueMap(0, 5, curve: MapCurve.cube),
    read: (x) => x.attack,
    write: (x, v) => x.copyWith(attack: v),
  ),
  'decay': (
    map: const ValueMap(0, 5, curve: MapCurve.cube),
    read: (x) => x.decay,
    write: (x, v) => x.copyWith(decay: v),
  ),
  'sustain': (map: const ValueMap(0, 1), read: (x) => x.sustain, write: (x, v) => x.copyWith(sustain: v)),
  'release': (
    map: const ValueMap(0, 5, curve: MapCurve.cube),
    read: (x) => x.release,
    write: (x, v) => x.copyWith(release: v),
  ),
  'cutoff': (
    map: const ValueMap(20, 20000, curve: MapCurve.log),
    read: (x) => x.cutoff,
    write: (x, v) => x.copyWith(cutoff: v),
  ),
  'res': (map: const ValueMap(0, 1), read: (x) => x.resonance, write: (x, v) => x.copyWith(resonance: v)),
};

final Map<String, _Field<KitPad>> _padFields = {
  'tune': (map: const ValueMap(-24, 24, step: 0.1), read: (x) => x.tune, write: (x, v) => x.copyWith(tune: v)),
  'decay': (map: const ValueMap(0, 1), read: (x) => x.decay, write: (x, v) => x.copyWith(decay: math.max(0.02, v))),
  'level': (map: const ValueMap(0, 1), read: (x) => x.level, write: (x, v) => x.copyWith(level: v)),
  'pan': (map: const ValueMap(-1, 1), read: (x) => x.pan, write: (x, v) => x.copyWith(pan: v)),
};

final Map<String, _Field<MixerInsert>> _insertFields = {
  'vol': (map: const ValueMap(0, 1), read: (x) => x.volume, write: (x, v) => x.copyWith(volume: v)),
  'pan': (map: const ValueMap(-1, 1), read: (x) => x.pan, write: (x, v) => x.copyWith(pan: v)),
  'width': (map: const ValueMap(0, 2), read: (x) => x.width, write: (x, v) => x.copyWith(width: v)),
};

/// The knob mapping of a synth parameter.
ValueMap synthMap(InstrumentKind kind, String param, ParamSpec spec) {
  final List<double> table;
  if (kind == InstrumentKind.orbit && param.endsWith('.ratio')) {
    table = orbitRatios;
  } else if (kind == InstrumentKind.trio && param.startsWith('l') && param.endsWith('.wave')) {
    table = trioLfoWaveCodes;
  } else {
    table = const [];
  }
  return ValueMap(
    spec.exp ? math.max(spec.min, 1e-3) : spec.min,
    spec.max,
    curve: spec.exp ? MapCurve.log : MapCurve.linear,
    step: spec.step ?? 0,
    table: table,
  );
}

/// The knob mapping of an effect parameter.
ValueMap fxMap(FxParamSpec spec) => ValueMap(
  spec.min,
  spec.max,
  curve: spec.curve == FxCurve.log && spec.min > 0
      ? MapCurve.log
      : (spec.curve == FxCurve.square ? MapCurve.square : MapCurve.linear),
  step: spec.stepped ? 1 : 0,
);

/// A parameter automation can drive, resolved against a project.
@immutable
class AutoTarget {
  const AutoTarget._(this.key, this.map, this._read, this._write);

  final String key;
  final ValueMap map;
  final double? Function(Project) _read;
  final Project Function(Project, double) _write;

  bool get isTempo => key == tempoTarget;

  /// Knob position of the parameter in [p] ([tempo] for the tempo, which
  /// lives in the transport).
  double norm(Project p, {double tempo = 130}) => map.norm(isTempo ? tempo : (_read(p) ?? map.min));

  /// [p] with the parameter at knob position [n]; [p] itself when nothing
  /// changes (the tempo is the transport's: callers set it there).
  Project write(Project p, double n) => isTempo ? p : _write(p, map.value(n));

  /// Resolves [key]; null when it is malformed or names something [p] does
  /// not have.
  static AutoTarget? resolve(String key, Project p) {
    final parts = key.split(':');
    int? n(String s) => int.tryParse(s);
    switch (parts) {
      case [swingTarget]:
        return AutoTarget._(
          key,
          const ValueMap(0, 1),
          (p) => p.swing,
          (p, v) => v == p.swing ? p : p.copyWith(swing: v),
        );
      case [tempoTarget]:
        return AutoTarget._(key, tempoMap, (_) => null, (p, _) => p);
      case ['ch', final id, final f]:
        final cid = n(id);
        final field = _channelFields[f];
        if (cid == null || field == null || p.channelById(cid) == null) return null;
        return AutoTarget._(key, field.map, (p) => p.channelById(cid)?.params.let(field.read), (p, v) {
          final c = p.channelById(cid);
          if (c == null || field.read(c.params) == v) return p;
          return p.updateChannel(cid, (c) => c.copyWith(params: field.write(c.params, v)));
        });
      case ['syn', final id, final param]:
        final cid = n(id);
        final inst = cid == null ? null : p.channelById(cid)?.instrument;
        final spec = inst?.specs[param];
        if (inst == null || !inst.isSynth || spec == null) return null;
        final kind = inst.kind;
        Instrument? synth(Project p) {
          final i = p.channelById(cid!)?.instrument;
          return i?.kind == kind ? i : null;
        }

        return AutoTarget._(key, synthMap(kind, param, spec), (p) => synth(p)?.v(param), (p, v) {
          final i = synth(p);
          if (i == null) return p;
          final next = i.withValue(param, v);
          if (identical(next, i)) return p;
          return p.updateChannel(cid!, (c) => c.copyWith(instrument: next));
        });
      case ['pad', final id, final pad, final f]:
        final cid = n(id), index = n(pad);
        final field = _padFields[f];
        final inst = cid == null ? null : p.channelById(cid)?.instrument;
        if (inst == null || index == null || field == null) return null;
        if (inst.kind != InstrumentKind.kit || index < 0 || index >= inst.pads.length) return null;
        KitPad? kitPad(Project p) {
          final i = p.channelById(cid!)?.instrument;
          return i != null && i.kind == InstrumentKind.kit && index < i.pads.length ? i.pads[index] : null;
        }

        return AutoTarget._(key, field.map, (p) => kitPad(p)?.let(field.read), (p, v) {
          final kp = kitPad(p);
          if (kp == null) return p;
          final next = field.write(kp, v);
          if (next == kp) return p;
          return p.updateChannel(cid!, (c) => c.copyWith(instrument: c.instrument.withPad(index, next)));
        });
      case ['ins', final i, final f]:
        final index = n(i);
        final field = _insertFields[f];
        if (index == null || field == null || index < 0 || index >= p.mixer.inserts.length) return null;
        return AutoTarget._(
          key,
          field.map,
          (p) => index < p.mixer.inserts.length ? field.read(p.mixer[index]) : null,
          (p, v) => _withMixer(p, p.mixer.update(index, (x) => field.read(x) == v ? x : field.write(x, v))),
        );
      case ['send', final a, final b]:
        final from = n(a), to = n(b);
        if (from == null || to == null || from < 0 || from >= p.mixer.inserts.length) return null;
        if (p.mixer[from].route(to) == null) return null;
        return AutoTarget._(
          key,
          const ValueMap(0, 2),
          (p) => from < p.mixer.inserts.length ? p.mixer[from].route(to)?.level : null,
          (p, v) => _withMixer(
            p,
            p.mixer.update(
              from,
              (x) => x.route(to)?.level == v || x.route(to) == null
                  ? x
                  : x.copyWith(
                      routes: List.unmodifiable([for (final r in x.routes) r.to == to ? r.copyWith(level: v) : r]),
                    ),
            ),
          ),
        );
      case ['fx', final id, final param]:
        final fid = n(id), index = n(param);
        final fx = fid == null ? null : p.mixer.effect(fid);
        if (fx == null || index == null || index < 0 || index >= fx.spec.params.length) return null;
        return AutoTarget._(
          key,
          fxMap(fx.spec.params[index]),
          (p) => p.mixer.effect(fid!)?.v(index),
          (p, v) => _withEffect(p, fid!, (fx) => fx.withParam(index, v)),
        );
      case ['fxmix', final id]:
        final fid = n(id);
        if (fid == null || p.mixer.effect(fid) == null) return null;
        return AutoTarget._(
          key,
          const ValueMap(0, 1),
          (p) => p.mixer.effect(fid)?.mix,
          (p, v) => _withEffect(p, fid, (fx) => fx.mix == v ? fx : fx.copyWith(mix: v)),
        );
      case ['fxp' || 'chp', _, _]:
        final of = pluginOfTarget(key);
        final range = of == null ? null : p.pluginUse(of.key)?.params[of.param];
        // Its value is in the plugin, not in the project.
        return range == null ? null : AutoTarget._(key, range.map, (_) => null, (p, _) => p);
    }
    return null;
  }

  static Project _withMixer(Project p, Mixer m) => identical(m, p.mixer) ? p : p.copyWith(mixer: m);

  static Project _withEffect(Project p, int id, EffectSlot Function(EffectSlot) f) {
    final at = p.mixer.locate(id);
    if (at == null) return p;
    final fx = p.mixer[at.$1].slot(at.$2)!;
    final next = f(fx);
    if (next == fx) return p;
    return _withMixer(p, p.mixer.update(at.$1, (x) => x.withSlot(at.$2, next)));
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// Whether an automation clip plays: it has a target and points, is not
/// muted and sits on a track that is not muted. Solo does not silence
/// automation (a soloed track still hears its automated mix).
bool automationClipActive(Clip c, Map<int, Track> tracks) {
  if (!c.isAutomation || c.muted || c.target == null || c.points.isEmpty || c.length <= 0) return false;
  final t = tracks[c.trackId];
  return t != null && !t.mute;
}

/// Value of a curve ([points] sorted by tick) at tick [t] of the same
/// coordinates: the first value before the first point, the last after
/// the last; equal ticks jump (the later point holds from its tick).
double curveAt(List<AutoPoint> points, double t) {
  final n = points.length;
  if (n == 0) return 0;
  if (t < points.first.tick) return points.first.value;
  if (t >= points[n - 1].tick) return points[n - 1].value;
  // The last point at or before t: points[i].tick <= t < points[i + 1].tick.
  var lo = 0, hi = n;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (points[mid].tick <= t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final a = points[lo - 1], b = points[lo];
  final f = (t - a.tick) / (b.tick - a.tick);
  return switch (a.curve) {
    AutoCurve.linear => a.value + (b.value - a.value) * f,
    AutoCurve.step => a.value,
    AutoCurve.smooth => a.value + (b.value - a.value) * (1 - math.cos(math.pi * f)) * 0.5,
  };
}

/// One clip of a lane: active over [start, end); its curve starts at
/// [origin] (the clip start minus its trimmed offset).
class _LaneClip {
  _LaneClip(this.start, this.end, this.origin, this.points);
  final double start;
  final double end;
  final double origin;
  final List<AutoPoint> points;

  double at(double t) => curveAt(points, t - origin);
}

/// The automation clips of one target, evaluated like the engine does.
class AutoLane {
  AutoLane._(this.target, this._clips);

  /// Builds a lane from clips in playlist order (only active ones count).
  static AutoLane? of(String target, Iterable<Clip> clips) {
    final list = <_LaneClip>[];
    for (final c in clips) {
      if (c.length <= 0 || c.points.isEmpty) continue;
      final pts = [for (final p in sortPoints(c.points)) p.copyWith(value: p.value.clamp(0.0, 1.0))];
      list.add(_LaneClip(c.start.toDouble(), c.end.toDouble(), (c.start - c.offset).toDouble(), pts));
    }
    if (list.isEmpty) return null;
    // Stable by start: equal starts keep playlist order.
    final idx = List.generate(list.length, (i) => i)
      ..sort((a, b) {
        final c = list[a].start.compareTo(list[b].start);
        return c != 0 ? c : a.compareTo(b);
      });
    return AutoLane._(target, [for (final i in idx) list[i]]);
  }

  final String target;
  final List<_LaneClip> _clips;

  /// Ticks covered by clips (the first start to the last end).
  double get start => _clips.first.start;
  double get end => _clips.map((c) => c.end).reduce(math.max);

  /// Knob position at tick [t].
  double valueAt(double t) {
    final clips = _clips;
    // Clips starting at or before t.
    var below = 0;
    while (below < clips.length && clips[below].start <= t) {
      below++;
    }
    for (var i = below - 1; i >= 0; i--) {
      if (t < clips[i].end) return clips[i].at(t);
    }
    if (below > 0) {
      // Between clips: the end of the one that ended last (ties: later).
      var best = 0;
      for (var i = 1; i < below; i++) {
        if (clips[i].end >= clips[best].end) best = i;
      }
      return clips[best].at(clips[best].end);
    }
    // Before the first clip: the start of the clip that wins there.
    final first = clips.first.start;
    var j = 0;
    while (j + 1 < clips.length && clips[j + 1].start <= first) {
      j++;
    }
    return clips[j].at(clips[j].start);
  }
}

/// Lanes of every automated target (active clips only), by target key.
Map<String, AutoLane> buildLanes(Arrangement a) {
  final tracks = {for (final t in a.tracks) t.id: t};
  final byTarget = <String, List<Clip>>{};
  for (final c in a.clips) {
    if (automationClipActive(c, tracks)) byTarget.putIfAbsent(c.target!, () => []).add(c);
  }
  return {for (final e in byTarget.entries) e.key: ?AutoLane.of(e.key, e.value)};
}

/// What the engine plays: lanes of targets the project has.
List<AutoLaneSync> automationSync(Project p) {
  final a = p.arrangement;
  final tracks = {for (final t in a.tracks) t.id: t};
  final byTarget = <String, List<Clip>>{};
  for (final c in a.clips) {
    if (automationClipActive(c, tracks)) byTarget.putIfAbsent(c.target!, () => []).add(c);
  }
  final out = <AutoLaneSync>[];
  for (final e in byTarget.entries) {
    final target = AutoTarget.resolve(e.key, p);
    if (target == null) continue;
    out.add(
      AutoLaneSync(
        target: e.key,
        map: target.map.toDto(),
        clips: [
          for (final c in e.value)
            AutoClipSync(
              start: c.start,
              length: c.length,
              points: [
                for (final pt in c.points)
                  AutoPointSync(
                    tick: (c.start - c.offset + pt.tick).toDouble(),
                    value: pt.value,
                    curve: pt.curve.index,
                  ),
              ],
            ),
        ],
      ),
    );
  }
  return out;
}

/// [p] with every automated parameter (but the tempo) at its lane's value
/// at [tick]. Returns [p] itself when nothing changes.
Project applyLanes(Project p, Map<String, AutoLane> lanes, double tick) {
  var out = p;
  for (final lane in lanes.values) {
    if (lane.target == tempoTarget) continue;
    final target = AutoTarget.resolve(lane.target, out);
    if (target != null) out = target.write(out, lane.valueAt(tick));
  }
  return out;
}

/// Thins a recorded curve (tick, value): drops points within [epsilon]
/// (in knob travel) of the line through their neighbours
/// (Ramer–Douglas–Peucker on the value axis).
List<(double, double)> thinCurve(List<(double, double)> pts, {double epsilon = 0.005}) {
  if (pts.length <= 2) return [...pts];
  final keep = List<bool>.filled(pts.length, false);
  keep[0] = true;
  keep[pts.length - 1] = true;
  final stack = <(int, int)>[(0, pts.length - 1)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    if (b - a < 2) continue;
    final (t0, v0) = pts[a];
    final (t1, v1) = pts[b];
    var worst = -1.0;
    var at = -1;
    for (var i = a + 1; i < b; i++) {
      final (t, v) = pts[i];
      final line = t1 == t0 ? v0 : v0 + (v1 - v0) * (t - t0) / (t1 - t0);
      final d = (v - line).abs();
      if (d > worst) {
        worst = d;
        at = i;
      }
    }
    if (worst > epsilon) {
      keep[at] = true;
      stack
        ..add((a, at))
        ..add((at, b));
    }
  }
  return [
    for (var i = 0; i < pts.length; i++)
      if (keep[i]) pts[i],
  ];
}

/// Cuts the range [start, end) out of the automation clips of [target]
/// (a recorded pass replaces what was there). Clips inside go, clips
/// across an edge are trimmed, a clip across the whole range is split;
/// pieces shorter than [minPiece] go. New pieces take ids from [nextId].
({List<Clip> clips, int nextId}) punchAutomation(
  List<Clip> clips,
  String target,
  int start,
  int end, {
  required int nextId,
  int minPiece = 30,
}) {
  var id = nextId;
  final out = <Clip>[];
  for (final c in clips) {
    if (!c.isAutomation || c.target != target || c.end <= start || c.start >= end) {
      out.add(c);
      continue;
    }
    // Left piece: [c.start, start).
    if (c.start < start && start - c.start >= minPiece) out.add(c.copyWith(length: start - c.start));
    // Right piece: [end, c.end), its curve where it was.
    if (c.end > end && c.end - end >= minPiece) {
      final d = end - c.start;
      final right = c.copyWith(start: end, length: c.end - end, offset: c.offset + d);
      out.add(c.start < start ? right.copyWith(id: id++) : right);
    }
  }
  return (clips: out, nextId: id);
}

/// A recorded pass (tick, knob position) as an automation clip (no id or
/// track yet): thinned, at least [minLength] ticks long.
Clip? clipFromPass(
  List<(double, double)> pass,
  String target,
  String name, {
  int minLength = ppq ~/ 4,
  double epsilon = 0.005,
}) {
  final finite = [
    for (final p in pass)
      if (p.$1.isFinite && p.$2.isFinite) p,
  ];
  if (finite.isEmpty) return null;
  final pts = thinCurve(finite, epsilon: epsilon);
  final start = math.max(0, pts.first.$1.floor());
  final length = math.max(minLength, pts.last.$1.ceil() - start);
  final points = <AutoPoint>[];
  for (final (t, v) in pts) {
    final tick = (t.round() - start).clamp(0, length);
    if (points.isNotEmpty && points.last.tick >= tick) points.removeLast();
    points.add(AutoPoint(tick, v.clamp(0.0, 1.0)));
  }
  return Clip(
    id: 0,
    trackId: 0,
    kind: ClipKind.automation,
    start: start,
    length: length,
    target: target,
    name: name,
    points: List.unmodifiable(points),
  );
}

/// Row for an automation clip of [target] over [start, end): a track that
/// already holds automation of the target and is free there, else the
/// first free track, else a new row (`tracks.length`).
int automationRow(Arrangement a, String target, int start, int end) {
  bool free(Track t) => !a.clips.any((c) => c.trackId == t.id && c.start < end && c.end > start);
  final holding = {
    for (final c in a.clips)
      if (c.isAutomation && c.target == target) c.trackId,
  };
  for (var i = 0; i < a.tracks.length; i++) {
    if (holding.contains(a.tracks[i].id) && free(a.tracks[i])) return i;
  }
  for (var i = 0; i < a.tracks.length; i++) {
    if (free(a.tracks[i])) return i;
  }
  return a.tracks.length;
}

/// A MIDI controller bound to a parameter (MIDI learn).
@immutable
class MidiLink {
  const MidiLink({required this.source, required this.target, this.name = ''});

  /// Control change number 0..127, or [pitchBend].
  final int source;

  /// Automation target key.
  final String target;

  /// "Kick · Volume", for lists and recorded clips.
  final String name;

  static const int pitchBend = 128;

  /// Controllers the engine reserves (sustain pedal, channel mode).
  static bool reserved(int cc) => cc == 64 || (cc >= 120 && cc <= 127);

  Map<String, Object?> toJson() => {'source': source, 'target': target, if (name.isNotEmpty) 'name': name};

  static MidiLink? fromJson(Object? j) {
    if (j is! Map) return null;
    final source = (j['source'] as num?)?.toInt();
    final target = j['target'];
    if (source == null || source < 0 || source > pitchBend || target is! String || target.isEmpty) return null;
    return MidiLink(source: source, target: target, name: j['name'] as String? ?? '');
  }

  @override
  bool operator ==(Object other) =>
      other is MidiLink && source == other.source && target == other.target && name == other.name;

  @override
  int get hashCode => Object.hash(source, target, name);
}
