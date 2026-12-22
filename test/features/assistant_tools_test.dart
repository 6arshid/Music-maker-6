// What the AI does in a project: the tools of the assistant and of the MCP
// server.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/assistant/ai_prefs.dart';
import 'package:edner_records_6/features/assistant/assistant_tools.dart';
import 'package:edner_records_6/features/assistant/note_text.dart';
import 'package:edner_records_6/features/assistant/song_edits.dart';
import 'package:edner_records_6/features/assistant/tool_args.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/model/narration_mix.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_narration.dart';

void main() {
  late FakeNarration service;
  late Map<String, Uint8List> files;
  late FakeSounds sounds;
  late FakeEngineApi engine;
  late Directory recordings;
  late ProviderContainer c;

  Future<void> start([Map<String, Object> prefs = const {}]) async {
    recordings = await Directory.systemTemp.createTemp('mm6_recordings');
    final folder = recordings;
    addTearDown(() => folder.delete(recursive: true));
    SharedPreferences.setMockInitialValues({'settings.language': 'en', 'input.folder': recordings.path, ...prefs});
    sounds = FakeSounds();
    engine = FakeEngineApi();
    service = FakeNarration();
    files = {};
    final temp = '${Directory.systemTemp.path}/mm6_assistant_tests';
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        engineApiProvider.overrideWithValue(engine),
        soundMakerFactoryProvider.overrideWithValue((_) => sounds),
        appDirsProvider.overrideWithValue(AppDirs(support: temp, cache: temp, documents: temp)),
        ...narrationOverrides(service, FakeHost(), files: files),
      ],
    );
    addTearDown(c.dispose);
  }

  setUp(start);

  Project p() => c.read(projectProvider);
  ProjectNotifier pn() => c.read(projectProvider.notifier);
  TransportState ts() => c.read(transportProvider);

  Future<String> ok(String tool, [Map<String, Object?> args = const {}]) async {
    final a = await c.read(assistantToolsProvider).call(tool, args);
    expect(a.isError, isFalse, reason: a.text);
    return a.text;
  }

  Future<String> wrong(String tool, [Map<String, Object?> args = const {}]) async {
    final before = p();
    final a = await c.read(assistantToolsProvider).call(tool, args);
    expect(a.isError, isTrue, reason: a.text);
    expect(p(), same(before), reason: 'nothing is half done');
    return a.text;
  }

  Future<Map<String, Object?>> read(String tool, [Map<String, Object?> args = const {}]) async =>
      jsonDecode(await ok(tool, args)) as Map<String, Object?>;

  group('notes as text', () {
    test('pitches by name or number', () {
      expect(
        [
          for (final t in ['C4', 'c4', '60', 'C#4', 'Db4', 'Bb2', 'C-1', 'G9']) parsePitch(t),
        ],
        [
          60, 60, 60, 61, 61, 46, 0, 127, //
        ],
      );
      for (final t in ['H4', 'C', '128', 'C10', '']) {
        expect(() => parsePitch(t), throwsA(isA<ToolError>()), reason: t);
      }
      expect(pitchName(61), 'C#4');
    });

    test('there and back again', () {
      const text = '0 C4+E4+G4 8 70, 8.5 A3 4 100';
      final notes = parseNotes(text, 16);
      expect(
        [for (final n in notes) (n.start, n.length, n.key)],
        [
          (0, 8 * stepTicks, 60),
          (0, 8 * stepTicks, 64),
          (0, 8 * stepTicks, 67),
          ((8.5 * stepTicks).round(), 4 * stepTicks, 57),
        ],
      );
      expect(parseNotes(writeNotes(notes), 16), notes);
    });

    test('mistakes are explained', () {
      for (final (text, says) in [
        ('0', 'not a note'),
        ('16 C4', 'outside'),
        ('0 C4 0', 'no length'),
        ('0 C4 x', 'not a number'),
        ('0 C4 1 900', 'velocity'),
      ]) {
        expect(
          () => parseNotes(text, 16),
          throwsA(isA<ToolError>().having((e) => e.message, 'message', contains(says))),
          reason: text,
        );
      }
    });

    test('a grid fills the pattern', () {
      final hits = parseGrid('x---', 16);
      expect([for (final n in hits) n.start ~/ stepTicks], [0, 4, 8, 12]);
      final loud = parseGrid('X-x-o---', 8);
      expect(loud[0].velocity, greaterThan(loud[1].velocity));
      expect(loud[1].velocity, greaterThan(loud[2].velocity));
      expect(() => parseGrid('x--?', 16), throwsA(isA<ToolError>()));
    });
  });

  group('a song', () {
    test('from nothing to an arrangement, and all the way back', () async {
      await ok('clear_song');
      expect(p().channels, isEmpty);
      await ok('set_song', {'tempo': 86, 'time_signature': '4/4', 'swing': 20, 'limiter': true});
      expect((ts().tempo, p().swing), (86, 0.2));
      expect(p().mixer[0].slots.whereType<EffectSlot>().map((s) => s.kind), contains(FxKind.ceiling));

      final added = await ok('add_channels', {
        'channels': [
          {'name': 'Kick', 'sound': 'drum:kick', 'volume': 80},
          {'name': 'Keys', 'sound': 'orbit:Electric Piano', 'reverb': 25, 'pan': -10},
          {'name': 'Bass', 'sound': 'trio:Sub Bass'},
        ],
      });
      final [kick, keys, bass] = [for (final x in p().channels) x.id];
      expect(added, allOf(contains('Kick = channel $kick'), contains('Bass = channel $bass')));
      expect(p().channelById(keys)!.params.pan, closeTo(-0.1, 1e-9));
      expect(p().channelById(keys)!.params.insert, greaterThan(0), reason: 'it has a way to the reverb');

      await ok('write_pattern', {
        'name': 'Groove',
        'bars': 2,
        'parts': [
          {'channel': kick, 'grid': 'X---x---'},
          {'channel': keys, 'notes': '0 C4+E4+G4 8 70, 16 A3+C4+E4 8 66'},
        ],
      });
      final groove = p().patterns.last;
      expect((groove.name, groove.steps), ('Groove', 32));
      expect(groove.notesOf(kick), hasLength(8));
      expect(groove.notesOf(keys), hasLength(6));

      final report = await ok('arrange', {
        'clips': [
          {'pattern': groove.id, 'start_bar': 1, 'bars': 8},
        ],
        'markers': [
          {'bar': 1, 'name': 'Intro'},
        ],
      });
      expect(report, contains('8 bars'));
      expect(p().arrangement.clips, hasLength(4));
      expect(ts().songMode, isTrue, reason: 'Play plays the song now');

      final seen = await read('get_project');
      expect(seen['tempo'], 86);
      expect(seen['time_signature'], '4/4');
      expect(seen['length_bars'], 8);
      expect((seen['playlist']! as List).single, {'pattern': groove.id, 'track': 1, 'start_bar': 1, 'bars': 8});
      expect((seen['markers']! as List).single, containsPair('name', 'Intro'));
      final notes = await read('get_pattern', {'pattern': groove.id});
      expect((notes['parts']! as List).last, containsPair('notes', contains('C4+E4+G4')));

      // Each tool is one step back, and nothing is lost on the way.
      expect(pn().history.undoLabel, 'AI: Arrange the song');
      final first = Project.initial();
      while (pn().undo()) {}
      expect(p().channels.length, first.channels.length);
      expect(p().arrangement.clips, isEmpty);
    });

    test('every sound that is offered can be used', () async {
      for (final sound in assistantSounds) {
        await ok('add_channels', {
          'channels': [
            {'name': sound, 'sound': sound},
          ],
        });
        expect(soundOf(p().channels.last), sound);
        pn().undo();
      }
      expect(
        await wrong('add_channels', {
          'channels': [
            {'name': 'x', 'sound': 'drum:gong'},
          ],
        }),
        allOf(contains('drum:kick'), contains('gong')),
      );
    });

    test('changing a pattern leaves the other channels alone', () async {
      final [a, b, ...] = [for (final x in p().channels) x.id];
      await ok('write_pattern', {
        'parts': [
          {'channel': a, 'grid': 'x---'},
          {'channel': b, 'grid': '--x-'},
        ],
      });
      final id = p().patterns.last.id;
      await ok('write_pattern', {
        'pattern': id,
        'parts': [
          {'channel': a, 'notes': ''},
        ],
      });
      expect(p().patternById(id)!.notesOf(a), isEmpty);
      expect(p().patternById(id)!.notesOf(b), hasLength(4));
      expect(p().patterns.where((x) => x.id == id), hasLength(1));
    });

    test('ids that are not there are answered with those that are', () async {
      expect(await wrong('get_pattern', {'pattern': 999}), contains('${p().patterns.single.id}'));
      expect(
        await wrong('write_pattern', {
          'parts': [
            {'channel': 999, 'grid': 'x'},
          ],
        }),
        contains('${p().channels.first.id}'),
      );
      await wrong('arrange', {
        'clips': [
          {'pattern': 999, 'start_bar': 1},
        ],
      });
      await wrong('set_channels', {
        'channels': [
          {'channel': p().channels.first.id, 'volume': 10},
          {'channel': 999, 'volume': 10},
        ],
      });
      await wrong('delete_items', {
        'channels': [999],
      });
      expect(await wrong('write_pattern', {'parts': 'x'}), contains('"parts" must be a list'));
      expect(await wrong('set_song', {'time_signature': '5/7'}), contains('4/4'));
      expect(await wrong('set_song', {'tempo': 9000}), contains('between 20 and 400'));
      expect(await wrong('fly'), contains('no tool'));
    });

    test('playing and stopping', () async {
      await wrong('play', {'what': 'song'});
      await ok('play', {'pattern': p().patterns.single.id});
      expect((ts().playing, ts().songMode), (true, false));
      await ok('arrange', {
        'clips': [
          {'pattern': p().patterns.single.id, 'start_bar': 1},
        ],
      });
      expect(ts().songMode, isFalse, reason: 'what plays goes on playing');
      await ok('play', {'what': 'song', 'from_bar': 1});
      expect((ts().playing, ts().songMode), (true, true));
      await ok('stop');
      expect(ts().playing, isFalse);
      c.read(transportProvider.notifier).toggleRecord();
      expect((await c.read(assistantToolsProvider).call('play', {})).text, contains('recording'));
    });

    test('the names of files are told, not where they are', () async {
      pn().addChannel(sampleId: r'file:C:\Users\someone\Secret folder\boom.wav', name: 'Boom');
      final text = await ok('get_project');
      expect(text, contains('boom.wav'));
      expect(text, isNot(contains('someone')));
      expect(text, isNot(contains('Secret folder')));
    });
  });

  group('narration', () {
    test('written, spoken and placed, with the music out of its way', () async {
      await ok('write_narration', {
        'lines': ['Welcome to the show.', 'Let us begin.'],
      });
      expect(c.read(narrationPrefsProvider).enabled, isTrue, reason: 'the user sees its panel');
      final [a, b] = [for (final l in p().narration.lines) l.id];
      final report = await read('speak_narration', {'language': 'en', 'voice': 'bahar', 'from_bar': 3});
      expect(
        [for (final r in service.requests) (r.text, r.voiceId, r.language)],
        [
          ('Welcome to the show.', 'p-1', NarrationLanguage.english),
          ('Let us begin.', 'p-1', NarrationLanguage.english),
        ],
      );
      final lines = (report['lines']! as List).cast<Map<String, Object?>>();
      expect([for (final l in lines) l['line']], [a, b]);
      expect(lines.first['seconds'], 2);
      expect(lines.first['at_bar'], 3);
      expect(lines.last['at_bar'], greaterThan(lines.first['ends_at_bar']! as num));
      expect(narratorTrack(p()), isNotNull);
      expect(ts().songMode, isTrue);

      // Asked again, nothing is paid for twice.
      await wrong('speak_narration');
      expect(service.requests, hasLength(2));

      await ok('duck_music', {'on': true, 'amount_db': 12});
      expect(duckingOn(p()), isTrue);
      expect(duckDepthOf(p()), 12);
      expect((await read('get_project'))['ducking'], isTrue);
    });

    test('a line can be moved without being spoken again', () async {
      await ok('write_narration', {
        'lines': ['One.'],
      });
      await ok('speak_narration');
      final id = p().narration.lines.single.id;
      await ok('speak_narration', {
        'lines': [
          {'line': id, 'at_bar': 5},
        ],
      });
      expect(service.requests, hasLength(1));
      expect(placedClips(p(), p().narration.line(id)!).single.start, 4 * ts().ticksPerBar);
      final steps = pn().history.undoLabel;
      pn().undo();
      expect(steps, 'AI: Speak the narration');
      expect(placedClips(p(), p().narration.line(id)!).single.start, 0, reason: 'one step moves it back');
    });

    test('what fails is told, the rest is there', () async {
      await ok('write_narration', {
        'lines': ['Good.', 'Bad.'],
      });
      final speak = service.speak;
      service.speak = (r, cancel, progress) => r.text == 'Bad.'
          ? throw const NarrationException(NarrationErrorKind.rejected, 'No such word')
          : speak(r, cancel, progress);
      final report = await read('speak_narration');
      final lines = (report['lines']! as List).cast<Map<String, Object?>>();
      expect(lines.first.containsKey('failed'), isFalse);
      expect(lines.last['failed'], contains('No such word'));
    });

    test('stopping stops the speech too', () async {
      await ok('write_narration', {
        'lines': ['One.', 'Two.'],
      });
      SlowSpeech(service);
      final cancel = AiCancel();
      final answer = c.read(assistantToolsProvider).call('speak_narration', {}, cancel: cancel);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(service.requests, hasLength(1));
      cancel.cancel();
      expect((await answer).isError, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(service.requests, hasLength(1), reason: 'the second never starts');
      expect(c.read(narrationJobsProvider), isEmpty);
    });

    test('VoiceStudio is not started without the user', () async {
      service.now = NarrationStatus.offline;
      await ok('write_narration', {
        'lines': ['One.'],
      });
      final answer = await c.read(assistantToolsProvider).call('speak_narration', {});
      expect(answer.isError, isTrue);
      expect(answer.text, allOf(contains('VoiceStudio is not running'), contains('API key')));
    });

    test('the first time, the voices of a service with a key are taken', () async {
      await start({'ai.gemini.apiKey': 'g-key-123456'});
      await ok('write_narration', {
        'lines': ['One.'],
      });
      expect(c.read(narrationPrefsProvider).cloud, AiService.gemini);
      expect(
        (await c.read(assistantToolsProvider).call('list_voices', {'service': 'grok'})).text,
        contains('no API key for Grok'),
      );
      expect(c.read(narrationPrefsProvider).cloud, AiService.gemini, reason: 'it stays with what works');
      expect(
        (await c.read(assistantToolsProvider).call('list_voices', {'service': 'claude'})).text,
        contains('no voices'),
      );
      final list = await read('list_voices');
      expect(list['services_with_key'], ['gemini']);
      expect(jsonEncode(list), isNot(contains('g-key-123456')));
    });

    test('unless the user chose already', () async {
      await start({'ai.gemini.apiKey': 'g-key-123456', 'narration.enabled': true});
      await ok('write_narration', {
        'lines': ['One.'],
      });
      expect(c.read(narrationPrefsProvider).cloud, isNull);
    });
  });

  group('recordings of ElevenLabs', () {
    const withKey = {'ai.elevenlabs.apiKey': 'el-key-123456'};
    Future<ToolAnswer> make(Map<String, Object?> args, {AiCancel? cancel}) =>
        c.read(assistantToolsProvider).call('make_audio', args, cancel: cancel);

    test('a song lands on the playlist, and its file is kept', () async {
      await start(withKey);
      engine.loadedSeconds = 8;
      final a = await read('make_audio', {
        'kind': 'music',
        'description': 'a folk song, 120 BPM',
        'seconds': 8,
        'vocals': true,
        'at_bar': 3,
        'name': r'..\..\My: song?',
      });
      expect(sounds.asked, ['music|a folk song, 120 BPM|8.0|true']);
      final clip = p().arrangement.clips.single;
      expect((clip.kind, clip.start), (ClipKind.audio, 2 * ts().ticksPerBar));
      expect(a, containsPair('at_bar', 3));
      expect(a['seconds'], 8);
      expect(ts().songMode, isTrue);
      final file = recordings.listSync().single;
      expect(file.path, endsWith('My song.mp3'), reason: 'it cannot leave its folder');

      // A second one plays beside the first; then the first goes.
      await ok('make_audio', {'kind': 'sound_effect', 'description': 'rain', 'loop': true, 'at_bar': 3});
      expect({for (final x in p().arrangement.clips) x.trackId}, hasLength(2));
      final seen = await read('get_project');
      expect((seen['audio_clips']! as List).first, containsPair('clip', clip.id));
      await ok('delete_items', {
        'audio_clips': [clip.id],
      });
      expect(p().arrangement.clips, hasLength(1));
      expect(file.existsSync(), isTrue);
      while (pn().undo()) {}
      expect(p().arrangement.clips, isEmpty);
    });

    test('without its key nothing is asked for', () async {
      expect((await make({'kind': 'music', 'description': 'x'})).text, contains('no API key for ElevenLabs'));
      expect(sounds.asked, isEmpty);
    });

    test('mistakes cost nothing', () async {
      await start(withKey);
      await wrong('make_audio', {'kind': 'video', 'description': 'x'});
      await wrong('make_audio', {'kind': 'music'});
      expect(await wrong('make_audio', {'kind': 'music', 'description': 'x', 'seconds': 1}), contains('3 and 600'));
      await wrong('make_audio', {'kind': 'sound_effect', 'description': 'x', 'seconds': 31});
      expect(sounds.asked, isEmpty);
    });

    test('a refusal is told; stopping and another project leave this one alone', () async {
      await start(withKey);
      sounds.make = (_) => throw const AiException(AiErrorKind.rejected, 'Suggested instead: a ballad');
      expect(await wrong('make_audio', {'kind': 'music', 'description': 'x'}), contains('a ballad'));
      final cancel = AiCancel();
      sounds.make = (stop) async {
        await stop!.whenCancelled;
        throw const AiException(AiErrorKind.cancelled);
      };
      final answer = make({'kind': 'music', 'description': 'x'}, cancel: cancel);
      cancel.cancel();
      expect((await answer).text, contains('Stopped'));
      expect(recordings.listSync(), isEmpty);
      sounds.make = (_) async {
        pn().replace(Project.initial());
        return Uint8List.fromList('ID3'.codeUnits);
      };
      expect((await make({'kind': 'music', 'description': 'x'})).text, contains('another project'));
      expect(p().arrangement.clips, isEmpty);
      expect(recordings.listSync(), hasLength(1), reason: 'it was paid for');
    });

    test('its voices are taken first', () async {
      await start({...withKey, 'ai.gemini.apiKey': 'g-key-123456'});
      await ok('write_narration', {
        'lines': ['One.'],
      });
      expect(c.read(narrationPrefsProvider).cloud, AiService.elevenlabs);
    });
  });

  group('what the services are told', () {
    test('every tool has a name, a description and simple parameters', () {
      final specs = c.read(assistantToolsProvider).specs;
      expect({for (final s in specs) s.name}, hasLength(specs.length));
      void look(Object? schema, String where) {
        if (schema is! Map) return;
        for (final bad in const ['anyOf', 'oneOf', r'$ref', 'additionalProperties']) {
          expect(schema.containsKey(bad), isFalse, reason: '$where: not every service takes $bad');
        }
        if (schema['type'] == 'array') expect(schema['items'], isNotNull, reason: where);
        final known = schema['properties'];
        if (known is Map) {
          for (final r in schema['required'] as List? ?? const []) {
            expect(known.containsKey(r), isTrue, reason: '$where: $r');
          }
          known.forEach((k, v) => look(v, '$where.$k'));
        }
        look(schema['items'], '$where[]');
      }

      for (final s in specs) {
        expect(s.name, matches(r'^[a-z_]{3,40}$'));
        expect(s.description.length, greaterThan(10));
        expect(s.parameters['type'], 'object');
        look(s.parameters, s.name);
        expect(jsonDecode(jsonEncode(s.parameters)), s.parameters);
      }
    });
  });
}
