import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/project/midi_exchange.dart';
import 'package:edner_records_6/features/project/project_actions.dart' show decodeMidiInBackground;
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/song_settings.dart';
import 'package:edner_records_6/services/midi_file.dart';

L10n get en => lookupL10n(const Locale('en'));

Project withMidi(Project p, MidiSong m) => withMidiSong(
  p,
  m,
  patternName: 'Imported',
  drumsName: 'Drums',
  partName: (n) => 'Part $n',
  trackName: (n) => 'Track $n',
);

void main() {
  test('MIDI files decode in a worker isolate', () async {
    final start = builtinTemplate(BuiltinTemplate.beat, en);
    final bytes = encodeMidi(projectToMidi(start.project, const SongSettings(), wholeSong: false));
    final song = await decodeMidiInBackground(bytes);
    expect(song.noteCount, greaterThan(0));
    expect(song.noteCount, decodeMidi(bytes).noteCount);
  });

  test('the starter beat exports as General MIDI drums with swing', () {
    final start = builtinTemplate(BuiltinTemplate.beat, en);
    final p = start.project.copyWith(swing: 0.5);
    final m = projectToMidi(p, start.song, wholeSong: false, name: 'Beat');
    expect(m.tempo, 124);
    expect(m.parts.every((x) => x.isDrums), isTrue);
    final kick = m.parts.firstWhere((x) => x.name == en.soundKick);
    expect(kick.notes.map((n) => (n.start, n.key)), [(0, 36), (960, 36), (1920, 36), (2880, 36)]);
    final hats = m.parts.firstWhere((x) => x.name == en.soundHatClosed);
    expect(hats.notes.first.start, 480, reason: 'on an 8th: not swung');
    expect(hats.notes.first.key, 42);
    final snare = m.parts.firstWhere((x) => x.name == en.soundSnare);
    // Step 7 is an odd 16th: swung by 0.5 × 160 ticks.
    expect(snare.notes.first.start, 7 * 240 + 80);
    expect(snare.notes.first.key, 38);
    expect(snare.notes.first.velocity, (0.42 * 127).round());
  });

  test('song export plays clips like the engine: offsets, loops, cuts, mutes', () {
    final base = builtinTemplate(BuiltinTemplate.basic, en).project;
    final kick = base.channels.first;
    final clap = base.channels[1];
    final pat = base.patterns.first
        .withNotes(kick.id, const [Note(start: 0, length: 240), Note(start: 1920, length: 3000)])
        .withNotes(clap.id, const [Note(start: 0)]);
    final t1 = base.arrangement.tracks[0];
    final t2 = base.arrangement.tracks[1].copyWith(mute: true);
    final p = base.copyWith(
      patterns: [pat],
      channels: [
        kick,
        clap.copyWith(params: clap.params.copyWith(mute: true)),
      ],
      arrangement: base.arrangement.copyWith(tracks: [t1, t2, ...base.arrangement.tracks.skip(2)]).withClips([
        // Two and a half loops of the one-bar pattern, from its middle.
        Clip(
          id: 900,
          trackId: t1.id,
          kind: ClipKind.pattern,
          start: 7680,
          length: 9600,
          patternId: pat.id,
          offset: 1920,
        ),
        Clip(id: 901, trackId: t2.id, kind: ClipKind.pattern, start: 0, length: 3840, patternId: pat.id),
      ]),
    );
    final m = projectToMidi(p, const SongSettings(), wholeSong: true);
    expect(m.parts, hasLength(1), reason: 'the muted channel is left out');
    final starts = m.parts.single.notes.map((n) => (n.start, n.length)).toList();
    expect(starts, [
      (7680, 3000), // pattern tick 1920 at the clip start
      (9600, 240), // the next loop
      (11520, 3000),
      (13440, 240),
      (15360, 1920), // cut at the clip end (17280)
    ]);
  });

  test('tempo automation becomes tempo changes', () {
    final base = builtinTemplate(BuiltinTemplate.basic, en).project;
    final track = base.arrangement.tracks.first;
    final norm = tempoMap.norm(150);
    final p = base.copyWith(
      arrangement: base.arrangement.withClips([
        Clip(
          id: 950,
          trackId: track.id,
          kind: ClipKind.automation,
          start: 0,
          length: 7680,
          target: tempoTarget,
          points: [AutoPoint(0, tempoMap.norm(100)), AutoPoint(3840, norm, AutoCurve.step)],
        ),
      ]),
    );
    final m = projectToMidi(p, const SongSettings(), wholeSong: true);
    expect(m.tempos.first, (0, 100.0));
    expect(m.tempos.last.$2, closeTo(150, 0.01));
    expect(m.tempos.length, greaterThan(2), reason: 'the ramp is sampled');
  });

  test('importing adds a channel per part, a pattern and a playlist clip', () {
    const song = MidiSong(
      ppq: 480,
      parts: [
        MidiPart(
          name: '',
          channel: 9,
          notes: [
            MidiNote(start: 0, length: 120, key: 36, velocity: 127),
            MidiNote(start: 240, length: 120, key: 38, velocity: 64),
            MidiNote(start: 480, length: 120, key: 81, velocity: 64),
          ],
        ),
        MidiPart(
          name: 'Piano',
          channel: 0,
          program: 0,
          volume: 127,
          pan: 0,
          notes: [MidiNote(start: 480 * 4 * 17, length: 480, key: 60, velocity: 100)],
        ),
        MidiPart(name: 'Strings', channel: 1, program: 48, notes: []),
      ],
    );
    final before = builtinTemplate(BuiltinTemplate.basic, en).project;
    final p = withMidi(before, song);
    final added = p.channels.skip(before.channels.length).toList();
    expect(added.map((c) => c.name), ['Drums', 'Piano'], reason: 'empty parts are skipped');
    expect(added[0].instrument.kind, InstrumentKind.kit);
    expect(added[1].instrument.kind, InstrumentKind.orbit);
    expect(added[1].instrument.patchName, 'Electric Piano');
    expect(added[1].params.volume, 1);
    expect(added[1].params.pan, -1, reason: 'controller 10 at 0 is hard left');

    final pat = p.pattern;
    expect(pat.name, 'Imported');
    expect(p.currentPattern, before.patterns.length);
    expect(pat.notesOf(added[0].id).map((n) => (n.start, n.length, n.key)), [
      (0, 240, kitBaseKey + 0), // kick pad, ticks doubled (480 → 960 PPQ)
      (480, 240, kitBaseKey + 1), // snare pad
      (960, 240, kitBaseKey + 6), // unknown percussion: shaker pad
    ]);
    expect(pat.notesOf(added[0].id).first.velocity, 1);
    expect(pat.steps, 18 * 16, reason: 'rounded up to whole bars');

    final clip = p.arrangement.clips.single;
    expect(
      (clip.patternId, clip.start, clip.length, clip.trackId),
      (pat.id, 0, pat.lengthTicks, before.arrangement.tracks.first.id),
    );
    final ids = [for (final c in p.channels) c.id, for (final x in p.patterns) x.id, clip.id];
    expect(ids.toSet().length, ids.length);
    expect(ids.every((id) => id < p.nextId), isTrue);
  });

  test('a melodic part survives export, the file and import', () {
    final base = builtinTemplate(BuiltinTemplate.empty, en).project;
    final lead = Channel(id: base.nextId, name: 'Lead', instrument: instrumentForProgram(81));
    const notes = [
      Note(start: 0, length: 480, key: 64, velocity: 100 / 127),
      Note(start: 480, length: 960, key: 67, velocity: 60 / 127),
    ];
    final p = base.copyWith(
      channels: [lead],
      patterns: [base.patterns.first.withNotes(lead.id, notes)],
      nextId: base.nextId + 1,
    );
    final file = decodeMidi(encodeMidi(projectToMidi(p, const SongSettings(tempo: 90), wholeSong: false)));
    expect(file.tempo, closeTo(90, 1e-6));
    final part = file.parts.single;
    expect(part.program, 81);
    expect(part.channel, 0);
    final back = withMidi(base, file);
    final ch = back.channels.single;
    expect(ch.name, 'Lead');
    expect(ch.instrument.patchName, 'Saw Lead');
    expect(back.pattern.notesOf(ch.id).map((n) => (n.start, n.length, n.key)), [(0, 480, 64), (480, 960, 67)]);
  });
}
