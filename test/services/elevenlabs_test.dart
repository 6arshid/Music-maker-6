// ElevenLabs: its key, voices, music and sound effects, against a server on
// this computer that answers like it.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/narration.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:edner_records_6/services/ai/elevenlabs.dart';
import 'package:edner_records_6/services/narration/cloud_voices.dart';
import 'package:edner_records_6/services/narration/narration_provider.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_voicestudio.dart' show Reply, testWav;

const key = 'sk_test_1234567890abcdef';

void main() {
  late FakeAiServer server;
  setUp(() async {
    server = await FakeAiServer.start();
    addTearDown(server.close);
  });

  Future<AiException> failure(Future<Object?> f) async {
    try {
      await f;
    } on AiException catch (e) {
      return e;
    }
    fail('it did not fail');
  }

  Reply error(int status, String code, String message, [Map<String, Object?>? data]) => Reply.json(status, {
    'detail': {'type': 'x', 'code': code, 'status': code, 'message': message, 'data': ?data},
  });
  final mp3 = Uint8List.fromList([...'ID3'.codeUnits, ...List.filled(100, 7)]);
  Reply sound(List<int> bytes) => Reply(200, bytes, type: 'audio/mpeg');

  ElevenLabsSounds sounds() {
    final s = ElevenLabsSounds(key, base: server.base);
    addTearDown(s.close);
    return s;
  }

  test('the key goes in its own header and is checked for free', () async {
    server.replies.add(Reply.json(200, {'voices': <Object?>[], 'has_more': false}));
    final c = createAiClient(AiService.elevenlabs, key, base: server.base);
    addTearDown(c.close);
    expect((await c.models()).single.id, 'eleven_v4');
    expect(server.seen.single.method, 'GET');
    expect(server.seen.single.headers['xi-api-key'], key);
    expect(server.seen.single.headers.containsKey('authorization'), isFalse);
    expect(AiService.elevenlabs.chats, isFalse);
  });

  test('what its errors mean', () async {
    final c = createAiClient(AiService.elevenlabs, key, base: server.base, retryWait: Duration.zero);
    addTearDown(c.close);
    for (final (reply, kind) in [
      (error(401, 'invalid_api_key', 'No.'), AiErrorKind.unauthorized),
      (error(401, 'quota_exceeded', 'Too few credits.'), AiErrorKind.noCredit),
      (error(402, 'insufficient_credits', 'Too few credits.'), AiErrorKind.noCredit),
      // The key is right; it is the plan, or what the key may do.
      (error(403, 'subscription_required', 'Upgrade.'), AiErrorKind.rejected),
      (error(403, 'insufficient_permissions', 'Missing voices_read.'), AiErrorKind.rejected),
      (error(429, 'concurrent_limit_exceeded', 'Later.'), AiErrorKind.busy),
    ]) {
      server.replies
        ..clear()
        ..add(reply);
      final e = await failure(c.models());
      expect(e.kind, kind, reason: utf8.decode(reply.body));
      expect(e.message, isNotEmpty);
    }
    server.replies
      ..clear()
      ..add(
        Reply.json(422, {
          'detail': [
            {
              'loc': ['body'],
              'msg': 'Field required',
              'type': 'missing',
            },
          ],
        }),
      );
    expect((await failure(c.models())).message, 'Field required');
  });

  group('voices', () {
    CloudVoices voices() {
      final v = createCloudVoices(AiService.elevenlabs, key, base: server.base);
      addTearDown(v.close);
      return v;
    }

    Map<String, Object?> voice(String id, String name, [String? language]) => {
      'voice_id': id,
      'name': name,
      'labels': {'language': ?language},
    };

    test('all pages of them; it takes no speed', () async {
      server.replies.addAll([
        Reply.json(200, {
          'voices': [voice('v1', 'Roya', 'fa')],
          'has_more': true,
          'next_page_token': 'a+b',
        }),
        Reply.json(200, {
          'voices': [voice('v2', 'Adam')],
          'has_more': false,
          'next_page_token': null,
        }),
      ]);
      final c = await voices().catalog();
      expect([for (final v in c.voices) (v.id, v.name, v.language)], [('v1', 'Roya', 'fa'), ('v2', 'Adam', '')]);
      expect(server.seen.last.uri.queryParameters['next_page_token'], 'a+b');
      expect(c.supportsSpeed, isFalse);
      expect(c.speaks(NarrationLanguage.persian), isTrue);
    });

    test('speaks Persian with the chosen voice', () async {
      server.replies.addAll([
        Reply.json(200, {
          'voices': [voice('v1', 'Roya'), voice('v2', 'Adam')],
          'has_more': false,
        }),
        Reply.wav(testWav(seconds: 1)),
      ]);
      // Also before anybody asked for the list.
      final audio = await voices().synthesize(
        const NarrationRequest(text: 'سلام', voiceId: 'v2', language: NarrationLanguage.persian),
      );
      expect(audio.seconds, closeTo(1, 0.01));
      final asked = server.seen.last;
      expect(asked.uri.path, '/v1/text-to-speech/v2');
      expect(asked.uri.queryParameters['output_format'], 'wav_24000');
      expect(server.body(1), {'text': 'سلام', 'model_id': 'eleven_v4', 'language_code': 'fa'});
    });

    test('an account without voices says so', () async {
      server.replies.add(Reply.json(200, {'voices': <Object?>[], 'has_more': false}));
      await expectLater(
        voices().synthesize(const NarrationRequest(text: 'Hi')),
        throwsA(isA<NarrationException>().having((e) => e.message, 'message', contains('no voice'))),
      );
    });
  });

  group('recordings', () {
    test('music: as long as asked, without singing unless wanted', () async {
      server.replies.add(sound(mp3));
      expect(await sounds().music('calm piano', seconds: 12.5), mp3);
      expect(server.seen.single.uri.path, '/v1/music');
      expect(server.body(0), {
        'prompt': 'calm piano',
        'model_id': 'music_v2_5',
        'force_instrumental': true,
        'music_length_ms': 12500,
      });
      await sounds().music('a song', vocals: true);
      expect(server.body(1)['force_instrumental'], isFalse);
      expect(server.body(1).containsKey('music_length_ms'), isFalse);
    });

    test('a sound effect', () async {
      server.replies.add(sound([0xFF, 0xFB, 0x90, 0x00, 0x00, 0x00]));
      await sounds().effect('a door', seconds: 2, loop: true);
      expect(server.seen.single.uri.path, '/v1/sound-generation');
      expect(server.body(0), {
        'text': 'a door',
        'model_id': 'eleven_text_to_sound_v3',
        'duration_seconds': 2,
        'loop': true,
      });
    });

    test('a refused description comes with a better one', () async {
      server.replies.add(error(400, 'bad_prompt', 'It names an artist.', {'prompt_suggestion': 'an epic ballad'}));
      final e = await failure(sounds().music('like a famous band'));
      expect(e.kind, AiErrorKind.rejected);
      expect(e.message, allOf(contains('names an artist'), contains('an epic ballad')));
    });

    test('nothing is asked for twice, and what is no sound is an error', () async {
      server.replies.add(error(503, 'service_unavailable', 'Later.'));
      await failure(sounds().music('x'));
      expect(server.seen, hasLength(1), reason: 'each attempt may be paid for');
      server.replies
        ..clear()
        ..add(Reply(200, utf8.encode('<html>'), type: 'audio/mpeg'));
      expect((await failure(sounds().music('x'))).kind, AiErrorKind.server);
    });
  });
}
