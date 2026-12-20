import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/fs.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/music_theory.dart';
import '../../model/part_maker.dart';
import '../../model/part_place.dart';
import '../../model/preset_library.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../model/sample_maker.dart';
import '../../model/sections.dart';
import '../../services/midi_file.dart';
import '../../src/rust/api/export.dart' as xport;
import '../project/export_options.dart';
import '../project/render_song.dart';
import '../transport/transport_state.dart';

/// A stretch of the song a part can fill.
class PartRange {
  const PartRange(this.id, this.start, this.end, this.label);
  final String id;
  final int start;
  final int end;
  final String label;

  int bars(int barTicks) => ((end - start) / barTicks).round();
}

int _ceil(int v, int to) => (v + to - 1) ~/ to * to;

/// The ranges offered: the loop range, each marked section, the whole song,
/// and 4/8/16 bars from the play position.
List<PartRange> partRanges(L10n l, Project p, {required int barTicks, required int playhead}) {
  final a = p.arrangement;
  final at = playhead ~/ barTicks * barTicks;
  return [
    if (a.hasLoopRange) PartRange('loop', a.loopStart, a.loopEnd, l.genRangeLoop),
    for (final s in sectionsOf(a, barTicks: barTicks))
      PartRange('sec:${s.marker.id}', s.start, s.end, l.genRangeSection(s.marker.name)),
    if (a.end > 0) PartRange('song', 0, _ceil(a.end, barTicks), l.genRangeSong),
    for (final n in const [4, 8, 16]) PartRange('bars$n', at, at + n * barTicks, l.genRangeBars(n)),
  ];
}

/// Lanes the clips of [trackId] in [start]..[end] already play on (a drum
/// sound per sampler, '' for the first pitched channel), for regenerating.
Map<String, int> lanesOnTrack(Project p, int trackId, int start, int end) {
  final out = <String, int>{};
  for (final c in p.arrangement.clips) {
    if (c.trackId != trackId || !c.isPattern || c.end <= start || c.start >= end) continue;
    final pat = p.patternById(c.patternId);
    if (pat == null) continue;
    for (final e in pat.notes.entries) {
      if (e.value.isEmpty) continue;
      final ch = p.channelById(e.key);
      if (ch == null) continue;
      final id = ch.sampleId;
      if (!isPitched(ch) && id != null && id.startsWith('builtin:')) {
        out.putIfAbsent(id.substring(8), () => ch.id);
      } else if (isPitched(ch)) {
        out.putIfAbsent('', () => ch.id);
      }
    }
  }
  return out;
}

String roleName(L10n l, PartRole r) => switch (r) {
  PartRole.drums => l.genRoleDrums,
  PartRole.bass => l.genRoleBass,
  PartRole.chords => l.genRoleChords,
  PartRole.melody => l.genRoleMelody,
  PartRole.pad => l.genRolePad,
};

/// The instrument a style asks for (its factory patch), Trio when unknown.
Instrument styleInstrument(PartStyle s) {
  final colon = s.sound.indexOf(':');
  final orbit = colon > 0 && s.sound.substring(0, colon) == 'orbit';
  final name = colon < 0 ? s.sound : s.sound.substring(colon + 1);
  final preset = findLibraryPreset(name, orbit: orbit) ?? (orbit ? orbitPresets.first : trioPresets.first);
  return orbit ? Instrument.orbit(preset.values, preset.name) : Instrument.trio(preset.values, preset.name);
}

/// A channel for lane [lane] of a part in [style]: a drum sampler for drum
/// lanes, else the style's synth (or [instrument]).
Channel partChannel(L10n l, PartStyle style, String lane, int id, int color, {Instrument? instrument}) {
  if (style.role == PartRole.drums || lane.isNotEmpty) {
    return Channel(
      id: id,
      name: builtinSoundName(l, 'builtin:$lane') ?? lane,
      sampleId: 'builtin:$lane',
      color: color,
      group: l.genRoleDrums,
      params: const ChannelParams(rootKey: defaultStepKey),
    );
  }
  return Channel(
    id: id,
    name: roleName(l, style.role),
    color: color,
    instrument: instrument ?? styleInstrument(style),
    params: const ChannelParams(oneShot: false),
  );
}

class GenerateException implements Exception {
  GenerateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Generates, places (and for [audio] renders) parts and samples.
class Generator {
  Generator(this.read, this.l);

  final Read read;
  final L10n l;

  TransportState get _t => read(transportProvider);
  ProjectNotifier get _pn => read(projectProvider.notifier);

  /// Chords for [start]..[end]: the chord track's, else a progression in
  /// [key] (one chord a bar, two at slow tempos).
  (List<ChordEvent>, bool fromTrack) chordsFor(Project p, MusicKey key, int start, int end, {int variant = 0}) {
    final a = p.arrangement;
    final inRange = [
      for (final c in a.chords)
        if (c.end > start && c.tick < end) c,
    ];
    if (inRange.isNotEmpty) return (inRange, true);
    return (progression(key, start, end, _t.ticksPerBar, variant: variant), false);
  }

  /// Puts a generated part into the song as one undo step. [trackId]
  /// replaces what that track plays in the range; [audio] renders it and
  /// places the recording instead of the notes. Returns the track id.
  Future<int> part(
    PartRequest r, {
    required bool writeChords,
    int? trackId,
    bool audio = false,
    void Function(double)? onProgress,
  }) async {
    final notes = generatePart(r);
    if (notes.count == 0) throw GenerateException(l.genNothing);
    final before = read(projectProvider);
    final reuse = trackId == null ? const <String, int>{} : lanesOnTrack(before, trackId, r.start, r.end);
    final name = '${roleName(l, r.style.role)} · ${r.style.name}';
    final placed = placePart(
      before,
      notes,
      start: r.start,
      barTicks: r.barTicks,
      tempo: _t.tempo,
      patternName: name,
      trackName: roleName(l, r.style.role),
      newChannel: (lane, id, color) => partChannel(l, r.style, lane, id, color),
      channels: reuse,
      trackId: trackId,
      chords: writeChords ? r.chords : const [],
    );
    var result = placed.project;
    if (audio) {
      result = await _renderedPart(before, placed, name, onProgress: onProgress);
    }
    _pn.edit(l.histGenerate, (_) => result);
    if (!_t.songMode) read(transportProvider.notifier).setSongMode(true);
    return placed.trackId;
  }

  /// [placed] with its patterns rendered to audio clips (the notes, the new
  /// channels and patterns leave).
  Future<Project> _renderedPart(
    Project before,
    PlacedPart placed,
    String name, {
    void Function(double)? onProgress,
  }) async {
    final dir = p.join(read(appDirsProvider).generated, 'Parts');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final p1 = placed.project;
    final rendered = <int, (String path, double secs)>{};
    try {
      for (final (i, id) in placed.patternIds.indexed) {
        _pn.preview(p1.copyWith(currentPattern: p1.indexOfPattern(id)));
        final base = p.join(dir, '$stamp ${_safe(name)}${placed.patternIds.length > 1 ? ' ${i + 1}' : ''}');
        await renderSong(
          read,
          base: base,
          range: ExportRange.pattern,
          tail: false,
          formats: const [xport.ExportFormat.wav24],
          onProgress: (x) => onProgress?.call((i + x) / placed.patternIds.length),
        );
        final info = await read(engineApiProvider).loadSample('$base.wav');
        rendered[id] = (info.id, info.durationSecs);
      }
    } finally {
      _pn.preview(before);
    }
    final made = placed.channels.values.toSet().difference({for (final c in before.channels) c.id});
    final a = p1.arrangement;
    final clips = [
      for (final c in a.clips)
        if (c.isPattern && rendered.containsKey(c.patternId))
          Clip(
            id: c.id,
            trackId: c.trackId,
            kind: ClipKind.audio,
            start: c.start,
            length: c.length,
            sampleId: rendered[c.patternId]!.$1,
            name: c.name,
          )
        else
          c,
    ];
    return p1.copyWith(
      channels: List.unmodifiable([
        for (final c in p1.channels)
          if (!made.contains(c.id)) c,
      ]),
      patterns: List.unmodifiable([
        for (final x in p1.patterns)
          if (!rendered.containsKey(x.id)) x,
      ]),
      currentPattern: before.currentPattern,
      arrangement: a.withClips(clips),
    );
  }

  /// Makes a sample from [idea] in [key] at the song tempo: renders it to
  /// `Generated/Samples/<name>.wav` with a `.mid` beside it. Returns the
  /// WAV path and the notes (by lane).
  Future<(String wav, String mid, PartNotes notes)> sample(
    SampleIdea idea,
    MusicKey key, {
    int seed = 1,
    void Function(double)? onProgress,
  }) async {
    final bar = _t.ticksPerBar;
    final len = idea.bars * bar;
    final PartNotes notes;
    if (idea.oneShot) {
      final lane = switch (idea.sound) {
        DrumSound(:final lane) => lane,
        SynthSound() => '',
      };
      notes = PartNotes({lane: oneShotNotes(idea.sound, key, barTicks: bar)}, bar);
    } else {
      final style = idea.style ?? stylesOf(PartRole.melody).first;
      notes = generatePart(
        PartRequest(
          style: style,
          key: key,
          start: 0,
          end: len,
          barTicks: bar,
          chords: progression(key, 0, len, bar, variant: seed),
          seed: seed,
          energy: idea.energy,
        ),
      );
    }
    if (notes.count == 0) throw GenerateException(l.genNothing);
    final before = read(projectProvider);
    final synth = switch (idea.sound) {
      SynthSound(:final instrument) => instrument,
      DrumSound() => null,
    };
    final style = idea.style ?? PartStyle('', synth == null ? PartRole.drums : PartRole.melody, '');
    // A scratch song: only the sample's channels and one pattern.
    var next = before.nextId;
    final ids = {for (final lane in notes.lanes.keys) lane: next++};
    final pattern = Pattern(
      id: next++,
      name: 'sample',
      steps: (notes.lengthTicks / stepTicks).ceil().clamp(1, maxPatternSteps),
      notes: {for (final e in notes.lanes.entries) ids[e.key]!: e.value},
    );
    final scratch = before.copyWith(
      channels: [
        for (final e in ids.entries) partChannel(l, style, synth == null ? e.key : '', e.value, 0, instrument: synth),
      ],
      patterns: [pattern],
      currentPattern: 0,
      nextId: next,
    );
    final name = sampleFileName(idea, key, _t.tempo);
    final dir = p.join(read(appDirsProvider).generated, 'Samples');
    var base = p.join(dir, name);
    for (var n = 2; fs.file('$base.wav').existsSync(); n++) {
      base = p.join(dir, '$name $n');
    }
    try {
      _pn.preview(scratch);
      await renderSong(
        read,
        base: base,
        range: ExportRange.pattern,
        tail: idea.oneShot,
        formats: const [xport.ExportFormat.wav24],
        onProgress: onProgress,
      );
    } finally {
      _pn.preview(before);
    }
    final mid = '$base.mid';
    final drums = synth == null;
    await fs
        .file(mid)
        .writeAsBytes(
          encodeMidi(
            MidiSong(
              name: name,
              tempos: [(0, _t.tempo)],
              beatsPerBar: _t.beatsPerBar,
              beatUnit: _t.beatUnit,
              parts: [
                for (final e in notes.lanes.entries)
                  MidiPart(
                    name: e.key.isEmpty ? name : e.key,
                    channel: drums ? 9 : 0,
                    notes: [
                      for (final n in e.value)
                        MidiNote(
                          start: n.start,
                          length: n.length,
                          key: drums ? _gmDrum(e.key) : n.key,
                          velocity: (n.velocity * 127).round().clamp(1, 127),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
    return ('$base.wav', mid, notes);
  }

  /// Adds a rendered sample to the song: a one-shot as a sampler channel,
  /// a loop as an audio clip on a new track at [at]. One undo step.
  Future<void> addSample(String wav, {required bool oneShot, required int at, required String name}) async {
    final info = await read(engineApiProvider).loadSample(wav);
    if (oneShot) {
      _pn.addChannel(sampleId: info.id, name: name);
      return;
    }
    final rows = read(projectProvider).arrangement.tracks.length;
    final clip = Clip(
      id: 0,
      trackId: 0,
      kind: ClipKind.audio,
      start: at,
      length: math.max(1, (info.durationSecs * _t.tempo / 60 * ppq).round()),
      sampleId: info.id,
      name: name,
    );
    _pn.addClips([clip], [rows], label: l.histGenerate);
    if (!_t.songMode) read(transportProvider.notifier).setSongMode(true);
  }
}

String _safe(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|#·]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// General MIDI drum keys of the engine's drum sounds.
int _gmDrum(String lane) => switch (lane) {
  'kick' || 'kick_punch' => 36,
  'snare' => 38,
  'clap' => 39,
  'rim' => 37,
  'hat_closed' => 42,
  'hat_open' => 46,
  'shaker' => 70,
  'tom_low' => 45,
  'tom_mid' => 47,
  'tom_high' => 50,
  'cowbell' => 56,
  'crash' => 49,
  _ => 36,
};
