import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/units.dart';
import '../engine/engine_api.dart';
import 'fx_specs.g.dart';
import 'plugin.dart';

export 'fx_specs.g.dart';
export 'plugin.dart';

/// Effect slots per mixer insert.
const int fxSlotCount = 10;

/// The effect kind whose product name is [name], or null.
FxKindSpec? fxKindByName(String? name) {
  for (final k in fxKindSpecs) {
    if (k.name == name) return k;
  }
  return null;
}

/// Value ↔ knob-position mapping and clamping, shared by every effect
/// control. Values are in the engine's real units.
extension FxParamMath on FxParamSpec {
  bool get stepped => kind != FxParamKind.continuous;

  /// Clamped to the range; stepped kinds snap to whole numbers (the engine
  /// does the same).
  double clamp(double v) {
    if (!v.isFinite) return def;
    final c = v.clamp(min, max).toDouble();
    return stepped ? c.roundToDouble() : c;
  }

  bool get _logScale => curve == FxCurve.log && min > 0;

  /// Knob position 0..1 for [v].
  double toNorm(double v) {
    if (max <= min) return 0;
    final x = clamp(v);
    if (_logScale) return math.log(x / min) / math.log(max / min);
    if (curve == FxCurve.square) return math.sqrt((x - min) / (max - min));
    return (x - min) / (max - min);
  }

  /// Value at knob position [n] (0..1).
  double fromNorm(double n) {
    final t = n.clamp(0.0, 1.0);
    final v = _logScale
        ? min * math.pow(max / min, t)
        : curve == FxCurve.square
        ? min + (max - min) * t * t
        : min + (max - min) * t;
    return clamp(v.toDouble());
  }

  String label({required bool persian}) => persian ? fa : en;

  String choiceLabel(int i, {required bool persian}) {
    if (choices.isEmpty) return '$i';
    final c = choices[i.clamp(0, choices.length - 1)];
    return persian ? c.fa : c.en;
  }

  /// The value as text in its unit, with Latin digits (callers localize).
  String valueText(double v, {required bool persian, String on = 'On', String off = 'Off'}) {
    switch (kind) {
      case FxParamKind.toggle:
        return v >= 0.5 ? on : off;
      case FxParamKind.choice:
        return choiceLabel(v.round(), persian: persian);
      case FxParamKind.integer:
        return '${v.round()}';
      case FxParamKind.continuous:
        break;
    }
    final pct = '${(v * 100).round()}';
    return switch (unit) {
      FxUnit.db => '${plusSigned(fixedBy(v, (x) => x < 10 ? 1 : 0))} dB',
      FxUnit.hz => hzText(v),
      FxUnit.ms =>
        roundedTo(v, _msPlaces(v)) >= 1000 ? '${fixedBy(v / 1000, (_) => 2)} s' : '${fixedBy(v, _msPlaces)} ms',
      FxUnit.s => '${fixedBy(v, (x) => x < 10 ? 2 : 1)} s',
      FxUnit.pct => min < 0 ? '${plusSigned(pct)}%' : '$pct%',
      FxUnit.ratio => v >= 19.95 ? '∞:1' : '${v.toStringAsFixed(1)}:1',
      FxUnit.oct => '${plusSigned(fixedBy(v, (_) => 1))} oct',
      FxUnit.bits => '${v.toStringAsFixed(1)} bit',
      FxUnit.factor => '×${fixedBy(v, (x) => x < 10 ? 1 : 0)}',
      FxUnit.none => fixedBy(v, (_) => 2),
    };
  }
}

int _msPlaces(double size) => size < 10 ? 2 : (size < 100 ? 1 : 0);

int _hzPlaces(double size) => size < 100 ? 1 : 0;

/// "800 Hz", "2.40 kHz", "12.0 kHz".
String hzText(double v) {
  if (roundedTo(v, _hzPlaces(v)) < 1000) return '${fixedBy(v, _hzPlaces)} Hz';
  return '${fixedBy(v / 1000, (x) => x < 10 ? 2 : 1)} kHz';
}

/// One effect in a mixer slot. [params] are in table order and real units.
@immutable
class EffectSlot {
  const EffectSlot({
    required this.id,
    required this.kind,
    this.enabled = true,
    this.mix = 1,
    required this.params,
    this.plugin,
    this.file,
  });

  /// A new effect of [kind] with default settings.
  factory EffectSlot.create(int id, int kind) =>
      EffectSlot(id: id, kind: kind, params: List.unmodifiable([for (final p in fxKindSpecs[kind].params) p.def]));

  const EffectSlot.plugin(int id, PluginUse plugin)
    : this(id: id, kind: pluginFxKind, params: const [], plugin: plugin);

  /// Project-unique id: the engine keeps an effect running (its tails,
  /// filter memory) when it moves to another slot.
  final int id;

  /// Engine kind code (index into [fxKindSpecs], or [pluginFxKind]).
  final int kind;

  /// false = bypassed.
  final bool enabled;

  /// Slot dry/wet 0..1 (on top of the effect's own mix).
  final double mix;
  final List<double> params;

  /// The plugin of a slot of kind [pluginFxKind].
  final PluginUse? plugin;

  /// A file the effect runs (the amp modeler's .nam model); null for none.
  final String? file;

  /// The same effect with [path] as its file, or none.
  EffectSlot withFile(String? path) => EffectSlot(
    id: id,
    kind: kind,
    enabled: enabled,
    mix: mix,
    params: params,
    plugin: plugin,
    file: path == null || path.isEmpty ? null : path,
  );

  /// A plugin describes itself while it runs: none of its parameters are
  /// in [FxKindSpec.params].
  static const _pluginSpec = FxKindSpec(
    code: pluginFxKind,
    name: 'plugin',
    en: 'Plug-in',
    fa: 'افزونه',
    category: FxCategory.color,
    sidechain: true,
    visual: false,
    params: [],
  );

  FxKindSpec get spec => plugin == null ? fxKindSpecs[kind] : _pluginSpec;

  /// The product name, or that of the plugin.
  String get name => plugin?.name ?? spec.name;

  /// Same effect with the same settings apart from what a knob changes.
  bool sameDevice(EffectSlot o) => id == o.id && kind == o.kind && plugin?.ref == o.plugin?.ref;

  double v(int index) => index < params.length ? params[index] : spec.params[index].def;

  /// Choice / toggle / integer parameter as an int.
  int i(int index) => v(index).round();

  bool on(int index) => v(index) >= 0.5;

  /// Sets one parameter (clamped); returns this when nothing changes.
  EffectSlot withParam(int index, double value) {
    if (index < 0 || index >= spec.params.length) return this;
    final c = spec.params[index].clamp(value);
    if (c == v(index)) return this;
    final next = [for (var k = 0; k < spec.params.length; k++) k == index ? c : v(k)];
    return copyWith(params: List.unmodifiable(next));
  }

  /// Sets several parameters at once (e.g. dragging an EQ band).
  EffectSlot withParams(Map<int, double> values) {
    var out = this;
    for (final e in values.entries) {
      out = out.withParam(e.key, e.value);
    }
    return out;
  }

  EffectSlot copyWith({int? id, bool? enabled, double? mix, List<double>? params, PluginUse? plugin}) => EffectSlot(
    id: id ?? this.id,
    kind: kind,
    enabled: enabled ?? this.enabled,
    mix: mix ?? this.mix,
    params: params ?? this.params,
    plugin: plugin ?? this.plugin,
    file: file,
  );

  FxSlotDto toDto(int slot) => FxSlotDto(
    slot: slot,
    id: id,
    kind: kind,
    enabled: enabled,
    mix: mix,
    params: Float32List.fromList([for (var k = 0; k < spec.params.length; k++) v(k)]),
    plugin: plugin?.ref.toDto(),
  );

  /// Parameters are saved by key, so a later table that adds or reorders
  /// parameters still opens old projects.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': spec.name,
    if (!enabled) 'on': false,
    if (mix != 1) 'mix': mix,
    if (plugin case final p?)
      'plugin': p.toJson()
    else
      'params': {for (var k = 0; k < spec.params.length; k++) spec.params[k].key: v(k)},
    'file': ?file,
  };

  /// null for an effect this version does not know.
  static EffectSlot? fromJson(Map<String, Object?> j) {
    final id = (j['id'] as num?)?.toInt();
    final enabled = j['on'] as bool? ?? true;
    final mix = ((j['mix'] as num?)?.toDouble() ?? 1).clamp(0.0, 1.0);
    if (PluginUse.fromJson(j['plugin']) case final plugin? when id != null) {
      return EffectSlot.plugin(id, plugin).copyWith(enabled: enabled, mix: mix);
    }
    final spec = fxKindByName(j['kind'] as String?);
    if (spec == null || id == null) return null;
    final raw = (j['params'] as Map?)?.cast<String, Object?>() ?? const {};
    return EffectSlot(
      id: id,
      kind: spec.code,
      enabled: enabled,
      mix: mix,
      params: List.unmodifiable([for (final p in spec.params) p.clamp((raw[p.key] as num?)?.toDouble() ?? p.def)]),
      file: switch (j['file']) {
        final String f when f.isNotEmpty => f,
        _ => null,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EffectSlot &&
      id == other.id &&
      kind == other.kind &&
      enabled == other.enabled &&
      mix == other.mix &&
      plugin == other.plugin &&
      file == other.file &&
      listEquals(params, other.params);

  @override
  int get hashCode => Object.hash(id, kind, enabled, mix, plugin, file, Object.hashAll(params));
}
