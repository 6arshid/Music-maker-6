import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../src/rust/api/instruments.dart';
import 'plugin.dart';

/// What a channel plays.
enum InstrumentKind {
  sampler,
  trio,
  orbit,
  kit,
  soundFont,
  plugin;

  int get code => index;
}

/// How a parameter is shown and how a knob maps onto it.
enum ParamUnit { plain, percent, hz, seconds, semitones, cents, ratio, octaves, choice }

/// One synthesizer parameter: range, default and knob curve.
@immutable
class ParamSpec {
  const ParamSpec(this.id, this.min, this.max, this.def, {this.unit = ParamUnit.plain, this.exp = false, this.step});

  final String id;
  final double min;
  final double max;
  final double def;
  final ParamUnit unit;

  /// Exponential knob (frequencies, times).
  final bool exp;

  /// Quantization (1 for integers / choices).
  final double? step;

  double clamp(double v) {
    var x = v.clamp(min, max).toDouble();
    if (step != null) x = (x / step!).roundToDouble() * step!;
    return x;
  }

  /// Knob position 0..1 → value.
  double fromNorm(double n) {
    final t = n.clamp(0.0, 1.0);
    if (exp) {
      final lo = math.max(min, 1e-3);
      return clamp(lo * math.pow(max / lo, t));
    }
    return clamp(min + (max - min) * t);
  }

  /// Value → knob position 0..1.
  double toNorm(double v) {
    if (exp) {
      final lo = math.max(min, 1e-3);
      final x = math.max(v, lo);
      return (math.log(x / lo) / math.log(max / lo)).clamp(0.0, 1.0);
    }
    return ((v - min) / (max - min)).clamp(0.0, 1.0);
  }
}

const _wave = ParamUnit.choice;

/// Trio (subtractive) parameters.
final Map<String, ParamSpec> trioSpecs = {
  for (final s in <ParamSpec>[
    for (var o = 1; o <= 3; o++) ...[
      ParamSpec('o$o.wave', 0, 4, o == 3 ? 2 : 1, unit: _wave, step: 1),
      ParamSpec('o$o.oct', -4, 4, o == 3 ? -1 : 0, unit: ParamUnit.octaves, step: 1),
      ParamSpec('o$o.semi', -12, 12, 0, unit: ParamUnit.semitones, step: 1),
      ParamSpec('o$o.fine', -100, 100, o == 2 ? 7 : 0, unit: ParamUnit.cents, step: 1),
      ParamSpec('o$o.level', 0, 1, o == 1 ? 0.8 : (o == 2 ? 0.6 : 0), unit: ParamUnit.percent),
      ParamSpec('o$o.pw', 0.05, 0.95, 0.5, unit: ParamUnit.percent),
    ],
    const ParamSpec('unison', 1, 8, 1, step: 1),
    const ParamSpec('detune', 0, 1, 0.2, unit: ParamUnit.percent),
    const ParamSpec('spread', 0, 1, 0.5, unit: ParamUnit.percent),
    const ParamSpec('filter', 0, 4, 1, unit: _wave, step: 1),
    const ParamSpec('cutoff', 20, 20000, 3200, unit: ParamUnit.hz, exp: true),
    const ParamSpec('res', 0, 1, 0.2, unit: ParamUnit.percent),
    const ParamSpec('envAmt', -1, 1, 0.25, unit: ParamUnit.percent),
    const ParamSpec('keyTrack', 0, 1, 0.3, unit: ParamUnit.percent),
    const ParamSpec('fA', 0.001, 10, 0.005, unit: ParamUnit.seconds, exp: true),
    const ParamSpec('fD', 0.001, 10, 0.4, unit: ParamUnit.seconds, exp: true),
    const ParamSpec('fS', 0, 1, 0.3, unit: ParamUnit.percent),
    const ParamSpec('fR', 0.001, 10, 0.3, unit: ParamUnit.seconds, exp: true),
    const ParamSpec('aA', 0.001, 10, 0.005, unit: ParamUnit.seconds, exp: true),
    const ParamSpec('aD', 0.001, 10, 0.3, unit: ParamUnit.seconds, exp: true),
    const ParamSpec('aS', 0, 1, 0.8, unit: ParamUnit.percent),
    const ParamSpec('aR', 0.001, 10, 0.25, unit: ParamUnit.seconds, exp: true),
    for (var l = 1; l <= 2; l++) ...[
      ParamSpec('l$l.wave', 0, 4, 0, unit: _wave, step: 1),
      ParamSpec('l$l.rate', 0.05, 40, 5, unit: ParamUnit.hz, exp: true),
      ParamSpec('l$l.amount', 0, 1, 0, unit: ParamUnit.percent),
      ParamSpec('l$l.target', 0, 4, 0, unit: _wave, step: 1),
    ],
    const ParamSpec('glide', 0, 2, 0, unit: ParamUnit.seconds),
    const ParamSpec('gain', 0, 1, 0.7, unit: ParamUnit.percent),
  ])
    s.id: s,
};

/// Frequency ratios an Orbit operator can take (harmonic + classic bell
/// ratios), so the knob lands on musical values.
const List<double> orbitRatios = [0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16];

/// Orbit (FM) parameters. `op$i.ratio` stores an index into [orbitRatios].
final Map<String, ParamSpec> orbitSpecs = {
  for (final s in <ParamSpec>[
    const ParamSpec('alg', 0, 7, 0, unit: _wave, step: 1),
    const ParamSpec('fb', 0, 1, 0, unit: ParamUnit.percent),
    const ParamSpec('glide', 0, 2, 0, unit: ParamUnit.seconds),
    const ParamSpec('gain', 0, 1, 0.7, unit: ParamUnit.percent),
    for (var i = 1; i <= 4; i++) ...[
      ParamSpec('op$i.ratio', 0, orbitRatios.length - 1.0, i == 3 ? 3 : 1, unit: ParamUnit.ratio, step: 1),
      ParamSpec('op$i.detune', -100, 100, 0, unit: ParamUnit.cents, step: 1),
      ParamSpec('op$i.level', 0, 1, switch (i) {
        1 => 0.8,
        2 => 0.35,
        _ => 0,
      }, unit: ParamUnit.percent),
      ParamSpec('op$i.a', 0.001, 10, 0.002, unit: ParamUnit.seconds, exp: true),
      ParamSpec(
        'op$i.d',
        0.001,
        10,
        switch (i) {
          1 => 1.2,
          2 => 0.8,
          _ => 0.5,
        },
        unit: ParamUnit.seconds,
        exp: true,
      ),
      ParamSpec('op$i.s', 0, 1, switch (i) {
        1 => 0.4,
        2 => 0.3,
        _ => 0,
      }, unit: ParamUnit.percent),
      ParamSpec('op$i.r', 0.001, 10, i == 1 ? 0.4 : 0.3, unit: ParamUnit.seconds, exp: true),
      ParamSpec('op$i.vel', 0, 1, 0.5, unit: ParamUnit.percent),
    ],
  ])
    s.id: s,
};

/// One pad of the Kitbox drum machine.
@immutable
class KitPad {
  const KitPad({this.sampleId, this.tune = 0, this.decay = 1, this.level = 0.8, this.pan = 0, this.choke = 0});

  final String? sampleId;

  /// Semitones −24..24.
  final double tune;

  /// 0.02..1 of the sample.
  final double decay;
  final double level;
  final double pan;

  /// 0 = none, 1..8.
  final int choke;

  KitPad copyWith({
    String? sampleId,
    bool clearSample = false,
    double? tune,
    double? decay,
    double? level,
    double? pan,
    int? choke,
  }) => KitPad(
    sampleId: clearSample ? null : (sampleId ?? this.sampleId),
    tune: tune ?? this.tune,
    decay: decay ?? this.decay,
    level: level ?? this.level,
    pan: pan ?? this.pan,
    choke: choke ?? this.choke,
  );

  KitPadDto toDto() => KitPadDto(sampleId: sampleId, tune: tune, decay: decay, level: level, pan: pan, choke: choke);

  bool sameKnobs(KitPad o) =>
      tune == o.tune && decay == o.decay && level == o.level && pan == o.pan && choke == o.choke;

  Map<String, Object?> toJson() => {
    'sample': sampleId,
    'tune': tune,
    'decay': decay,
    'level': level,
    'pan': pan,
    'choke': choke,
  };

  static KitPad fromJson(Map<String, Object?> j) => KitPad(
    sampleId: j['sample'] as String?,
    tune: (j['tune'] as num?)?.toDouble() ?? 0,
    decay: (j['decay'] as num?)?.toDouble() ?? 1,
    level: (j['level'] as num?)?.toDouble() ?? 0.8,
    pan: (j['pan'] as num?)?.toDouble() ?? 0,
    choke: (j['choke'] as num?)?.toInt() ?? 0,
  );

  @override
  bool operator ==(Object other) => other is KitPad && other.sampleId == sampleId && sameKnobs(other);

  @override
  int get hashCode => Object.hash(sampleId, tune, decay, level, pan, choke);
}

const int kitPadCount = 16;

/// MIDI key of the first pad (C2).
const int kitBaseKey = 36;

/// The default Kitbox layout: the engine's own synthesized sounds.
const List<KitPad> defaultKitPads = [
  KitPad(sampleId: 'builtin:kick'),
  KitPad(sampleId: 'builtin:snare'),
  KitPad(sampleId: 'builtin:clap'),
  KitPad(sampleId: 'builtin:rim'),
  KitPad(sampleId: 'builtin:hat_closed', choke: 1),
  KitPad(sampleId: 'builtin:hat_open', choke: 1),
  KitPad(sampleId: 'builtin:shaker'),
  KitPad(sampleId: 'builtin:cowbell'),
  KitPad(sampleId: 'builtin:tom_low'),
  KitPad(sampleId: 'builtin:tom_mid'),
  KitPad(sampleId: 'builtin:tom_high'),
  KitPad(sampleId: 'builtin:crash'),
  KitPad(sampleId: 'builtin:kick_punch'),
  KitPad(sampleId: 'builtin:sub_bass', tune: -24),
  KitPad(sampleId: 'builtin:pluck'),
  KitPad(),
];

/// A channel's instrument. Synth patches are sparse maps over the
/// parameter specs (missing = default), which keeps JSON small and makes
/// every knob generic.
@immutable
class Instrument {
  const Instrument({
    this.kind = InstrumentKind.sampler,
    this.values = const {},
    this.pads = const [],
    this.fontPath,
    this.bank = 0,
    this.preset = 0,
    this.presetName = '',
    this.patchName = '',
    this.plugin,
  });

  const Instrument.sampler() : this();

  factory Instrument.trio([Map<String, double> values = const {}, String patchName = '']) =>
      Instrument(kind: InstrumentKind.trio, values: Map.unmodifiable(values), patchName: patchName);

  factory Instrument.orbit([Map<String, double> values = const {}, String patchName = '']) =>
      Instrument(kind: InstrumentKind.orbit, values: Map.unmodifiable(values), patchName: patchName);

  factory Instrument.kit([List<KitPad> pads = defaultKitPads]) =>
      Instrument(kind: InstrumentKind.kit, pads: List.unmodifiable(pads));

  factory Instrument.soundFont(String path, {int bank = 0, int preset = 0, String presetName = ''}) =>
      Instrument(kind: InstrumentKind.soundFont, fontPath: path, bank: bank, preset: preset, presetName: presetName);

  factory Instrument.plugin(PluginUse plugin) => Instrument(kind: InstrumentKind.plugin, plugin: plugin);

  final InstrumentKind kind;
  final Map<String, double> values;
  final List<KitPad> pads;
  final String? fontPath;
  final int bank;
  final int preset;
  final String presetName;

  /// Name of the factory preset the patch started from ('' = edited/init).
  final String patchName;

  /// The plugin that plays, for [InstrumentKind.plugin].
  final PluginUse? plugin;

  bool get isSynth => kind == InstrumentKind.trio || kind == InstrumentKind.orbit;

  /// Instruments that take note pitch (the piano roll's natural target).
  bool get isMelodic => kind != InstrumentKind.kit;

  Map<String, ParamSpec> get specs => kind == InstrumentKind.orbit ? orbitSpecs : trioSpecs;

  /// Engine id of the SoundFont.
  String? get fontId => fontPath == null ? null : 'sf2:$fontPath';

  double v(String id) => values[id] ?? specs[id]?.def ?? 0;
  int i(String id) => v(id).round();

  Instrument copyWith({
    Map<String, double>? values,
    List<KitPad>? pads,
    String? fontPath,
    int? bank,
    int? preset,
    String? presetName,
    String? patchName,
    PluginUse? plugin,
  }) => Instrument(
    kind: kind,
    values: values ?? this.values,
    pads: pads ?? this.pads,
    fontPath: fontPath ?? this.fontPath,
    bank: bank ?? this.bank,
    preset: preset ?? this.preset,
    presetName: presetName ?? this.presetName,
    patchName: patchName ?? this.patchName,
    plugin: plugin ?? this.plugin,
  );

  Instrument withValue(String id, double value) {
    final spec = specs[id];
    if (spec == null) return this;
    final x = spec.clamp(value);
    if (v(id) == x) return this;
    return copyWith(values: Map.unmodifiable({...values, id: x}), patchName: '');
  }

  Instrument withPad(int index, KitPad pad) {
    if (index < 0 || index >= pads.length || pads[index] == pad) return this;
    return copyWith(pads: List.unmodifiable([for (var k = 0; k < pads.length; k++) k == index ? pad : pads[k]]));
  }

  /// Everything that needs a full engine sync when it changes (as opposed
  /// to knob values, which take the fast path).
  bool sameStructure(Instrument o) {
    if (kind != o.kind || fontPath != o.fontPath || pads.length != o.pads.length) return false;
    if (plugin?.ref != o.plugin?.ref) return false;
    for (var k = 0; k < pads.length; k++) {
      if (pads[k].sampleId != o.pads[k].sampleId) return false;
    }
    return true;
  }

  EnvDto _env(String p) => EnvDto(attack: v('${p}A'), decay: v('${p}D'), sustain: v('${p}S'), release: v('${p}R'));

  TrioDto trioDto() => TrioDto(
    osc: [
      for (var o = 1; o <= 3; o++)
        OscDto(
          wave: i('o$o.wave'),
          octave: i('o$o.oct'),
          semi: i('o$o.semi'),
          fine: v('o$o.fine'),
          level: v('o$o.level'),
          pulseWidth: v('o$o.pw'),
        ),
    ],
    unison: i('unison'),
    detune: v('detune'),
    spread: v('spread'),
    filter: i('filter'),
    cutoff: v('cutoff'),
    resonance: v('res'),
    envAmount: v('envAmt'),
    keyTrack: v('keyTrack'),
    filterEnv: _env('f'),
    ampEnv: _env('a'),
    lfo: [
      for (var l = 1; l <= 2; l++)
        LfoDto(
          // The editor offers sine/saw/square/triangle/S&H; S&H is engine wave 5.
          wave: i('l$l.wave') == 4 ? 5 : i('l$l.wave'),
          rate: v('l$l.rate'),
          amount: v('l$l.amount'),
          target: i('l$l.target'),
        ),
    ],
    glide: v('glide'),
    gain: v('gain'),
  );

  OrbitDto orbitDto() => OrbitDto(
    algorithm: i('alg'),
    ops: [
      for (var k = 1; k <= 4; k++)
        OpDto(
          ratio: orbitRatios[i('op$k.ratio').clamp(0, orbitRatios.length - 1)],
          detune: v('op$k.detune'),
          level: v('op$k.level'),
          env: EnvDto(attack: v('op$k.a'), decay: v('op$k.d'), sustain: v('op$k.s'), release: v('op$k.r')),
          velocity: v('op$k.vel'),
        ),
    ],
    feedback: v('fb'),
    glide: v('glide'),
    gain: v('gain'),
  );

  InstrumentSync toSync() => InstrumentSync(
    kind: kind.code,
    trio: kind == InstrumentKind.trio ? trioDto() : null,
    orbit: kind == InstrumentKind.orbit ? orbitDto() : null,
    kit: kind == InstrumentKind.kit ? [for (final p in pads) p.toDto()] : null,
    sf2: kind == InstrumentKind.soundFont && fontId != null
        ? Sf2Dto(fontId: fontId!, bank: bank, preset: preset)
        : null,
    plugin: plugin?.ref.toDto(),
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (values.isNotEmpty) 'values': values,
    if (pads.isNotEmpty) 'pads': [for (final p in pads) p.toJson()],
    if (fontPath != null) 'font': fontPath,
    if (kind == InstrumentKind.soundFont) ...{'bank': bank, 'preset': preset, 'presetName': presetName},
    if (patchName.isNotEmpty) 'patch': patchName,
    if (plugin case final p?) 'plugin': p.toJson(),
  };

  static Instrument fromJson(Map<String, Object?>? j) {
    if (j == null) return const Instrument.sampler();
    final kind = InstrumentKind.values.asNameMap()[j['kind']] ?? InstrumentKind.sampler;
    if (kind == InstrumentKind.plugin) {
      final plugin = PluginUse.fromJson(j['plugin']);
      return plugin == null ? const Instrument.sampler() : Instrument.plugin(plugin);
    }
    final raw = (j['values'] as Map?)?.cast<String, Object?>() ?? const {};
    return Instrument(
      kind: kind,
      values: Map.unmodifiable({
        for (final e in raw.entries)
          if (e.value is num) e.key: (e.value! as num).toDouble(),
      }),
      pads: List.unmodifiable([
        for (final p in (j['pads'] as List? ?? const [])) KitPad.fromJson((p as Map).cast<String, Object?>()),
      ]),
      fontPath: j['font'] as String?,
      bank: (j['bank'] as num?)?.toInt() ?? 0,
      preset: (j['preset'] as num?)?.toInt() ?? 0,
      presetName: j['presetName'] as String? ?? '',
      patchName: j['patch'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Instrument &&
      other.kind == kind &&
      mapEquals(other.values, values) &&
      listEquals(other.pads, pads) &&
      other.fontPath == fontPath &&
      other.bank == bank &&
      other.preset == preset &&
      other.presetName == presetName &&
      other.patchName == patchName &&
      other.plugin == plugin;

  @override
  int get hashCode => Object.hash(
    kind,
    Object.hashAllUnordered(values.entries.map((e) => Object.hash(e.key, e.value))),
    Object.hashAll(pads),
    fontPath,
    bank,
    preset,
    presetName,
    patchName,
    plugin,
  );
}

/// A named factory patch.
@immutable
class SynthPreset {
  const SynthPreset(this.name, this.values);
  final String name;
  final Map<String, double> values;
}

/// Trio factory presets (our own sound design).
const List<SynthPreset> trioPresets = [
  SynthPreset('Init', {}),
  SynthPreset('Saw Lead', {
    'unison': 3, 'detune': 0.3, 'cutoff': 4500, 'res': 0.25, 'envAmt': 0.3, //
    'aA': 0.005, 'aD': 0.3, 'aS': 0.85, 'aR': 0.18, 'fD': 0.35, 'fS': 0.4,
  }),
  SynthPreset('Wide Stack', {
    'unison': 7, 'detune': 0.45, 'spread': 1, 'o2.oct': -1, 'o2.fine': 0, 'cutoff': 9000, 'res': 0.1, //
    'envAmt': 0.1, 'aA': 0.01, 'aS': 0.9, 'aR': 0.4, 'gain': 0.55,
  }),
  SynthPreset('Sub Bass', {
    'o1.wave': 0, 'o1.oct': -1, 'o1.level': 1, 'o2.wave': 2, 'o2.oct': -1, 'o2.fine': 0, 'o2.level': 0.25, //
    'cutoff': 900, 'res': 0.1, 'envAmt': 0.2, 'keyTrack': 0, 'aA': 0.003, 'aS': 1, 'aR': 0.08,
  }),
  SynthPreset('Acid Line', {
    'o1.oct': -1, 'o2.level': 0, 'cutoff': 380, 'res': 0.78, 'envAmt': 0.7, 'fA': 0.002, 'fD': 0.22, 'fS': 0, //
    'aA': 0.002, 'aD': 0.2, 'aS': 0.9, 'aR': 0.05, 'glide': 0.06, 'keyTrack': 0.5,
  }),
  SynthPreset('Soft Pad', {
    'o2.wave': 3, 'o2.oct': 1, 'o2.fine': 4, 'unison': 4, 'detune': 0.25, 'spread': 0.9, 'cutoff': 1800, 'res': 0.1, //
    'envAmt': 0.15, 'fA': 0.9, 'fD': 1.5, 'fS': 0.6, 'aA': 0.8, 'aD': 1, 'aS': 0.8, 'aR': 1.6,
    'l1.wave': 0, 'l1.rate': 0.3, 'l1.amount': 0.25, 'l1.target': 2, 'gain': 0.6,
  }),
  SynthPreset('Pluck', {
    'o1.wave': 2, 'o1.pw': 0.3, 'cutoff': 1200, 'res': 0.2, 'envAmt': 0.6, 'fA': 0.001, 'fD': 0.18, 'fS': 0, //
    'aA': 0.001, 'aD': 0.35, 'aS': 0, 'aR': 0.2,
  }),
  SynthPreset('Square Lead', {
    'o1.wave': 2, 'o2.wave': 2, 'o2.fine': 5, 'o2.level': 0.5, 'cutoff': 5200, 'res': 0.15, 'envAmt': 0.1, //
    'l1.wave': 0, 'l1.rate': 5.5, 'l1.amount': 0.02, 'l1.target': 1, 'aS': 0.9, 'aR': 0.15, 'glide': 0.04,
  }),
  SynthPreset('Brass', {
    'cutoff': 900, 'res': 0.15, 'envAmt': 0.5, 'fA': 0.06, 'fD': 0.5, 'fS': 0.45, 'aA': 0.03, 'aD': 0.4, //
    'aS': 0.85, 'aR': 0.2, 'unison': 2, 'detune': 0.15,
  }),
  SynthPreset('Noise Sweep', {
    'o1.level': 0, 'o2.level': 0, 'o3.wave': 4, 'o3.level': 0.8, 'o3.oct': 0, 'filter': 3, 'cutoff': 400, //
    'res': 0.6, 'envAmt': 0.8, 'fA': 1.2, 'fD': 2, 'fS': 0.2, 'aA': 0.4, 'aS': 1, 'aR': 1.2,
  }),
];

/// Orbit factory presets.
const List<SynthPreset> orbitPresets = [
  SynthPreset('Init', {}),
  SynthPreset('Electric Piano', {
    'alg': 3, 'op1.ratio': 1, 'op1.level': 0.8, 'op1.d': 1.8, 'op1.s': 0.15, 'op1.r': 0.5, //
    'op2.ratio': 1, 'op2.level': 0.32, 'op2.d': 1.0, 'op2.s': 0.1, 'op2.vel': 0.9,
    'op3.ratio': 1, 'op3.level': 0.45, 'op3.d': 1.5, 'op3.s': 0.1, 'op3.r': 0.5,
    'op4.ratio': 13, 'op4.level': 0.12, 'op4.d': 0.25, 'op4.s': 0, 'op4.vel': 1,
  }),
  SynthPreset('Bell', {
    'alg': 3, 'op1.level': 0.8, 'op1.d': 3.5, 'op1.s': 0, 'op1.r': 2.5, //
    'op2.ratio': 6, 'op2.level': 0.55, 'op2.d': 2.5, 'op2.s': 0, 'op2.r': 2,
    'op3.ratio': 1,
    'op3.level': 0.4,
    'op3.d': 2.5,
    'op3.s': 0,
    'op3.r': 2,
    'op4.ratio': 9,
    'op4.level': 0.3,
    'op4.d': 1.5,
  }),
  SynthPreset('FM Bass', {
    'alg': 0, 'op1.ratio': 0, 'op1.level': 0.9, 'op1.d': 0.6, 'op1.s': 0.7, 'op1.r': 0.08, //
    'op2.ratio': 0, 'op2.level': 0.6, 'op2.d': 0.25, 'op2.s': 0.2, 'op2.vel': 0.8,
    'op3.ratio': 3, 'op3.level': 0.25, 'op3.d': 0.15, 'fb': 0.25,
  }),
  SynthPreset('Drawbar Organ', {
    'alg': 7, 'op1.ratio': 0, 'op1.level': 0.7, 'op2.ratio': 1, 'op2.level': 0.8, 'op3.ratio': 3, 'op3.level': 0.5, //
    'op4.ratio': 5, 'op4.level': 0.35,
    'op1.a': 0.004,
    'op1.d': 0.1,
    'op1.s': 1,
    'op1.r': 0.06,
    'op1.vel': 0.2,
    'op2.a': 0.004,
    'op2.d': 0.1,
    'op2.s': 1,
    'op2.r': 0.06,
    'op2.vel': 0.2,
    'op3.a': 0.004,
    'op3.d': 0.1,
    'op3.s': 1,
    'op3.r': 0.06,
    'op3.vel': 0.2,
    'op4.a': 0.004,
    'op4.d': 0.1,
    'op4.s': 1,
    'op4.r': 0.06,
    'op4.vel': 0.2,
    'gain': 0.55,
  }),
  SynthPreset('Brass Section', {
    'alg': 0, 'op1.a': 0.05, 'op1.d': 0.6, 'op1.s': 0.8, 'op1.r': 0.2, //
    'op2.ratio': 1, 'op2.level': 0.5, 'op2.a': 0.08, 'op2.d': 0.6, 'op2.s': 0.6, 'fb': 0.45,
  }),
  SynthPreset('Glass Pad', {
    'alg': 4, 'op1.a': 0.8, 'op1.d': 2, 'op1.s': 0.8, 'op1.r': 1.8, 'op1.level': 0.6, //
    'op2.ratio': 3, 'op2.level': 0.4, 'op2.a': 0.9, 'op2.s': 0.7, 'op2.r': 1.8,
    'op3.ratio': 1, 'op3.level': 0.5, 'op3.detune': 6, 'op3.a': 0.7, 'op3.s': 0.8, 'op3.r': 1.8,
    'op4.ratio': 7, 'op4.level': 0.15, 'op4.a': 1.2, 'op4.s': 0.5, 'op4.r': 1.5,
  }),
];
