import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../engine/engine_api.dart' show PluginRefDto;
import 'automation.dart' show ValueMap;

/// Kind code of an effect slot that holds a plugin (the engine's
/// `fx::PLUGIN`).
const int pluginFxKind = 255;

/// The engine's name for the plugin of an effect slot or of a channel.
String effectPluginKey(int effectId) => 'fx:$effectId';
String channelPluginKey(int channelId) => 'ch:$channelId';

/// A plugin as the engine finds it: its file and its id in there (one file
/// can hold several).
@immutable
class PluginRef {
  const PluginRef({required this.format, required this.path, required this.id});

  PluginRef.of(PluginRefDto d) : this(format: d.format, path: d.path, id: d.id);

  /// `clap`, `vst3` or `vst2`.
  final String format;
  final String path;
  final String id;

  PluginRefDto toDto() => PluginRefDto(format: format, path: path, id: id);

  Map<String, Object?> toJson() => {'format': format, 'path': path, 'id': id};

  static PluginRef? fromJson(Object? j) => switch (j) {
    {'format': final String f, 'path': final String p, 'id': final String i} => PluginRef(format: f, path: p, id: i),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is PluginRef && format == other.format && path == other.path && id == other.id;

  @override
  int get hashCode => Object.hash(format, path, id);
}

/// What automation needs to know about a parameter of a plugin. The
/// project keeps it for the parameters it automates, so that their curves
/// mean the same when the plugin is not there.
@immutable
class PluginParamRange {
  const PluginParamRange(this.name, this.min, this.max, {this.stepped = false});

  final String name;
  final double min;
  final double max;
  final bool stepped;

  ValueMap get map => ValueMap(min, max, step: stepped ? 1 : 0);

  Map<String, Object?> toJson() => {'name': name, 'min': min, 'max': max, if (stepped) 'step': true};

  static PluginParamRange? fromJson(Object? j) {
    if (j is! Map) return null;
    final min = j['min'], max = j['max'];
    if (min is! num || max is! num || !(max > min)) return null;
    return PluginParamRange(
      j['name'] is String ? j['name'] as String : '',
      min.toDouble(),
      max.toDouble(),
      stepped: j['step'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PluginParamRange &&
      name == other.name &&
      min == other.min &&
      max == other.max &&
      stepped == other.stepped;

  @override
  int get hashCode => Object.hash(name, min, max, stepped);
}

/// A plugin in an effect slot or a channel.
///
/// Its settings live in the running plugin, not here: the project only
/// holds them as they were in the file it was opened from, and takes the
/// present ones from the engine when it is saved.
@immutable
class PluginUse {
  const PluginUse({
    required this.ref,
    required this.name,
    this.vendor = '',
    this.state,
    this.copyOf,
    this.params = const {},
  });

  final PluginRef ref;
  final String name;
  final String vendor;

  /// The settings in the file the project was opened from.
  final Uint8List? state;

  /// The key of the plugin this one starts as a copy of (a cloned channel).
  /// Not saved.
  final String? copyOf;

  /// The automated parameters, by the plugin's numbers for them.
  final Map<int, PluginParamRange> params;

  PluginUse copyWith({Uint8List? state, String? copyOf, Map<int, PluginParamRange>? params}) => PluginUse(
    ref: ref,
    name: name,
    vendor: vendor,
    state: state ?? this.state,
    copyOf: copyOf ?? this.copyOf,
    params: params ?? this.params,
  );

  PluginUse withParam(int id, PluginParamRange range) =>
      params[id] == range ? this : copyWith(params: Map.unmodifiable({...params, id: range}));

  Map<String, Object?> toJson() => {
    ...ref.toJson(),
    'name': name,
    if (vendor.isNotEmpty) 'vendor': vendor,
    if (state case final s?) 'state': base64Encode(s),
    if (params.isNotEmpty) 'params': {for (final e in params.entries) '${e.key}': e.value.toJson()},
  };

  static PluginUse? fromJson(Object? j) {
    final ref = PluginRef.fromJson(j);
    if (ref == null || j is! Map) return null;
    Uint8List? state;
    if (j['state'] case final String s) {
      try {
        state = base64Decode(s);
      } on FormatException {
        // The plugin starts with its own settings.
      }
    }
    final name = j['name'];
    final vendor = j['vendor'];
    final raw = j['params'];
    return PluginUse(
      ref: ref,
      name: name is String && name.isNotEmpty ? name : ref.id,
      vendor: vendor is String ? vendor : '',
      state: state,
      params: Map.unmodifiable({
        if (raw is Map)
          for (final e in raw.entries)
            if ((int.tryParse('${e.key}'), PluginParamRange.fromJson(e.value)) case (final id?, final range?))
              id: range,
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PluginUse &&
      ref == other.ref &&
      name == other.name &&
      vendor == other.vendor &&
      copyOf == other.copyOf &&
      (identical(state, other.state) || listEquals(state, other.state)) &&
      mapEquals(params, other.params);

  @override
  int get hashCode => Object.hash(ref, name, vendor, copyOf, state?.length, params.length);
}
