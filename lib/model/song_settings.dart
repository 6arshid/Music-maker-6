import 'package:flutter/foundation.dart';

/// Tempo, time signature and mode: transport state saved with a project.
@immutable
class SongSettings {
  const SongSettings({this.tempo = 130, this.beatsPerBar = 4, this.beatUnit = 4, this.songMode = false});

  final double tempo;
  final int beatsPerBar;
  final int beatUnit;
  final bool songMode;

  static const _units = [2, 4, 8, 16];

  /// Same tempo and signature (the mode is a view, not part of the music).
  bool sameMusic(SongSettings o) => o.tempo == tempo && o.beatsPerBar == beatsPerBar && o.beatUnit == beatUnit;

  SongSettings copyWith({double? tempo, int? beatsPerBar, int? beatUnit, bool? songMode}) => SongSettings(
    tempo: tempo ?? this.tempo,
    beatsPerBar: beatsPerBar ?? this.beatsPerBar,
    beatUnit: beatUnit ?? this.beatUnit,
    songMode: songMode ?? this.songMode,
  );

  Map<String, Object?> toJson() => {
    'tempo': tempo,
    'beatsPerBar': beatsPerBar,
    'beatUnit': beatUnit,
    'songMode': songMode,
  };

  static SongSettings fromJson(Object? json) {
    final j = json is Map ? json.cast<String, Object?>() : const <String, Object?>{};
    final tempo = (j['tempo'] as num?)?.toDouble() ?? 130;
    final unit = (j['beatUnit'] as num?)?.toInt() ?? 4;
    return SongSettings(
      tempo: tempo.isFinite ? tempo.clamp(20, 400).toDouble() : 130,
      beatsPerBar: ((j['beatsPerBar'] as num?)?.toInt() ?? 4).clamp(1, 16),
      beatUnit: _units.contains(unit) ? unit : 4,
      songMode: j['songMode'] == true,
    );
  }

  @override
  bool operator ==(Object other) => other is SongSettings && sameMusic(other) && other.songMode == songMode;

  @override
  int get hashCode => Object.hash(tempo, beatsPerBar, beatUnit, songMode);
}
