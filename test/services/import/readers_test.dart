import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/song_settings.dart';
import 'package:edner_records_6/services/import/ableton.dart';
import 'package:edner_records_6/services/import/bundle.dart';
import 'package:edner_records_6/services/import/dawproject.dart';
import 'package:edner_records_6/services/import/draft.dart';
import 'package:edner_records_6/services/import/fl_mobile.dart';
import 'package:edner_records_6/services/import/fl_studio.dart';
import 'package:edner_records_6/services/import/lmms.dart';
import 'package:edner_records_6/services/import/reaper.dart';
import 'package:edner_records_6/services/import/samples.dart';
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

    test('text of old versions is in one byte a letter', () {
      final old = FlpFile(version: '9.0.0')
        ..channel(0, type: 2, name: 'Caf\u00e9', plugin: '3x Osc')
        ..pattern(1, 'Intro', [(0, 96, 60, 0)])
        ..playlist([(0, 384, 20481, 0)], size: 32);
      final draft = readFlStudio(old.take(), folder: dir.path);
      expect([for (final c in draft.channels) c.name], ['Caf\u00e9']);
      expect(draft.patterns.single.name, 'Intro');
    });

    test('a preset of an instrument is a channel', () {
      final synth = FlpFile()..preset('3x Osc', '', instrument: true);
      final draft = readFlPreset(synth.take(), folder: dir.path, name: 'Warm Pad');
      final channel = finish(draft).project.channels.single;
      expect((channel.name, channel.instrument.isSynth), ('Warm Pad', true));
      expect(draft.master.effects, isEmpty);

      final sampler = FlpFile()..channel(3, name: 'Snare 4', sample: 'sn.wav', insert: 9);
      final made = finish(readFlPreset(sampler.take(), folder: dir.path)).project.channels.single;
      expect((made.name, made.sampleId, made.params.insert), ('Snare 4', 'file:${p.join(dir.path, 'sn.wav')}', 0));
    });

    test('a preset of effects goes to the master', () {
      final one = FlpFile()..preset('Fruity Reeverb 2', 'Hall', instrument: false);
      expect(readFlPreset(one.take(), folder: '').master.effects.single.kind, 'Nave');

      final rack = FlpFile()
        ..mixer([
          (
            name: 'Vocals',
            to: const {},
            slots: [
              ('Fruity Soft Clipper', i32([100, 160])),
              ('Fruity Reeverb 2', const <int>[]),
            ],
          ),
        ], const []);
      final draft = readFlPreset(rack.take(), folder: '');
      expect(draft.channels, isEmpty);
      expect(draft.master.name, 'Vocals');
      expect([for (final x in draft.master.effects) x.kind], ['Ceiling', 'Nave']);
    });

    test('a score has a part for each channel', () {
      final score = FlpFile()..pattern(1, 'x', [(0, 48, 60, 2), (96, 0, 64, 2), (0, 96, 40, 5)]);
      final song = readFlScore(score.take(), name: 'Chords');
      expect((song.ppq, song.name, song.parts.length), (96, 'Chords', 2));
      final [first, second] = song.parts;
      expect(
        [for (final n in first.notes) (n.start, n.length, n.key, n.velocity)],
        [(0, 48, 60, 100), (96, 24, 64, 100)],
      );
      expect(second.notes.single.key, 40);
      expect(() => readFlScore(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    });
  });

  group('FL Studio Mobile', () {
    test('a song', () {
      final voice = file('voice.wav', 3);
      final draft = readFlMobile(mobileFile(), folder: dir.path);
      final (:project, :song) = finish(draft);
      expect((song.tempo, song.beatsPerBar, song.beatUnit), (90, 3, 4));

      final bass = project.channels.firstWhere((c) => c.name == 'Bass');
      final kick = project.channels.firstWhere((c) => c.name == 'Boom');
      expect(project.channels, hasLength(2));
      expect(kick.sampleId, 'builtin:kick');
      expect(bass.instrument.isSynth, isTrue);

      // Its insert leads to the bus, the bus to the master.
      final own = project.mixer[bass.params.insert];
      expect(own.name, 'Bass');
      expect(own.volume, closeTo(unityVolume, 1e-6));
      expect(own.slots.nonNulls.single.spec.name, 'Nave');
      final bus = own.routes.single.to;
      expect(project.mixer[bus].name, 'Bus');
      expect(project.mixer[bus].volume, lessThan(unityVolume));
      expect(project.mixer[bus].routes.single.to, masterInsert);

      final parts = of(project, ClipKind.pattern)..sort((a, b) => a.start - b.start);
      expect([for (final c in parts) (c.start, c.length)], [(0, 3 * ppq), (3 * ppq, 3 * ppq)]);
      final beat = project.patternById(parts.first.patternId)!.notes[kick.id]!;
      expect([for (final n in beat) (n.start, n.key)], [(0, 60), (ppq, 60)], reason: 'and none for the empty pad');
      expect(beat.first.velocity, 1);
      expect(project.patternById(parts.last.patternId)!.notes[bass.id]!.single.key, 36);

      final sound = of(project, ClipKind.audio).single;
      expect((sound.sampleId, sound.start, sound.length), ('file:$voice', ppq, 2 * ppq));
      final curve = of(project, ClipKind.automation).single;
      expect(curve.target, insertTarget(bass.params.insert, 'vol'));
      expect(remarks(draft, RemarkKind.automation), {'Bass · LFO'});
    });

    test('damaged', () {
      final bytes = mobileFile();
      for (final cut in [2, 8, bytes.length ~/ 2, bytes.length - 3]) {
        expect(() => readFlMobile(Uint8List.sublistView(bytes, 0, cut), folder: ''), throwsFormatException);
      }
    });
  });

  group('DAWproject', () {
    String write(Uint8List bytes) => (File(p.join(dir.path, 'song.dawproject'))..writeAsBytesSync(bytes)).path;

    test('an arrangement', () {
      final media = p.join(dir.path, 'media');
      final draft = readDawProject(write(dawProjectFile()), mediaDir: media);
      final (:project, :song) = finish(draft);
      expect((song.tempo, song.beatsPerBar, song.beatUnit), (100, 3, 4));

      final lead = project.channels.single;
      expect(lead.name, 'Lead');
      expect(lead.instrument.plugin!.ref.id, 'ABCDEF019182FAEB4D65416253796E74');
      expect(lead.instrument.plugin!.state, isNotNull, reason: 'its settings wait for it');
      expect(remarks(draft, RemarkKind.missingPlugin), {'Big Synth'});

      final insert = project.mixer[lead.params.insert];
      expect(insert.pan, -0.5);
      final eq = insert.slots.nonNulls.single;
      expect(eq.spec.name, 'Contour');
      double value(String key) => eq.params[eq.spec.params.indexWhere((x) => x.key == key)];
      expect([value('b1On'), value('b1Type'), value('b1Freq')], [1, 3, 90]);
      expect([value('b2On'), value('b2Gain'), value('b2Q'), value('b3On')], [1, -4, 2, 0]);
      final room = [for (var i = 0; i < mixerInsertCount; i++) i].firstWhere((i) => project.mixer[i].name == 'Room');
      expect(insert.route(masterInsert), isNotNull);
      expect(insert.route(room)!.level, 0.5);

      final riff = of(project, ClipKind.pattern).single;
      expect((riff.start, riff.length), (3 * ppq, 8 * ppq));
      final pattern = project.patternById(riff.patternId)!;
      expect(pattern.lengthTicks, 4 * ppq, reason: 'it loops by itself');
      expect([for (final n in pattern.notes[lead.id]!) (n.start, n.key)], [(0, 60), (2 * ppq, 64)]);

      final loop = of(project, ClipKind.audio).single;
      expect((loop.start, loop.length, loop.mode), (0, 3 * ppq, StretchMode.stretch));
      expect(loop.timeRatio, closeTo(1.8, 1e-6), reason: 'three beats at 100 BPM out of one second');
      expect(loop.fadeIn, ppq ~/ 2);
      final sound = loop.sampleId!.substring(5);
      expect(p.isWithin(media, sound), isTrue);
      expect(File(sound).existsSync(), isTrue);

      final targets = {for (final c in of(project, ClipKind.automation)) c.target};
      expect(targets, {tempoTarget, insertTarget(lead.params.insert, 'vol')});
      expect(project.arrangement.markers.single.name, 'Verse');
      expect(remarks(draft, RemarkKind.sessionLeft), {'2'});
    });

    test('only scenes: they follow each other', () {
      final draft = readDawProject(write(dawProjectFile(arranged: false)), mediaDir: dir.path);
      final (:project, song: _) = finish(draft);
      final parts = of(project, ClipKind.pattern)..sort((a, b) => a.start - b.start);
      expect([for (final c in parts) (c.start, c.length)], [(0, 3 * ppq), (3 * ppq, 3 * ppq)]);
      expect([for (final m in project.arrangement.markers) m.name], ['One', 'Two']);
      expect(draft.remarks.any((r) => r.kind == RemarkKind.session), isTrue);
    });

    test('something else', () {
      expect(
        () => readDawProject(
          write(
            zipOf({
              'a.txt': [1],
            }),
          ),
          mediaDir: dir.path,
        ),
        throwsFormatException,
      );
    });
  });

  group('a ZIP file', () {
    bool isProject(String name) => name.endsWith('.flp');

    test('is looked into, and its project unpacked with its sounds', () {
      final zip = p.join(dir.path, 'My Tune.zip');
      File(zip).writeAsBytesSync(
        zipOf({
          'Tune/tune.flp': [1, 2],
          'Tune/sounds/kick.wav': wavOf(1),
          'Tune/readme.txt': [1],
          'Tune/Backup/tune (autosaved).flp': [1, 2, 3],
          '__MACOSX/._tune.flp': [1],
          '../outside.wav': wavOf(1),
        }),
      );
      expect(projectInZip(zip, isProject), 'Tune/tune.flp');
      final media = p.join(dir.path, 'media');
      final out = unpackProject(zip, media, isProject)!;
      expect(p.basename(out), 'tune.flp');
      expect(p.isWithin(media, out), isTrue);
      final here = [
        for (final f in Directory(dir.path).listSync(recursive: true))
          if (f is File) p.basename(f.path),
      ]..sort();
      expect(here, ['My Tune.zip', 'kick.wav', 'tune.flp']);
      expect(unpackProject(zip, media, isProject), out, reason: 'a second time finds them there');
    });

    test('without one, or none at all', () {
      final zip = p.join(dir.path, 'a.zip');
      File(zip).writeAsBytesSync(
        zipOf({
          'a.txt': [1],
        }),
      );
      expect(projectInZip(zip, isProject), isNull);
      File(zip).writeAsBytesSync([1, 2, 3]);
      expect(projectInZip(zip, isProject), isNull);
      expect(projectInZip(p.join(dir.path, 'gone.zip'), isProject), isNull);
    });
  });
}
