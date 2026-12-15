import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/settings/app_settings.dart';
import '../../engine/engine_api.dart';
import '../../model/project.dart';
import '../../model/song_settings.dart';
import '../../services/file_dialogs.dart';

/// What an audio export plays.
enum ExportRange { song, loop, pattern }

/// The choices of the export dialog, kept between exports (they belong to
/// the user, not to a project).
@immutable
class ExportOptions {
  const ExportOptions({
    this.wav = true,
    this.wavBits = 24,
    this.flac = false,
    this.flacBits = 16,
    this.mp3 = false,
    this.mp3Kbps = 320,
    this.sampleRate = 44100,
    this.normalize = false,
    this.tail = true,
    this.stems = false,
    this.loops = 1,
    this.folder,
  });

  static const wavBitChoices = [16, 24, 32];
  static const flacBitChoices = [16, 24];
  static const kbpsChoices = [192, 256, 320];
  static const rateChoices = [44100, 48000];
  static const loopChoices = [1, 2, 4, 8];

  final bool wav;

  /// 16, 24 or 32 (float).
  final int wavBits;
  final bool flac;
  final int flacBits;
  final bool mp3;
  final int mp3Kbps;
  final int sampleRate;
  final bool normalize;
  final bool tail;
  final bool stems;

  /// Times the pattern plays when exporting a pattern.
  final int loops;

  /// The folder of the last export.
  final String? folder;

  /// The formats chosen, at most one per file type.
  List<ExportFormat> formats({required bool mp3Available}) => [
    if (wav)
      switch (wavBits) {
        16 => ExportFormat.wav16,
        32 => ExportFormat.wav32F,
        _ => ExportFormat.wav24,
      },
    if (flac) flacBits == 24 ? ExportFormat.flac24 : ExportFormat.flac16,
    if (mp3 && mp3Available) ExportFormat.mp3,
  ];

  ExportOptions copyWith({
    bool? wav,
    int? wavBits,
    bool? flac,
    int? flacBits,
    bool? mp3,
    int? mp3Kbps,
    int? sampleRate,
    bool? normalize,
    bool? tail,
    bool? stems,
    int? loops,
    String? folder,
  }) => ExportOptions(
    wav: wav ?? this.wav,
    wavBits: wavBits ?? this.wavBits,
    flac: flac ?? this.flac,
    flacBits: flacBits ?? this.flacBits,
    mp3: mp3 ?? this.mp3,
    mp3Kbps: mp3Kbps ?? this.mp3Kbps,
    sampleRate: sampleRate ?? this.sampleRate,
    normalize: normalize ?? this.normalize,
    tail: tail ?? this.tail,
    stems: stems ?? this.stems,
    loops: loops ?? this.loops,
    folder: folder ?? this.folder,
  );

  Map<String, Object?> toJson() => {
    'wav': wav,
    'wavBits': wavBits,
    'flac': flac,
    'flacBits': flacBits,
    'mp3': mp3,
    'mp3Kbps': mp3Kbps,
    'sampleRate': sampleRate,
    'normalize': normalize,
    'tail': tail,
    'stems': stems,
    'loops': loops,
    if (folder != null) 'folder': folder,
  };

  /// Reads what [toJson] wrote; anything missing or out of range keeps its
  /// default.
  factory ExportOptions.fromJson(Map<String, Object?> j) {
    const d = ExportOptions();
    bool b(String k, bool def) => j[k] is bool ? j[k]! as bool : def;
    int pick(String k, List<int> choices, int def) {
      final v = j[k];
      return v is int && choices.contains(v) ? v : def;
    }

    final folder = j['folder'];
    return ExportOptions(
      wav: b('wav', d.wav),
      wavBits: pick('wavBits', wavBitChoices, d.wavBits),
      flac: b('flac', d.flac),
      flacBits: pick('flacBits', flacBitChoices, d.flacBits),
      mp3: b('mp3', d.mp3),
      mp3Kbps: pick('mp3Kbps', kbpsChoices, d.mp3Kbps),
      sampleRate: pick('sampleRate', rateChoices, d.sampleRate),
      normalize: b('normalize', d.normalize),
      tail: b('tail', d.tail),
      stems: b('stems', d.stems),
      loops: pick('loops', loopChoices, d.loops),
      folder: folder is String && folder.isNotEmpty ? folder : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExportOptions &&
      other.wav == wav &&
      other.wavBits == wavBits &&
      other.flac == flac &&
      other.flacBits == flacBits &&
      other.mp3 == mp3 &&
      other.mp3Kbps == mp3Kbps &&
      other.sampleRate == sampleRate &&
      other.normalize == normalize &&
      other.tail == tail &&
      other.stems == stems &&
      other.loops == loops &&
      other.folder == folder;

  @override
  int get hashCode =>
      Object.hash(wav, wavBits, flac, flacBits, mp3, mp3Kbps, sampleRate, normalize, tail, stems, loops, folder);
}

class ExportOptionsNotifier extends Notifier<ExportOptions> {
  static const key = 'export.options';

  @override
  ExportOptions build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(key);
    if (raw == null) return const ExportOptions();
    try {
      final j = jsonDecode(raw);
      return j is Map<String, Object?> ? ExportOptions.fromJson(j) : const ExportOptions();
    } on FormatException {
      return const ExportOptions();
    }
  }

  void set(ExportOptions o) {
    if (o == state) return;
    state = o;
    ref.read(sharedPreferencesProvider).setString(key, jsonEncode(o.toJson()));
  }
}

final exportOptionsProvider = NotifierProvider<ExportOptionsNotifier, ExportOptions>(ExportOptionsNotifier.new);

/// ffmpeg that can write MP3 (looked up once per session).
final ffmpegProvider = FutureProvider<String?>((ref) => ref.read(engineApiProvider).findFfmpeg());

/// Whether the playlist has anything that plays.
bool songHasClips(Project p) => p.arrangement.clips.any((c) => c.isPattern || c.isAudio);

/// Ticks per bar.
int barTicks(SongSettings s) => ppq * 4 ~/ s.beatUnit.clamp(1, 32) * s.beatsPerBar.clamp(1, 32);

/// The song's end as the engine plays it: the last clip's end, rounded up
/// to a whole bar.
int songEndTicks(Project p, SongSettings s) {
  final end = p.arrangement.end;
  if (end <= 0) return 0;
  final bar = barTicks(s);
  return (end + bar - 1) ~/ bar * bar;
}

/// (start, end) ticks of a song-mode range.
(int, int) rangeTicks(Project p, SongSettings s, ExportRange r) => switch (r) {
  ExportRange.loop when p.arrangement.hasLoopRange => (p.arrangement.loopStart, p.arrangement.loopEnd),
  ExportRange.pattern => (0, p.pattern.lengthTicks),
  _ => (0, songEndTicks(p, s)),
};

/// Length of the export without the tail, in seconds (at the project
/// tempo; tempo automation can change it).
double exportSeconds(Project p, SongSettings s, ExportRange r, int loops) {
  final (a, b) = rangeTicks(p, s, r);
  final ticks = r == ExportRange.pattern ? (b - a) * loops : b - a;
  return ticks / (s.tempo * ppq / 60);
}

/// Inserts worth a stem: those a channel plays into, those a track with
/// audio clips plays into, and every insert they feed (groups, returns).
List<int> usedInserts(Project p) {
  final used = <int>{};
  for (final c in p.channels) {
    used.add(c.params.insert);
  }
  final audioTracks = {
    for (final c in p.arrangement.clips)
      if (c.isAudio) c.trackId,
  };
  for (final t in p.arrangement.tracks) {
    if (audioTracks.contains(t.id)) used.add(t.insert);
  }
  final stack = [...used];
  while (stack.isNotEmpty) {
    final b = stack.removeLast();
    if (b < 0 || b >= p.mixer.inserts.length) continue;
    for (final r in p.mixer[b].routes) {
      if (!r.sidechain && used.add(r.to)) stack.add(r.to);
    }
  }
  return [
    for (var i = 1; i < mixerInsertCount; i++)
      if (used.contains(i)) i,
  ];
}

/// Path (without extension) of the stem of insert [index] next to the
/// mix [base]: "Song - 03 Bass".
String stemBase(String base, int index, String insertName) {
  final dir = p.dirname(base);
  final name = safeFileName('${p.basename(base)} - ${index.toString().padLeft(2, '0')} $insertName');
  return p.join(dir, name);
}
