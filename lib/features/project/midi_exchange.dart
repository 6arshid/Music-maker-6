import 'dart:math' as math;

import '../../model/project.dart';
import '../../model/song_settings.dart';
import '../../services/midi_file.dart';

/// Turning projects into MIDI songs and back.

/// General MIDI drum note of a built-in drum sound; null for the rest.
int? gmDrumForSample(String? id) => switch (id) {
  'builtin:kick' => 36,
  'builtin:kick_punch' => 35,
  'builtin:snare' => 38,
  'builtin:clap' => 39,
  'builtin:rim' => 37,
  'builtin:hat_closed' => 42,
  'builtin:hat_open' => 46,
  'builtin:shaker' => 70,
  'builtin:tom_low' => 45,
  'builtin:tom_mid' => 47,
  'builtin:tom_high' => 50,
  'builtin:cowbell' => 56,
  'builtin:crash' => 49,
  _ => null,
};

/// The pad of the default drum machine kit that plays a General MIDI drum
/// note (unknown percussion goes to the shaker pad).
int kitPadForGm(int note) => switch (note) {
  35 => 12,
  36 => 0,
  37 => 3,
  38 || 40 => 1,
  39 => 2,
  42 || 44 => 4,
  46 || 51 || 53 || 59 => 5,
  41 || 43 || 45 => 8,
  47 || 48 => 9,
  50 => 10,
  49 || 52 || 55 || 57 => 11,
  56 => 7,
  _ => 6,
};

/// General MIDI program closest to a synth patch (export).
int? gmProgramFor(Instrument i) => switch (i.kind) {
  InstrumentKind.soundFont => i.preset & 0x7f,
  InstrumentKind.orbit => const {
    'Electric Piano': 4,
    'Bell': 14,
    'FM Bass': 38,
    'Drawbar Organ': 16,
    'Brass Section': 61,
    'Glass Pad': 92,
  }[i.patchName],
  InstrumentKind.trio => const {
    'Saw Lead': 81,
    'Wide Stack': 50,
    'Sub Bass': 38,
    'Acid Line': 87,
    'Soft Pad': 89,
    'Pluck': 45,
    'Square Lead': 80,
    'Brass': 62,
    'Noise Sweep': 122,
  }[i.patchName],
  _ => null,
};

/// One of our synths, set up for a General MIDI program family (import).
Instrument instrumentForProgram(int? program) {
  final (orbit, patch) = switch (program ?? 0) {
    < 8 => (true, 'Electric Piano'),
    < 16 => (true, 'Bell'),
    < 24 => (true, 'Drawbar Organ'),
    < 32 => (false, 'Pluck'),
    < 40 => (false, 'Sub Bass'),
    < 56 => (false, 'Soft Pad'),
    < 64 => (false, 'Brass'),
    < 80 => (false, 'Square Lead'),
    < 88 => (false, 'Saw Lead'),
    < 96 => (false, 'Soft Pad'),
    < 104 => (true, 'Glass Pad'),
    < 112 => (false, 'Pluck'),
    < 120 => (true, 'Bell'),
    _ => (false, 'Noise Sweep'),
  };
  final presets = orbit ? orbitPresets : trioPresets;
  final values = presets.firstWhere((p) => p.name == patch, orElse: () => presets.first).values;
  return orbit ? Instrument.orbit(values, patch) : Instrument.trio(values, patch);
}

bool _isDrumChannel(Channel c) =>
    c.instrument.kind == InstrumentKind.kit || (c.isSampler && gmDrumForSample(c.sampleId) != null);

/// The note a drum channel sends for [key] (General MIDI numbering).
int _gmKey(Channel c, int key) {
  if (c.instrument.kind != InstrumentKind.kit) return gmDrumForSample(c.sampleId) ?? key;
  final pad = key - kitBaseKey;
  final pads = c.instrument.pads;
  if (pad < 0 || pad >= pads.length) return key;
  return gmDrumForSample(pads[pad].sampleId) ??
      (pad < defaultKitPads.length ? gmDrumForSample(defaultKitPads[pad].sampleId) : null) ??
      key;
}

/// Start of a note as played, with swing (as the engine plays it).
int _swung(Project p, Note n) =>
    n.start % (stepTicks * 2) == stepTicks ? n.start + (p.swing * maxSwingTicks).round() : n.start;

/// Swing delays every second 16th by up to this many ticks (engine value).
const int maxSwingTicks = 160;

/// The project as a MIDI song: the whole playlist ([wholeSong]) or the
/// current pattern. Muted channels and tracks are left out, as they are
/// not heard.
MidiSong projectToMidi(Project p, SongSettings song, {required bool wholeSong, String name = ''}) {
  final anySolo = p.anySolo;
  final channels = [
    for (final c in p.channels)
      if (!c.params.mute && (!anySolo || c.params.solo)) c,
  ];
  final notes = <int, List<MidiNote>>{for (final c in channels) c.id: []};
  int velocity(double v) => (v * 127).round().clamp(1, 127);

  void addPattern(Pattern pat, int base, int from, int to) {
    final len = pat.lengthTicks;
    for (final c in channels) {
      for (final n in pat.notesOf(c.id)) {
        // Swung past the pattern's end, a note is never played.
        final u = _swung(p, n);
        if (u >= len) continue;
        final s = base + u;
        if (s < from || s >= to) continue;
        final end = math.min(s + n.length, to);
        if (end <= s) continue;
        notes[c.id]!.add(MidiNote(start: s, length: end - s, key: n.key, velocity: velocity(n.velocity)));
      }
    }
  }

  if (wholeSong) {
    final a = p.arrangement;
    final soloTracks = a.tracks.any((t) => t.solo);
    final audible = {
      for (final t in a.tracks)
        if (!t.mute && (!soloTracks || t.solo)) t.id,
    };
    for (final clip in a.clips) {
      if (!clip.isPattern || clip.muted || !audible.contains(clip.trackId)) continue;
      final pat = p.patternById(clip.patternId);
      if (pat == null || pat.lengthTicks <= 0) continue;
      // Pattern tick u plays at base + u (+ k · length), inside the clip.
      final base = clip.start - clip.offset;
      final len = pat.lengthTicks;
      for (var k = ((clip.start - base) ~/ len); base + k * len < clip.end; k++) {
        addPattern(pat, base + k * len, clip.start, clip.end);
      }
    }
  } else {
    addPattern(p.pattern, 0, 0, p.pattern.lengthTicks);
  }

  // Melodic channels take MIDI channels 1–16 in turn, skipping 10.
  const melodic = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15];
  var next = 0;
  final parts = <MidiPart>[];
  for (final c in channels) {
    final list = notes[c.id]!;
    if (list.isEmpty) continue;
    final drums = _isDrumChannel(c);
    parts.add(
      MidiPart(
        name: c.name,
        channel: drums ? 9 : melodic[next++ % melodic.length],
        notes: List.unmodifiable([
          for (final n in list)
            drums ? MidiNote(start: n.start, length: n.length, key: _gmKey(c, n.key), velocity: n.velocity) : n,
        ]),
        program: drums ? null : gmProgramFor(c.instrument),
        bank: c.instrument.kind == InstrumentKind.soundFont ? c.instrument.bank : 0,
        volume: (c.params.volume * 127).round().clamp(0, 127),
        pan: (64 + c.params.pan * 63).round().clamp(0, 127),
      ),
    );
  }

  final tempos = <(int, double)>[(0, song.tempo)];
  if (wholeSong) {
    if (buildLanes(p.arrangement)[tempoTarget] case final lane?) {
      // Tempo automation, sampled every 16th.
      tempos.clear();
      final end = math.max(p.arrangement.end, lane.end.ceil());
      double? last;
      for (var t = 0; t <= end; t += stepTicks) {
        final bpm = (tempoMap.value(lane.valueAt(t.toDouble())) * 1000).round() / 1000;
        if (last == null || (bpm - last).abs() >= 0.01) tempos.add((t, bpm));
        last = bpm;
      }
    }
  }
  return MidiSong(
    name: name,
    tempos: List.unmodifiable(tempos),
    beatsPerBar: song.beatsPerBar,
    beatUnit: song.beatUnit,
    markers: wholeSong ? [for (final m in p.arrangement.markers) (m.tick, m.name)] : const [],
    parts: List.unmodifiable(parts),
  );
}

/// [p] with a MIDI song added: a channel per part (drums on a drum
/// machine, the rest on our synths), one new pattern holding every note,
/// and a playlist clip of it on the first empty track.
Project withMidiSong(
  Project p,
  MidiSong m, {
  required String patternName,
  required String drumsName,
  required String Function(int midiChannel) partName,
  required String Function(int number) trackName,
}) {
  final scale = ppq / m.ppq;
  int at(int tick) => (tick * scale).round();
  var nextId = p.nextId;
  final channels = <Channel>[];
  final notes = <int, List<Note>>{};
  var end = 0;
  for (final part in m.parts) {
    if (part.notes.isEmpty) continue;
    final id = nextId++;
    final drums = part.isDrums;
    final name = part.name.isNotEmpty ? part.name : (drums ? drumsName : partName(part.channel + 1));
    channels.add(
      Channel(
        id: id,
        name: name,
        color: (p.channels.length + channels.length) % 8,
        instrument: drums ? Instrument.kit() : instrumentForProgram(part.program),
        params: ChannelParams(
          volume: part.volume == null ? const ChannelParams().volume : part.volume! / 127,
          pan: part.pan == null ? 0 : ((part.pan! - 64) / 63).clamp(-1.0, 1.0),
        ),
      ),
    );
    final list = <Note>[];
    for (final n in part.notes) {
      final start = at(n.start);
      final length = math.max(1, at(n.end) - start);
      final key = drums ? kitBaseKey + kitPadForGm(n.key) : n.key;
      list.add(Note(start: start, length: length, key: key, velocity: n.velocity / 127, pan: n.pan, slide: n.slide));
      end = math.max(end, start + length);
    }
    notes[id] = List.unmodifiable(list..sort((a, b) => a.start.compareTo(b.start)));
  }
  if (channels.isEmpty) return p;

  const barSteps = 16;
  final steps = math.max(barSteps, ((end / stepTicks) / barSteps).ceil() * barSteps);
  final pattern = Pattern(id: nextId++, name: patternName, steps: steps, notes: Map.unmodifiable(notes));
  var a = p.arrangement;
  final used = {for (final c in a.clips) c.trackId};
  var track = a.tracks.where((t) => !used.contains(t.id)).firstOrNull;
  if (track == null) {
    track = Track(id: nextId++, name: trackName(a.tracks.length + 1), color: a.tracks.length % 8);
    a = a.copyWith(tracks: List.unmodifiable([...a.tracks, track]));
  }
  final clip = Clip(
    id: nextId++,
    trackId: track.id,
    kind: ClipKind.pattern,
    start: 0,
    length: pattern.lengthTicks,
    patternId: pattern.id,
  );
  return p.copyWith(
    channels: List.unmodifiable([...p.channels, ...channels]),
    patterns: List.unmodifiable([...p.patterns, pattern]),
    currentPattern: p.patterns.length,
    arrangement: a.withClips([...a.clips, clip]),
    nextId: nextId,
  );
}
