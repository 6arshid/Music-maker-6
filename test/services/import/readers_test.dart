import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/song_settings.dart';
import 'package:music_maker_6/services/import/ableton.dart';
import 'package:music_maker_6/services/import/draft.dart';
import 'package:music_maker_6/services/import/fl_studio.dart';
import 'package:music_maker_6/services/import/lmms.dart';
import 'package:music_maker_6/services/import/reaper.dart';
import 'package:music_maker_6/services/import/samples.dart';
import 'package:path/path.dart' as p;

import '../../helpers/foreign_files.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mm6_import'));
  tearDown(() => dir.deleteSync(recursive: true));

  String file(String name, double seconds) => (File(p.join(dir.path, name))..writeAsBytesSync(wavOf(seconds))).path;

  ({Project project, SongSettings song}) finish(DraftSong draft) {
    draft.fit({for (final id in draft.unmeasured) id: ?secondsOf(id)});
    final made = draft.finish(names: names, find: (_) => null);
    // It can be saved and opened again.
    final again = Project.fromJson(jsonDecode(jsonEncode(made.project.toJson())) as Map<String, dynamic>);
    expect(jsonEncode(again.toJson()), jsonEncode(made.project.toJson()));
    return made;
  }

  Set<String> remarks(DraftSong d, RemarkKind kind) => {
    for (final r in d.remarks)
      if (r.kind == kind) r.by.isEmpty ? r.name : '${r.name} → ${r.by}',
  };

  List<Clip> of(Project x, ClipKind kind) => x.arrangement.clips.where((c) => c.kind == kind).toList();

  group('LMMS', () {
    for (final packed in [false, true]) {
      test(packed ? 'a compressed project' : 'a project', () {
        final voice = file('voice.wav', 4);
        final draft = readLmms(lmmsFile(packed: packed), folder: dir.path);
        final (:project, :song) = finish(draft);
        expect((song.tempo, song.beatsPerBar, song.beatUnit), (100, 3, 4));

        final kick = project.channels.firstWhere((c) => c.name == 'Kick');
        final bass = project.channels.firstWhere((c) => c.name == 'Bass');
        expect(kick.sampleId, 'builtin:kick');
        expect(kick.params.oneShot, isTrue, reason: 'it only plays steps');
        expect(bass.instrument.kind, InstrumentKind.trio);
        expect(bass.params.pan, -0.5);
        expect(bass.params.volume, closeTo(0.64, 1e-6), reason: 'knob of a gain of 0.64');

        // Its effect sits on an insert of its own, which leads to "Low".
        final own = project.mixer[bass.params.insert];
        expect(own.slots.nonNulls.single.spec.name, 'Nave');
        expect(own.slots.nonNulls.single.mix, 0.4);
        final low = project.mixer[own.routes.single.to];
        expect(low.name, 'Low');
        expect(low.volume, closeTo(0.5657, 1e-3));

        final patterns = of(project, ClipKind.pattern);
        final line = patterns.firstWhere((c) => c.start == 4 * ppq);
        expect(line.length, 3 * ppq);
        final notes = project.patternById(line.patternId)!.notes[bass.id]!;
        expect([for (final n in notes) (n.start, n.length, n.key)], [(0, ppq, 45), (ppq, ppq ~/ 2, 52)]);
        expect(notes[1].velocity, closeTo(notes[0].velocity / 2, 1e-6));
        expect(notes[1].pan, 1);
        final beat = patterns.firstWhere((c) => c.start == 0);
        expect(beat.length, 6 * ppq);
        expect(project.patternById(beat.patternId)!.notes[kick.id], hasLength(2));

        final sound = of(project, ClipKind.audio).single;
        expect(sound.sampleId, 'file:$voice');
        expect((sound.start, sound.length), (3 * ppq, 2 * ppq));
        expect(sound.sourceOffset, closeTo(0.6, 1e-9), reason: 'one beat at 100 BPM');

        final moving = of(project, ClipKind.automation).single;
        expect(moving.target, channelTarget(bass.id, 'vol'));
        expect(moving.points.first.value, closeTo(0.8, 1e-6));
        expect(moving.points.last.value, 0);
        expect(remarks(draft, RemarkKind.sound), {'kick01.ogg → kick'});
      });
    }

    test('something else', () {
      expect(() => readLmms(utf8.encode('<html></html>'), folder: ''), throwsFormatException);
      expect(() => readLmms(Uint8List(0), folder: ''), throwsA(anything));
    });
  });

  group('REAPER', () {
    test('a project', () {
      final tone = file('tone.wav', 2);
      final draft = readReaper(reaperFile(), folder: dir.path);
      final (:project, :song) = finish(draft);
      expect(song.tempo, 150);
      expect(project.mixer[0].volume, closeTo(0.5657, 1e-3));
      expect(project.arrangement.markers.single.tick, 8 * ppq);
      expect(project.arrangement.markers.single.name, 'Verse one');

      final band = project.mixer[1], lead = project.mixer[2];
      expect((band.name, lead.name), ('Band', 'Lead'));
      expect(lead.routes.single.to, 1, reason: 'a folder is where its tracks go');
      expect(lead.pan, -0.25);
      expect(band.slots.nonNulls.single.spec.name, 'Contour');

      final [synth, cues] = project.channels;
      expect(cues.params.mute, isTrue, reason: 'nothing played it there either');
      expect(remarks(draft, RemarkKind.silent), {'Cues'});
      final use = synth.instrument.plugin!;
      expect(
        (use.ref.format, use.ref.id, use.name, use.vendor),
        ('vst3', '00112233445566778899AABBCCDDEEFF', 'Thing', 'Maker'),
      );
      expect(remarks(draft, RemarkKind.missingPlugin), {'Thing'});

      final part = of(project, ClipKind.pattern).firstWhere((c) => c.start > 0);
      expect((part.start, part.length), (4 * ppq, 4 * ppq), reason: 'it repeats to the end of the item');
      final pattern = project.patternById(part.patternId)!;
      expect(pattern.steps, 8);
      expect([for (final n in pattern.notes[synth.id]!) (n.start, n.length, n.key)], [(0, 480, 60), (480, 480, 64)]);

      final sound = of(project, ClipKind.audio).single;
      expect(sound.sampleId, 'file:$tone');
      expect((sound.start, sound.length), (0, 8 * ppq));
      expect((sound.sourceOffset, sound.timeRatio, sound.pitch, sound.mode), (0.25, 2, 2, StretchMode.stretch));
      expect(sound.gainDb, closeTo(-6.02, 0.01));
      expect(sound.fadeIn, 240);
    });

    test('a tempo that changes bends time', () {
      final map = TempoMap(120, [(0, 120, false), (2, 60, false)]);
      expect(map.tick(2), 4 * ppq);
      expect(map.tick(3), 5 * ppq);
      final glide = TempoMap(120, [(0, 60, true), (2, 120, false)]);
      expect(glide.tick(2), 3 * ppq, reason: '90 BPM on average');
    });
  });

  group('Ableton Live', () {
    test('an arrangement', () {
      final loop = file('loop.wav', 8);
      final draft = readAbleton(abletonFile(), folder: dir.path);
      final (:project, :song) = finish(draft);
      expect((song.tempo, song.beatsPerBar, song.beatUnit), (90, 4, 4));
      final keys = project.channels.single;
      expect(keys.name, 'Keys');
      expect(keys.instrument.isSynth, isTrue);
      expect(keys.params.volume, lessThan(0.6), reason: 'ours are louder by themselves');
      expect(remarks(draft, RemarkKind.replaced), containsAll(['Operator → Orbit · FM Bass', 'Reverb → Nave']));

      final insert = project.mixer[keys.params.insert];
      expect(insert.pan, 0.2);
      expect(insert.slots.nonNulls.single.spec.name, 'Ember');
      expect(insert.slots.nonNulls.single.enabled, isFalse);
      final send = insert.routes.firstWhere((r) => r.to != 0);
      expect(project.mixer[send.to].name, 'Room');
      expect(send.level, 0.25);

      final part = of(project, ClipKind.pattern).single;
      expect((part.start, part.length), (4 * ppq, 8 * ppq));
      final pattern = project.patternById(part.patternId)!;
      expect(pattern.steps, 16);
      expect(pattern.notes[keys.id]!.single.key, 60, reason: 'the other note is switched off');

      // A second to a beat, in a song with ninety of them a minute.
      final sound = of(project, ClipKind.audio).single;
      expect(sound.sampleId, 'file:$loop');
      expect(sound.mode, StretchMode.stretch);
      expect(sound.timeRatio, closeTo(60 / 90, 1e-6));
      expect((sound.start, sound.length), (0, 8 * ppq));

      final moving = of(project, ClipKind.automation).single;
      expect(moving.target, insertTarget(keys.params.insert, 'vol'));
      expect([for (final x in moving.points) x.tick], [0, 8 * ppq]);
    });

    test('only a session: its scenes follow each other', () {
      final draft = readAbleton(abletonFile(session: true), folder: dir.path);
      final (:project, song: _) = finish(draft);
      expect(of(project, ClipKind.pattern).single.start, 0);
      expect(draft.remarks.any((r) => r.kind == RemarkKind.session), isTrue);
    });
  });

  group('FL Studio', () {
    FlpFile song({bool licensed = true, double tempo = 120}) => FlpFile(licensed: licensed, tempo: tempo)
      ..channel(0, name: 'Kick', sample: r'%FLStudioFactoryData%/Data/Patches/Packs/Drums/Kick.wav', insert: 1)
      ..channel(1, type: 2, name: 'Lead', plugin: '3x Osc', insert: 2, pan: 0, volume: 12800)
      ..channel(2, type: 4, name: 'Loop', sample: 'loop.wav', insert: 2)
      ..pattern(1, 'Beat', [(0, 0, 60, 0), (96, 0, 60, 0), (0, 48, 64, 1)])
      ..playlist([(0, 384, 20481, 0), (384, 192, 2, 1)], offsets: {1: 500})
      ..mixer(
        [
          (name: '', to: const {}, slots: const []),
          (
            name: 'Drums',
            to: const {0},
            slots: [
              ('Fruity Soft Clipper', i32([100, 160])),
            ],
          ),
          (name: 'Music', to: const {1}, slots: const []),
        ],
        // The fader of "Music" at its top.
        [(192, 0x2000 + 2 * 64, 16000)],
      );

    test('a project', () {
      final loop = file('loop.wav', 4);
      final draft = readFlStudio(song().take(), folder: dir.path);
      final (project: project, song: s) = finish(draft);
      expect(s.tempo, 120);
      expect([for (final c in project.channels) c.name], ['Kick', 'Lead']);
      final [kick, lead] = project.channels;
      expect(kick.sampleId, 'builtin:kick');
      expect(kick.params.volume, closeTo(10000 / 12800, 1e-6), reason: 'the knob stands where it stood');
      expect(lead.params.pan, -1);
      expect(lead.instrument.isSynth, isTrue);
      expect(kick.params.insert, 1);
      expect(project.mixer[1].slots.nonNulls.single.spec.name, 'Ceiling');
      expect(project.mixer[1].routes.single.to, 0);
      expect(project.mixer[2].routes.single.to, 1);
      expect(project.mixer[2].volume, greaterThan(0.8));

      final part = of(project, ClipKind.pattern).single;
      expect((part.start, part.length), (0, 4 * ppq));
      final pattern = project.patternById(part.patternId)!;
      expect(pattern.name, 'Beat');
      expect([for (final n in pattern.notes[kick.id]!) n.start], [0, ppq]);
      expect(pattern.notes[lead.id]!.single.length, ppq ~/ 2);

      final sound = of(project, ClipKind.audio).single;
      expect(sound.sampleId, 'file:$loop');
      expect((sound.start, sound.length, sound.sourceOffset), (4 * ppq, 2 * ppq, 0.5));
      expect(project.arrangement.tracks.firstWhere((t) => t.id == sound.trackId).insert, 2);
      expect(remarks(draft, RemarkKind.sound), {'Kick.wav → kick'});
      expect(remarks(draft, RemarkKind.replaced), contains('Fruity Soft Clipper → Ceiling'));
    });

    test('one a trial has locked says so', () {
      expect(
        () => readFlStudio(song(licensed: false, tempo: 123456).take(), folder: ''),
        throwsA(isA<LockedProject>()),
      );
      // Others of a trial are readable.
      readFlStudio(song(licensed: false).take(), folder: dir.path);
    });

    test('damaged', () {
      final bytes = song().take();
      for (final cut in [10, 30, bytes.length ~/ 2, bytes.length - 3]) {
        expect(() => readFlStudio(Uint8List.sublistView(bytes, 0, cut), folder: ''), throwsFormatException);
      }
    });
  });
}
