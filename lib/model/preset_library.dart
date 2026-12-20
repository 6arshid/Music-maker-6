import 'dart:math' as math;

import 'instrument.dart';

/// Preset families, shown as submenus.
enum PresetCategory { bass, lead, pad, keys, pluck, brass, strings, bells, organ, arp, percussion, fx }

/// A factory patch in the library with its family.
class LibraryPreset {
  const LibraryPreset(this.category, this.preset);
  final PresetCategory category;
  final SynthPreset preset;
  String get name => preset.name;
  Map<String, double> get values => preset.values;
}

typedef _Patch = Map<String, double>;
typedef _Mod = (String, _Patch Function(_Patch p, double Function(String) get));

/// Orbit carrier mask per algorithm (bit j = operator j+1), as in the engine.
const List<int> orbitCarriers = [0x1, 0x1, 0x1, 0x5, 0x7, 0x7, 0xD, 0xF];

double _clamp(Map<String, ParamSpec> specs, String id, double v) => specs[id]?.clamp(v) ?? v;

_Patch _apply(Map<String, ParamSpec> specs, _Patch base, _Mod mod) {
  double get(String id) => base[id] ?? specs[id]?.def ?? 0;
  final changes = mod.$2(base, get);
  return {...base, for (final e in changes.entries) e.key: _clamp(specs, e.key, e.value)};
}

// ---------------------------------------------------------------- Trio ----

_Mod _t(String n, _Patch Function(double Function(String) g) f) => (n, (_, g) => f(g));

final _Mod _trioDark = _t('Dark', (g) => {'cutoff': g('cutoff') * 0.45, 'envAmt': g('envAmt') * 0.7});
final _Mod _trioBright = _t('Bright', (g) => {'cutoff': g('cutoff') * 2.2, 'res': g('res') * 0.8});
final _Mod _trioWide = _t(
  'Wide',
  (g) => {'unison': math.max(5, g('unison')), 'detune': g('detune') + 0.15, 'spread': 1},
);
final _Mod _trioReso = _t('Resonant', (g) => {'res': math.min(0.82, g('res') + 0.35), 'envAmt': g('envAmt') + 0.15});
final _Mod _trioSoft = _t(
  'Soft',
  (g) => {'aA': g('aA') * 3 + 0.03, 'envAmt': g('envAmt') * 0.5, 'gain': g('gain') * 0.9},
);
final _Mod _trioPunch = _t(
  'Punchy',
  (g) => {'aA': 0.001, 'fA': 0.001, 'fD': g('fD') * 0.55, 'envAmt': g('envAmt') + 0.3},
);
final _Mod _trioLong = _t('Long', (g) => {'aR': g('aR') * 2.5 + 0.1, 'aD': g('aD') * 1.6, 'fR': g('fR') * 2});
final _Mod _trioShort = _t('Short', (g) => {'aD': g('aD') * 0.5, 'aS': g('aS') * 0.4, 'aR': g('aR') * 0.5});
final _Mod _trioVibrato = _t('Vibrato', (_) => {'l2.wave': 0, 'l2.rate': 5.4, 'l2.amount': 0.03, 'l2.target': 1});
final _Mod _trioWobble = _t(
  'Wobble',
  (g) => {'l2.wave': 0, 'l2.rate': 2, 'l2.amount': 0.55, 'l2.target': 2, 'res': math.max(g('res'), 0.45)},
);
final _Mod _trioMotion = _t('Motion', (_) => {'l2.wave': 3, 'l2.rate': 0.18, 'l2.amount': 0.4, 'l2.target': 2});
final _Mod _trioPan = _t('Drift', (_) => {'l2.wave': 0, 'l2.rate': 0.35, 'l2.amount': 0.5, 'l2.target': 4});
final _Mod _trioOctUp = _t('Octave', (g) => {'o2.oct': g('o2.oct') + 1, 'o2.level': math.max(0.4, g('o2.level'))});
final _Mod _trioSub = _t('Sub', (g) => {'o3.wave': 0, 'o3.oct': g('o1.oct') - 1, 'o3.level': 0.7});
final _Mod _trioGlide = _t('Glide', (_) => {'glide': 0.09});
final _Mod _trioPulse = _t('Pulse', (_) => {'o1.wave': 2, 'o1.pw': 0.22, 'o2.wave': 2, 'o2.pw': 0.7});
final _Mod _trioHollow = _t('Hollow', (_) => {'o1.wave': 3, 'o2.wave': 2, 'o2.pw': 0.12});
final _Mod _trioGrit = _t('Gritty', (g) => {'o3.wave': 4, 'o3.level': 0.12, 'res': g('res') + 0.1});
final _Mod _trioSlow = _t('Swell', (g) => {'aA': g('aA') + 0.9, 'fA': g('fA') + 1.2});
final _Mod _trioBand = _t('Thin', (_) => {'filter': 3, 'res': 0.3});
final _Mod _trioHp = _t('Airy', (g) => {'filter': 2, 'cutoff': math.min(600, g('cutoff') * 0.2), 'res': 0.1});

const _trioBases = <(PresetCategory, String, _Patch)>[
  (
    PresetCategory.bass,
    'Round Bass',
    {
      'o1.wave': 3, 'o1.oct': -1, 'o2.wave': 1, 'o2.oct': -1, 'o2.fine': 0, 'o2.level': 0.3, //
      'cutoff': 700, 'res': 0.15, 'envAmt': 0.35, 'fD': 0.25, 'fS': 0.2, 'keyTrack': 0.2,
      'aA': 0.002, 'aD': 0.4, 'aS': 0.9, 'aR': 0.08,
    },
  ),
  (
    PresetCategory.bass,
    'Saw Bass',
    {
      'o1.oct': -1, 'o2.oct': -1, 'o2.fine': 6, 'cutoff': 1100, 'res': 0.25, 'envAmt': 0.45, 'fD': 0.2, //
      'fS': 0.25, 'aA': 0.002, 'aS': 0.95, 'aR': 0.07, 'keyTrack': 0.3,
    },
  ),
  (
    PresetCategory.bass,
    'Pulse Bass',
    {
      'o1.wave': 2, 'o1.pw': 0.3, 'o1.oct': -1, 'o2.wave': 0, 'o2.oct': -2, 'o2.fine': 0, 'o2.level': 0.6, //
      'cutoff': 1500, 'res': 0.2, 'envAmt': 0.3, 'fD': 0.3, 'fS': 0.3, 'aA': 0.002, 'aS': 0.9, 'aR': 0.06,
    },
  ),
  (
    PresetCategory.bass,
    'Reese',
    {
      'o1.oct': -1, 'o2.oct': -1, 'o2.fine': 18, 'o2.level': 0.8, 'unison': 3, 'detune': 0.35, 'spread': 0.4, //
      'cutoff': 1300, 'res': 0.2, 'envAmt': 0.05, 'aA': 0.01, 'aS': 1, 'aR': 0.15,
      'l1.wave': 3, 'l1.rate': 0.25, 'l1.amount': 0.2, 'l1.target': 2,
    },
  ),
  (
    PresetCategory.lead,
    'Bright Lead',
    {
      'o2.fine': 9, 'unison': 2, 'detune': 0.2, 'cutoff': 6000, 'res': 0.2, 'envAmt': 0.2, 'fD': 0.4, //
      'fS': 0.6, 'aA': 0.004, 'aS': 0.9, 'aR': 0.2,
    },
  ),
  (
    PresetCategory.lead,
    'Mono Lead',
    {
      'o1.wave': 2, 'o1.pw': 0.4, 'o2.oct': 1, 'o2.level': 0.3, 'cutoff': 3000, 'res': 0.35, 'envAmt': 0.35, //
      'fD': 0.3, 'fS': 0.5, 'aA': 0.003, 'aS': 0.95, 'aR': 0.12, 'glide': 0.05,
    },
  ),
  (
    PresetCategory.lead,
    'Whistle',
    {
      'o1.wave': 0, 'o1.oct': 1, 'o2.wave': 3, 'o2.oct': 1, 'o2.fine': 3, 'o2.level': 0.3, 'cutoff': 8000, //
      'envAmt': 0, 'aA': 0.06, 'aS': 1, 'aR': 0.25, 'l1.wave': 0, 'l1.rate': 5.8, 'l1.amount': 0.025, 'l1.target': 1,
    },
  ),
  (
    PresetCategory.pad,
    'Warm Pad',
    {
      'o2.fine': 5, 'unison': 4, 'detune': 0.3, 'spread': 0.9, 'cutoff': 1400, 'res': 0.1, 'envAmt': 0.2, //
      'fA': 1, 'fD': 2, 'fS': 0.5, 'aA': 1.1, 'aD': 1, 'aS': 0.85, 'aR': 2, 'gain': 0.55,
    },
  ),
  (
    PresetCategory.pad,
    'Choir Pad',
    {
      'o1.wave': 3, 'o2.wave': 1, 'o2.fine': 6, 'o2.level': 0.4, 'unison': 5, 'detune': 0.22, 'spread': 1, //
      'filter': 3, 'cutoff': 1100, 'res': 0.35, 'envAmt': 0.05, 'aA': 1.4, 'aS': 0.9, 'aR': 2.2, 'gain': 0.6,
      'l1.wave': 0, 'l1.rate': 0.2, 'l1.amount': 0.2, 'l1.target': 2,
    },
  ),
  (
    PresetCategory.pad,
    'Dust Pad',
    {
      'o1.wave': 3, 'o2.wave': 3, 'o2.oct': 1, 'o2.fine': 7, 'o3.wave': 4, 'o3.oct': 0, 'o3.level': 0.08, //
      'unison': 3, 'detune': 0.2, 'spread': 0.8, 'cutoff': 2400, 'res': 0.1, 'envAmt': 0, 'aA': 1.8, 'aS': 0.8,
      'aR': 2.5, 'gain': 0.6,
    },
  ),
  (
    PresetCategory.strings,
    'String Ensemble',
    {
      'o2.fine': 8, 'unison': 6, 'detune': 0.28, 'spread': 1, 'cutoff': 3200, 'res': 0.05, 'envAmt': 0.1, //
      'aA': 0.35, 'aD': 0.6, 'aS': 0.9, 'aR': 0.8, 'l1.wave': 0, 'l1.rate': 4.8, 'l1.amount': 0.012,
      'l1.target': 1, 'gain': 0.55,
    },
  ),
  (
    PresetCategory.strings,
    'Solo Strings',
    {
      'o2.fine': 4, 'o2.level': 0.4, 'cutoff': 2600, 'res': 0.2, 'envAmt': 0.15, 'fA': 0.2, 'fD': 0.8, //
      'fS': 0.6, 'aA': 0.12, 'aS': 0.95, 'aR': 0.35, 'l1.wave': 0, 'l1.rate': 5.2, 'l1.amount': 0.02, 'l1.target': 1,
    },
  ),
  (
    PresetCategory.brass,
    'Synth Brass',
    {
      'o2.fine': 6, 'unison': 3, 'detune': 0.18, 'cutoff': 1100, 'res': 0.15, 'envAmt': 0.55, 'fA': 0.07, //
      'fD': 0.45, 'fS': 0.4, 'aA': 0.04, 'aD': 0.4, 'aS': 0.85, 'aR': 0.25,
    },
  ),
  (
    PresetCategory.brass,
    'Stab',
    {
      'o2.oct': 1, 'o2.level': 0.5, 'unison': 4, 'detune': 0.25, 'spread': 0.8, 'cutoff': 2200, 'res': 0.2, //
      'envAmt': 0.5, 'fA': 0.001, 'fD': 0.2, 'fS': 0.1, 'aA': 0.002, 'aD': 0.25, 'aS': 0, 'aR': 0.15,
    },
  ),
  (
    PresetCategory.pluck,
    'Soft Pluck',
    {
      'o1.wave': 3, 'o2.wave': 1, 'o2.level': 0.35, 'cutoff': 900, 'res': 0.15, 'envAmt': 0.5, 'fA': 0.001, //
      'fD': 0.25, 'fS': 0, 'aA': 0.001, 'aD': 0.5, 'aS': 0, 'aR': 0.3,
    },
  ),
  (
    PresetCategory.pluck,
    'Glass Pluck',
    {
      'o1.wave': 2, 'o1.pw': 0.15, 'o2.oct': 1, 'o2.wave': 0, 'o2.level': 0.4, 'cutoff': 2600, 'res': 0.35, //
      'envAmt': 0.55, 'fA': 0.001, 'fD': 0.12, 'fS': 0, 'aA': 0.001, 'aD': 0.4, 'aS': 0, 'aR': 0.35,
    },
  ),
  (
    PresetCategory.keys,
    'Poly Keys',
    {
      'o2.wave': 2, 'o2.fine': 4, 'o2.level': 0.4, 'cutoff': 2000, 'res': 0.15, 'envAmt': 0.35, 'fD': 0.6, //
      'fS': 0.3, 'aA': 0.003, 'aD': 1.2, 'aS': 0.4, 'aR': 0.4,
    },
  ),
  (
    PresetCategory.arp,
    'Arp Saw',
    {
      'o2.oct': 1, 'o2.level': 0.3, 'cutoff': 1800, 'res': 0.3, 'envAmt': 0.5, 'fA': 0.001, 'fD': 0.15, //
      'fS': 0.1, 'aA': 0.001, 'aD': 0.2, 'aS': 0.2, 'aR': 0.1,
    },
  ),
  (
    PresetCategory.arp,
    'Arp Square',
    {
      'o1.wave': 2, 'o2.wave': 2, 'o2.oct': -1, 'o2.level': 0.4, 'cutoff': 2400, 'res': 0.25, 'envAmt': 0.4, //
      'fA': 0.001, 'fD': 0.1, 'fS': 0.05, 'aA': 0.001, 'aD': 0.15, 'aS': 0.1, 'aR': 0.08,
    },
  ),
  (
    PresetCategory.fx,
    'Riser',
    {
      'o1.level': 0.4, 'o2.level': 0, 'o3.wave': 4, 'o3.oct': 0, 'o3.level': 0.6, 'filter': 3, 'cutoff': 200, //
      'res': 0.55, 'envAmt': 1, 'fA': 4, 'fD': 1, 'fS': 1, 'aA': 3, 'aS': 1, 'aR': 0.6,
      'l1.wave': 0, 'l1.rate': 0.5, 'l1.amount': 0.15, 'l1.target': 1,
    },
  ),
  (
    PresetCategory.fx,
    'Wind',
    {
      'o1.level': 0, 'o2.level': 0, 'o3.wave': 4, 'o3.oct': 0, 'o3.level': 0.8, 'filter': 3, 'cutoff': 900, //
      'res': 0.65, 'envAmt': 0, 'aA': 1.2, 'aS': 1, 'aR': 2, 'l1.wave': 3, 'l1.rate': 0.15, 'l1.amount': 0.6,
      'l1.target': 2,
    },
  ),
  (
    PresetCategory.percussion,
    'Noise Hat',
    {
      'o1.level': 0, 'o2.level': 0, 'o3.wave': 4, 'o3.oct': 0, 'o3.level': 0.9, 'filter': 2, 'cutoff': 7000, //
      'res': 0.2, 'envAmt': 0, 'aA': 0.001, 'aD': 0.06, 'aS': 0, 'aR': 0.05, 'keyTrack': 0,
    },
  ),
  (
    PresetCategory.percussion,
    'Synth Kick',
    {
      'o1.wave': 0, 'o1.oct': -2, 'o1.level': 1, 'o2.level': 0, 'cutoff': 20000, 'envAmt': 0, //
      'aA': 0.001, 'aD': 0.35, 'aS': 0, 'aR': 0.1, 'l1.wave': 1, 'l1.rate': 3, 'l1.amount': 0.4, 'l1.target': 1,
      'keyTrack': 0,
    },
  ),
];

List<_Mod> _trioModsFor(PresetCategory c) => switch (c) {
  PresetCategory.bass => [_trioDark, _trioReso, _trioPunch, _trioSub, _trioGlide, _trioWobble, _trioGrit],
  PresetCategory.lead => [_trioWide, _trioVibrato, _trioGlide, _trioPulse, _trioReso, _trioOctUp, _trioGrit],
  PresetCategory.pad => [_trioDark, _trioBright, _trioMotion, _trioPan, _trioSlow, _trioOctUp, _trioHp],
  PresetCategory.strings => [_trioDark, _trioBright, _trioSlow, _trioWide, _trioShort, _trioOctUp],
  PresetCategory.brass => [_trioDark, _trioBright, _trioWide, _trioSoft, _trioPunch, _trioVibrato],
  PresetCategory.pluck => [_trioDark, _trioBright, _trioLong, _trioWide, _trioReso, _trioHollow, _trioPan],
  PresetCategory.keys => [_trioDark, _trioBright, _trioSoft, _trioLong, _trioHollow, _trioPan, _trioWide],
  PresetCategory.arp => [_trioDark, _trioReso, _trioLong, _trioWide, _trioPulse, _trioPan],
  PresetCategory.fx => [_trioDark, _trioBright, _trioLong, _trioBand, _trioPan],
  PresetCategory.percussion => [_trioDark, _trioBright, _trioShort, _trioLong],
  _ => const [],
};

// --------------------------------------------------------------- Orbit ----

_Patch _ops(
  double Function(String) g,
  bool Function(int op) pick,
  _Patch Function(int op, double Function(String) g) f,
) => {
  for (var o = 1; o <= 4; o++)
    if (pick(o)) ...f(o, g),
};

bool _isCarrier(double Function(String) g, int op) =>
    orbitCarriers[g('alg').round().clamp(0, 7)] & (1 << (op - 1)) != 0;

final _Mod _orbBright = _t(
  'Bright',
  (g) => _ops(g, (o) => !_isCarrier(g, o), (o, g) => {'op$o.level': g('op$o.level') * 1.45 + 0.05}),
);
final _Mod _orbMellow = _t(
  'Mellow',
  (g) => _ops(g, (o) => !_isCarrier(g, o), (o, g) => {'op$o.level': g('op$o.level') * 0.5}),
);
final _Mod _orbLong = _t(
  'Long',
  (g) => _ops(g, (_) => true, (o, g) => {'op$o.d': g('op$o.d') * 1.8, 'op$o.r': g('op$o.r') * 2.2 + 0.1}),
);
final _Mod _orbShort = _t(
  'Short',
  (g) => _ops(
    g,
    (_) => true,
    (o, g) => {'op$o.d': g('op$o.d') * 0.45, 'op$o.s': g('op$o.s') * 0.3, 'op$o.r': g('op$o.r') * 0.5},
  ),
);
final _Mod _orbSoft = _t(
  'Soft',
  (g) => {
    ..._ops(g, (_) => true, (o, g) => {'op$o.a': g('op$o.a') * 3 + 0.03, 'op$o.vel': math.min(1, g('op$o.vel') + 0.2)}),
    'gain': g('gain') * 0.9,
  },
);
final _Mod _orbDetune = _t('Detuned', (_) => {'op1.detune': -5, 'op3.detune': 6});
final _Mod _orbGrit = _t('Grit', (g) => {'fb': math.min(0.85, g('fb') + 0.3)});
final _Mod _orbMetal = _t(
  'Metallic',
  (g) => {'op4.ratio': 9, 'op4.level': math.max(0.3, g('op4.level')), 'op4.d': math.max(0.4, g('op4.d'))},
);
final _Mod _orbHard = _t('Hard', (g) => _ops(g, (o) => !_isCarrier(g, o), (o, g) => {'op$o.vel': 1}));
final _Mod _orbGlide = _t('Glide', (_) => {'glide': 0.08});
final _Mod _orbSwell = _t('Swell', (g) => _ops(g, (_) => true, (o, g) => {'op$o.a': g('op$o.a') + 0.8}));
final _Mod _orbOct = _t('Octave', (g) => {'op3.ratio': 3, 'op3.level': math.max(0.35, g('op3.level'))});

_Patch _env(int op, double a, double d, double s, double r, [double level = -1, double vel = -1]) => {
  'op$op.a': a,
  'op$op.d': d,
  'op$op.s': s,
  'op$op.r': r,
  if (level >= 0) 'op$op.level': level,
  if (vel >= 0) 'op$op.vel': vel,
};

final _orbitBases = <(PresetCategory, String, _Patch)>[
  (
    PresetCategory.keys,
    'Tine Piano',
    {
      'alg': 3, ..._env(1, 0.002, 2.2, 0.1, 0.6, 0.8), 'op2.ratio': 1, ..._env(2, 0.002, 0.9, 0.05, 0.4, 0.4, 1), //
      'op3.ratio': 1, ..._env(3, 0.002, 1.8, 0.1, 0.6, 0.5), 'op4.ratio': 14, ..._env(4, 0.001, 0.12, 0, 0.1, 0.15, 1),
    },
  ),
  (
    PresetCategory.keys,
    'Clav',
    {
      'alg': 0, 'op1.ratio': 1, ..._env(1, 0.001, 0.5, 0, 0.08, 0.8), 'op2.ratio': 3, //
      ..._env(2, 0.001, 0.3, 0.1, 0.08, 0.5, 0.9), 'op3.ratio': 5, ..._env(3, 0.001, 0.15, 0, 0.05, 0.2), 'fb': 0.2,
    },
  ),
  (
    PresetCategory.keys,
    'Mallet Keys',
    {
      'alg': 3, 'op1.ratio': 1, ..._env(1, 0.001, 1.1, 0, 0.6, 0.8), 'op2.ratio': 7, //
      ..._env(2, 0.001, 0.3, 0, 0.2, 0.35, 0.9), 'op3.ratio': 3, ..._env(3, 0.001, 0.6, 0, 0.4, 0.35),
      'op4.ratio': 1, ..._env(4, 0.001, 0.2, 0, 0.1, 0.25),
    },
  ),
  (
    PresetCategory.bells,
    'Tubular',
    {
      'alg': 3, ..._env(1, 0.001, 4, 0, 3, 0.8), 'op2.ratio': 6, ..._env(2, 0.001, 2.5, 0, 2, 0.5), //
      'op3.ratio': 4, ..._env(3, 0.001, 3, 0, 2.5, 0.4), 'op4.ratio': 10, ..._env(4, 0.001, 1.2, 0, 1, 0.3),
    },
  ),
  (
    PresetCategory.bells,
    'Music Box',
    {
      'alg': 3, 'op1.ratio': 3, ..._env(1, 0.001, 1.5, 0, 1.2, 0.7), 'op2.ratio': 13, //
      ..._env(2, 0.001, 0.4, 0, 0.3, 0.3, 1), 'op3.ratio': 7, ..._env(3, 0.001, 1.2, 0, 1, 0.3),
      'op4.ratio': 15, ..._env(4, 0.001, 0.2, 0, 0.2, 0.2),
    },
  ),
  (
    PresetCategory.bells,
    'Glock',
    {
      'alg': 6, 'op1.ratio': 3, ..._env(1, 0.001, 1.8, 0, 1.5, 0.7), 'op2.ratio': 11, //
      ..._env(2, 0.001, 0.3, 0, 0.2, 0.35, 1), 'op3.ratio': 7, ..._env(3, 0.001, 0.8, 0, 0.6, 0.25),
      'op4.ratio': 13, ..._env(4, 0.001, 0.5, 0, 0.4, 0.12),
    },
  ),
  (
    PresetCategory.bass,
    'Deep FM Bass',
    {
      'alg': 0, 'op1.ratio': 0, ..._env(1, 0.002, 0.8, 0.8, 0.08, 0.95), 'op2.ratio': 1, //
      ..._env(2, 0.002, 0.3, 0.25, 0.08, 0.45, 0.8), 'op3.ratio': 1, ..._env(3, 0.001, 0.1, 0, 0.05, 0.2),
    },
  ),
  (
    PresetCategory.bass,
    'Slap FM',
    {
      'alg': 1, 'op1.ratio': 1, ..._env(1, 0.001, 0.6, 0.5, 0.06, 0.9), 'op2.ratio': 1, //
      ..._env(2, 0.001, 0.15, 0.1, 0.05, 0.6, 1), 'op3.ratio': 3, ..._env(3, 0.001, 0.08, 0, 0.05, 0.4, 1),
      'op4.ratio': 5, ..._env(4, 0.001, 0.05, 0, 0.05, 0.25),
    },
  ),
  (
    PresetCategory.organ,
    'Jazz Organ',
    {
      'alg': 7, 'op1.ratio': 0, 'op2.ratio': 1, 'op3.ratio': 3, 'op4.ratio': 7, //
      for (var o = 1; o <= 4; o++) ..._env(o, 0.003, 0.1, 1, 0.05, const [0.7, 0.8, 0.45, 0.2][o - 1], 0.1),
      'gain': 0.55,
    },
  ),
  (
    PresetCategory.organ,
    'Full Organ',
    {
      'alg': 7, 'op1.ratio': 0, 'op2.ratio': 1, 'op3.ratio': 3, 'op4.ratio': 5, //
      for (var o = 1; o <= 4; o++) ..._env(o, 0.004, 0.1, 1, 0.08, const [0.7, 0.75, 0.6, 0.5][o - 1], 0.1),
      'gain': 0.5,
    },
  ),
  (
    PresetCategory.organ,
    'Reed Organ',
    {
      'alg': 4, 'op4.ratio': 1, ..._env(4, 0.02, 0.2, 1, 0.1, 0.35), //
      for (var o = 1; o <= 3; o++) ..._env(o, 0.02, 0.2, 1, 0.1, 0.6, 0.1),
      'op2.ratio': 3, 'op3.ratio': 5, 'gain': 0.55,
    },
  ),
  (
    PresetCategory.brass,
    'FM Horns',
    {
      'alg': 0, ..._env(1, 0.05, 0.6, 0.85, 0.2, 0.85), 'op2.ratio': 1, ..._env(2, 0.08, 0.5, 0.6, 0.2, 0.5), //
      'fb': 0.4,
    },
  ),
  (
    PresetCategory.lead,
    'FM Lead',
    {
      'alg': 2, ..._env(1, 0.005, 0.5, 0.9, 0.15, 0.85), 'op2.ratio': 3, ..._env(2, 0.005, 0.4, 0.5, 0.15, 0.3), //
      'op3.ratio': 1, ..._env(3, 0.005, 0.4, 0.7, 0.15, 0.35), 'fb': 0.25,
    },
  ),
  (
    PresetCategory.pad,
    'Crystal Pad',
    {
      'alg': 5, ..._env(1, 0.9, 2, 0.8, 2, 0.6), 'op2.ratio': 3, 'op2.detune': 5, ..._env(2, 1, 2, 0.8, 2, 0.4), //
      'op3.ratio': 1, ..._env(3, 0.8, 2, 0.8, 2, 0.5), 'op4.ratio': 7, ..._env(4, 1.2, 2, 0.6, 2, 0.2), 'gain': 0.55,
    },
  ),
  (
    PresetCategory.pluck,
    'Kalimba',
    {
      'alg': 3, 'op1.ratio': 1, ..._env(1, 0.001, 0.9, 0, 0.5, 0.8), 'op2.ratio': 6, //
      ..._env(2, 0.001, 0.08, 0, 0.05, 0.4, 1), 'op3.ratio': 7, ..._env(3, 0.001, 0.4, 0, 0.3, 0.2),
      'op4.ratio': 1, ..._env(4, 0.001, 0.1, 0, 0.1, 0.2),
    },
  ),
  (
    PresetCategory.pluck,
    'FM Harp',
    {
      'alg': 0, 'op1.ratio': 1, ..._env(1, 0.001, 1.6, 0, 1, 0.8), 'op2.ratio': 3, //
      ..._env(2, 0.001, 0.4, 0, 0.3, 0.25, 0.8),
    },
  ),
  (
    PresetCategory.strings,
    'FM Strings',
    {
      'alg': 4, 'op4.ratio': 1, ..._env(4, 0.3, 1, 0.6, 0.8, 0.25), //
      for (var o = 1; o <= 3; o++) ..._env(o, 0.3, 1, 0.9, 0.8, 0.5),
      'op1.detune': -6, 'op2.detune': 6, 'op3.ratio': 3, 'op3.level': 0.2, 'gain': 0.55,
    },
  ),
  (
    PresetCategory.percussion,
    'FM Tom',
    {
      'alg': 0, 'op1.ratio': 0, ..._env(1, 0.001, 0.4, 0, 0.2, 0.9), 'op2.ratio': 1, //
      ..._env(2, 0.001, 0.05, 0, 0.05, 0.5, 1),
    },
  ),
  (
    PresetCategory.percussion,
    'Metal Hit',
    {
      'alg': 0, 'op1.ratio': 2, ..._env(1, 0.001, 0.5, 0, 0.3, 0.8), 'op2.ratio': 12, //
      ..._env(2, 0.001, 0.3, 0, 0.2, 0.6, 1), 'op3.ratio': 9, ..._env(3, 0.001, 0.3, 0, 0.2, 0.5), 'fb': 0.6,
    },
  ),
  (
    PresetCategory.fx,
    'Laser',
    {
      'alg': 0, ..._env(1, 0.001, 0.4, 0, 0.3, 0.8), 'op2.ratio': 7, ..._env(2, 0.001, 0.25, 0, 0.2, 0.9, 1), //
      'fb': 0.7, 'glide': 0.3,
    },
  ),
  (
    PresetCategory.fx,
    'Alarm Bell',
    {
      'alg': 6, 'op1.ratio': 5, ..._env(1, 0.001, 2, 0.2, 1, 0.6), 'op2.ratio': 17, //
      ..._env(2, 0.001, 1, 0.3, 1, 0.5), 'op3.ratio': 11, ..._env(3, 0.001, 1.5, 0.2, 1, 0.3),
      'op4.ratio': 15, ..._env(4, 0.001, 1.5, 0.2, 1, 0.2),
    },
  ),
];

List<_Mod> _orbitModsFor(PresetCategory c) => switch (c) {
  PresetCategory.keys => [_orbBright, _orbMellow, _orbLong, _orbSoft, _orbDetune, _orbHard, _orbOct],
  PresetCategory.bells => [_orbBright, _orbMellow, _orbLong, _orbShort, _orbDetune, _orbMetal],
  PresetCategory.bass => [_orbBright, _orbMellow, _orbGrit, _orbShort, _orbGlide, _orbHard],
  PresetCategory.organ => [_orbBright, _orbMellow, _orbDetune, _orbGrit, _orbSwell],
  PresetCategory.brass => [_orbBright, _orbMellow, _orbSoft, _orbDetune, _orbGrit, _orbShort],
  PresetCategory.lead => [_orbBright, _orbMellow, _orbGrit, _orbGlide, _orbDetune, _orbOct],
  PresetCategory.pad => [_orbBright, _orbMellow, _orbDetune, _orbLong, _orbMetal, _orbOct],
  PresetCategory.pluck => [_orbBright, _orbMellow, _orbLong, _orbDetune, _orbMetal, _orbOct],
  PresetCategory.strings => [_orbBright, _orbMellow, _orbSwell, _orbShort, _orbDetune],
  PresetCategory.percussion => [_orbBright, _orbMellow, _orbShort, _orbLong, _orbGrit, _orbMetal],
  PresetCategory.fx => [_orbBright, _orbMellow, _orbLong, _orbGrit],
  _ => const [],
};

// -------------------------------------------------------------- library ---

List<LibraryPreset> _build(
  Map<String, ParamSpec> specs,
  List<SynthPreset> classics,
  PresetCategory Function(String name) classicCategory,
  List<(PresetCategory, String, _Patch)> bases,
  List<_Mod> Function(PresetCategory) mods,
) {
  final out = <LibraryPreset>[
    for (final p in classics)
      if (p.name != 'Init') LibraryPreset(classicCategory(p.name), p),
  ];
  final names = {for (final p in out) p.name};
  for (final (cat, name, patch) in bases) {
    final base = {for (final e in patch.entries) e.key: _clamp(specs, e.key, e.value)};
    out.add(LibraryPreset(cat, SynthPreset(name, Map.unmodifiable(base))));
    names.add(name);
    for (final m in mods(cat)) {
      final n = '$name ${m.$1}';
      final v = _apply(specs, base, m);
      // A variation that changes nothing audible (already at that setting) is left out.
      bool same(String k) => (v[k] ?? specs[k]?.def) == (base[k] ?? specs[k]?.def);
      if (v.keys.every(same) || !names.add(n)) continue;
      out.add(LibraryPreset(cat, SynthPreset(n, Map.unmodifiable(v))));
    }
  }
  return List.unmodifiable(out);
}

PresetCategory _trioClassic(String n) => switch (n) {
  'Sub Bass' || 'Acid Line' => PresetCategory.bass,
  'Soft Pad' || 'Wide Stack' => PresetCategory.pad,
  'Pluck' => PresetCategory.pluck,
  'Brass' => PresetCategory.brass,
  'Noise Sweep' => PresetCategory.fx,
  _ => PresetCategory.lead,
};

PresetCategory _orbitClassic(String n) => switch (n) {
  'Electric Piano' => PresetCategory.keys,
  'Bell' => PresetCategory.bells,
  'FM Bass' => PresetCategory.bass,
  'Drawbar Organ' => PresetCategory.organ,
  'Brass Section' => PresetCategory.brass,
  _ => PresetCategory.pad,
};

/// Every Trio factory patch: the classics first, then the library.
final List<LibraryPreset> trioLibrary = _build(trioSpecs, trioPresets, _trioClassic, _trioBases, _trioModsFor);

/// Every Orbit factory patch.
final List<LibraryPreset> orbitLibrary = _build(orbitSpecs, orbitPresets, _orbitClassic, _orbitBases, _orbitModsFor);

/// Library patches of one family, in library order.
Map<PresetCategory, List<LibraryPreset>> byCategory(List<LibraryPreset> lib) {
  final out = <PresetCategory, List<LibraryPreset>>{};
  for (final p in lib) {
    (out[p.category] ??= []).add(p);
  }
  return {
    for (final c in PresetCategory.values)
      if (out[c] != null) c: out[c]!,
  };
}

/// Finds a factory patch by name in either library.
SynthPreset? findLibraryPreset(String name, {required bool orbit}) {
  final n = name.toLowerCase();
  // The blank patch is a factory preset only.
  for (final p in orbit ? orbitPresets : trioPresets) {
    if (p.name.toLowerCase() == n) return p;
  }
  for (final p in orbit ? orbitLibrary : trioLibrary) {
    if (p.name.toLowerCase() == n) return p.preset;
  }
  return null;
}
