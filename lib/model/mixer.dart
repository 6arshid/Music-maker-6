import 'package:flutter/foundation.dart';

import '../engine/engine_api.dart';
import 'effects.dart';

export 'effects.dart';

/// Mixer inserts including the master (index 0).
const int mixerInsertCount = 33;

/// Index of the master insert.
const int masterInsert = 0;

/// Volume fader position of unity gain.
const double unityVolume = 0.8;

/// One connection out of an insert: audio (post-fader send) or a sidechain
/// feed into the target's dynamics.
@immutable
class MixerRoute {
  const MixerRoute({required this.to, this.level = 1, this.sidechain = false});

  /// Target insert (0 = master).
  final int to;

  /// Send level 0..2 (1 = unity).
  final double level;

  /// Feeds the target's sidechain input instead of its audio.
  final bool sidechain;

  MixerRoute copyWith({double? level}) => MixerRoute(to: to, level: level ?? this.level, sidechain: sidechain);

  RouteDto toDto() => RouteDto(to: to, level: level, sidechain: sidechain);

  Map<String, Object?> toJson() => {'to': to, if (level != 1) 'level': level, if (sidechain) 'sc': true};

  static MixerRoute? fromJson(Map<String, Object?> j) {
    final to = (j['to'] as num?)?.toInt();
    if (to == null || to < 0 || to >= mixerInsertCount) return null;
    return MixerRoute(
      to: to,
      level: ((j['level'] as num?)?.toDouble() ?? 1).clamp(0.0, 2.0),
      sidechain: j['sc'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MixerRoute && to == other.to && level == other.level && sidechain == other.sidechain;

  @override
  int get hashCode => Object.hash(to, level, sidechain);
}

const _noSlots = <EffectSlot?>[null, null, null, null, null, null, null, null, null, null];

/// One mixer channel: fader, pan, stereo width, polarity, mute/solo, ten
/// effect slots and its routes.
@immutable
class MixerInsert {
  const MixerInsert({
    this.name = '',
    this.color = -1,
    this.volume = unityVolume,
    this.pan = 0,
    this.width = 1,
    this.invert = false,
    this.mute = false,
    this.solo = false,
    this.routes = defaultRoutes,
    this.slots = _noSlots,
    this.inputLeft = -1,
    this.inputRight = -1,
    this.arm = false,
    this.monitor = false,
  });

  /// Input channels an insert can name (device channels are 0-based).
  static const maxInputChannel = 63;

  /// Inserts feed the master until routed elsewhere.
  static const defaultRoutes = [MixerRoute(to: masterInsert)];

  static const master = MixerInsert(routes: []);

  /// '' = the default name ("Insert 3", "Master").
  final String name;

  /// Palette index, -1 = no colour.
  final int color;

  /// 0..1 fader; 0.8 = unity gain.
  final double volume;

  /// −1..1.
  final double pan;

  /// 0 mono .. 1 unchanged .. 2 extra wide.
  final double width;

  /// Polarity (phase) inverted.
  final bool invert;
  final bool mute;
  final bool solo;
  final List<MixerRoute> routes;

  /// Exactly [fxSlotCount] entries; null = empty slot.
  final List<EffectSlot?> slots;

  /// Audio input: the device channel of the left (or mono) signal, −1 =
  /// none, and of the right one, −1 = mono.
  final int inputLeft;
  final int inputRight;

  /// Recording armed; input heard through the insert.
  final bool arm;
  final bool monitor;

  bool get hasInput => inputLeft >= 0;
  bool get stereoInput => hasInput && inputRight >= 0;

  EffectSlot? slot(int i) => i >= 0 && i < slots.length ? slots[i] : null;

  int get effectCount => slots.where((s) => s != null).length;

  /// The route to [to] (an insert sends either audio or a sidechain feed
  /// to a target, never both — like the engine).
  MixerRoute? route(int to) {
    for (final r in routes) {
      if (r.to == to) return r;
    }
    return null;
  }

  /// Audio routes only (sidechain feeds excluded).
  Iterable<MixerRoute> get audioRoutes => routes.where((r) => !r.sidechain);

  MixerInsert copyWith({
    String? name,
    int? color,
    double? volume,
    double? pan,
    double? width,
    bool? invert,
    bool? mute,
    bool? solo,
    List<MixerRoute>? routes,
    List<EffectSlot?>? slots,
    int? inputLeft,
    int? inputRight,
    bool? arm,
    bool? monitor,
  }) => MixerInsert(
    name: name ?? this.name,
    color: color ?? this.color,
    volume: volume ?? this.volume,
    pan: pan ?? this.pan,
    width: width ?? this.width,
    invert: invert ?? this.invert,
    mute: mute ?? this.mute,
    solo: solo ?? this.solo,
    routes: routes ?? this.routes,
    slots: slots ?? this.slots,
    inputLeft: inputLeft ?? this.inputLeft,
    inputRight: inputRight ?? this.inputRight,
    arm: arm ?? this.arm,
    monitor: monitor ?? this.monitor,
  );

  /// Same input, arm and monitor settings.
  bool sameInput(MixerInsert o) =>
      inputLeft == o.inputLeft && inputRight == o.inputRight && arm == o.arm && monitor == o.monitor;

  /// Replaces one slot (null empties it).
  MixerInsert withSlot(int i, EffectSlot? fx) =>
      copyWith(slots: List.unmodifiable([for (var k = 0; k < fxSlotCount; k++) k == i ? fx : slot(k)]));

  InsertParamsDto toParamsDto() =>
      InsertParamsDto(volume: volume, pan: pan, width: width, invert: invert, mute: mute, solo: solo);

  MixerInsertSync toSync() => MixerInsertSync(
    params: toParamsDto(),
    routes: [for (final r in routes) r.toDto()],
    slots: [
      for (var k = 0; k < fxSlotCount; k++)
        if (slot(k) case final fx?) fx.toDto(k),
    ],
  );

  bool sameParams(MixerInsert o) =>
      volume == o.volume && pan == o.pan && width == o.width && invert == o.invert && mute == o.mute && solo == o.solo;

  /// Same routes (ignoring levels) and the same effect in every slot
  /// (ignoring settings): only fast-path updates are needed.
  bool sameStructure(MixerInsert o) {
    if (routes.length != o.routes.length) return false;
    for (var k = 0; k < routes.length; k++) {
      if (routes[k].to != o.routes[k].to || routes[k].sidechain != o.routes[k].sidechain) return false;
    }
    for (var k = 0; k < fxSlotCount; k++) {
      final a = slot(k), b = o.slot(k);
      if ((a == null) != (b == null)) return false;
      if (a != null && (a.id != b!.id || a.kind != b.kind)) return false;
    }
    return true;
  }

  Map<String, Object?> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (color >= 0) 'color': color,
    if (volume != unityVolume) 'volume': volume,
    if (pan != 0) 'pan': pan,
    if (width != 1) 'width': width,
    if (invert) 'invert': true,
    if (mute) 'mute': true,
    if (solo) 'solo': true,
    'routes': [for (final r in routes) r.toJson()],
    if (effectCount > 0)
      'slots': {
        for (var k = 0; k < fxSlotCount; k++)
          if (slot(k) case final fx?) '$k': fx.toJson(),
      },
    if (hasInput) 'input': [inputLeft, inputRight],
    if (arm) 'arm': true,
    if (monitor) 'monitor': true,
  };

  static MixerInsert fromJson(Map<String, Object?> j, {required bool isMaster}) {
    double n(String k, double def, double lo, double hi) => ((j[k] as num?)?.toDouble() ?? def).clamp(lo, hi);
    final rawSlots = (j['slots'] as Map?)?.cast<String, Object?>() ?? const {};
    final rawRoutes = j['routes'] as List?;
    var (inL, inR) = (-1, -1);
    if (j['input'] case [final num l, final num r] when !isMaster) {
      inL = l.toInt().clamp(-1, maxInputChannel);
      inR = inL < 0 ? -1 : r.toInt().clamp(-1, maxInputChannel);
    }
    return MixerInsert(
      name: j['name'] as String? ?? '',
      color: (j['color'] as num?)?.toInt() ?? -1,
      volume: n('volume', unityVolume, 0, 1),
      pan: n('pan', 0, -1, 1),
      width: n('width', 1, 0, 2),
      invert: j['invert'] as bool? ?? false,
      mute: j['mute'] as bool? ?? false,
      solo: j['solo'] as bool? ?? false,
      routes: isMaster
          ? const []
          : rawRoutes == null
          ? defaultRoutes
          : List.unmodifiable([for (final r in rawRoutes) ?MixerRoute.fromJson((r as Map).cast<String, Object?>())]),
      slots: List.unmodifiable([
        for (var k = 0; k < fxSlotCount; k++)
          if (rawSlots['$k'] case final Map<Object?, Object?> s)
            EffectSlot.fromJson(s.cast<String, Object?>())
          else
            null,
      ]),
      inputLeft: inL,
      inputRight: inR,
      arm: inL >= 0 && (j['arm'] as bool? ?? false),
      monitor: inL >= 0 && (j['monitor'] as bool? ?? false),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MixerInsert &&
      name == other.name &&
      color == other.color &&
      sameParams(other) &&
      listEquals(routes, other.routes) &&
      listEquals(slots, other.slots) &&
      sameInput(other);

  @override
  int get hashCode => Object.hash(
    name,
    color,
    volume,
    pan,
    width,
    invert,
    mute,
    solo,
    Object.hashAll(routes),
    Object.hashAll(slots),
    inputLeft,
    inputRight,
    arm,
    monitor,
  );
}

const _i = MixerInsert();

/// The mixer: the master and 32 inserts.
@immutable
class Mixer {
  const Mixer({this.inserts = defaultInserts});

  static const defaultInserts = <MixerInsert>[
    MixerInsert.master,
    _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, //
    _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, _i, //
  ];

  /// Exactly [mixerInsertCount] entries.
  final List<MixerInsert> inserts;

  MixerInsert operator [](int i) => inserts[i];

  bool get anySolo => inserts.any((x) => x.solo);

  /// Applies [f] to insert [i]; returns this when nothing changes.
  Mixer update(int i, MixerInsert Function(MixerInsert) f) {
    if (i < 0 || i >= inserts.length) return this;
    final next = f(inserts[i]);
    if (next == inserts[i]) return this;
    return Mixer(inserts: List.unmodifiable([for (var k = 0; k < inserts.length; k++) k == i ? next : inserts[k]]));
  }

  /// Whether signal (audio or sidechain) can flow from [from] to [to].
  bool feeds(int from, int to) {
    final seen = <int>{};
    final stack = [from];
    while (stack.isNotEmpty) {
      final b = stack.removeLast();
      if (b == to) return true;
      if (!seen.add(b)) continue;
      for (final r in inserts[b].routes) {
        stack.add(r.to);
      }
    }
    return false;
  }

  /// A new route from → to keeps the graph acyclic (the engine drops
  /// routes that would loop, so the UI never offers them).
  bool canRoute(int from, int to) =>
      from != to && from > masterInsert && from < inserts.length && to >= 0 && to < inserts.length && !feeds(to, from);

  /// (insert, slot) of the effect with [id], or null.
  (int, int)? locate(int id) {
    for (var i = 0; i < inserts.length; i++) {
      for (var s = 0; s < fxSlotCount; s++) {
        if (inserts[i].slot(s)?.id == id) return (i, s);
      }
    }
    return null;
  }

  EffectSlot? effect(int id) {
    final at = locate(id);
    return at == null ? null : inserts[at.$1].slot(at.$2);
  }

  /// Inserts with a route (audio or sidechain) into insert [to].
  List<int> sourcesOf(int to) => [
    for (var i = 1; i < inserts.length; i++)
      if (inserts[i].route(to) != null) i,
  ];

  MixerSync toSync() => MixerSync(inserts: [for (final x in inserts) x.toSync()]);

  List<Object?> toJson() => [for (final x in inserts) x.toJson()];

  static Mixer fromJson(Object? j) {
    final list = j is List ? j : const [];
    if (list.isEmpty) return const Mixer();
    final loaded = [
      for (var i = 0; i < mixerInsertCount; i++)
        i < list.length && list[i] is Map
            ? MixerInsert.fromJson((list[i] as Map).cast<String, Object?>(), isMaster: i == masterInsert)
            : (i == masterInsert ? MixerInsert.master : _i),
    ];
    return _acyclic(loaded);
  }

  /// Keeps routes in order while they leave the graph acyclic and unique
  /// (a damaged file must not show routes the engine ignores).
  static Mixer _acyclic(List<MixerInsert> loaded) {
    var m = Mixer(inserts: [for (final x in loaded) x.copyWith(routes: const [])]);
    for (var i = 1; i < loaded.length; i++) {
      for (final r in loaded[i].routes) {
        final dup = m[i].routes.any((x) => x.to == r.to);
        if (!dup && m.canRoute(i, r.to)) m = m.update(i, (x) => x.copyWith(routes: [...x.routes, r]));
      }
    }
    return Mixer(
      inserts: List.unmodifiable([for (var i = 0; i < loaded.length; i++) loaded[i].copyWith(routes: m[i].routes)]),
    );
  }

  @override
  bool operator ==(Object other) => other is Mixer && listEquals(inserts, other.inserts);

  @override
  int get hashCode => Object.hashAll(inserts);
}
