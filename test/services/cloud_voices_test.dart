// The voices of Gemini, Grok and ChatGPT, each against a server on this
// computer that speaks its protocol.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/narration.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:edner_records_6/services/narration/cloud_voices.dart';
import 'package:edner_records_6/services/narration/narration_provider.dart';
import 'package:edner_records_6/services/narration/wav.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_voicestudio.dart' show Reply, testWav;

const key = 'sk-test-1234567890abcdef';

void main() {
  late FakeAiServer server;
  setUp(() async {
    server = await FakeAiServer.start();
    addTearDown(server.close);
  });

  CloudVoices voices(AiService s, {String? withKey}) {
    final v = createCloudVoices(s, withKey ?? key, base: server.base);
    addTearDown(v.close);
    return v;
  }

  Future<NarrationException> failure(Future<Object?> f) async {
    try {
      await f;
    } on NarrationException catch (e) {
      return e;
    }
    fail('it did not fail');
  }

  /// Half a second of 16-bit samples at 24 kHz.
  final pcm = Uint8List.fromList([for (var i = 0; i < 24000; i++) i % 251]);

  test('Claude and DeepSeek have none', () {
    for (final s in AiService.values.where((s) => !s.speaks)) {
      expect(() => createCloudVoices(s, key), throwsArgumentError);
    }
  });

  for (final s in AiService.values.where((s) => s.speaks)) {
    test('${s.label}: without a key nothing is asked', () async {
      final v = voices(s, withKey: '');
      final now = await v.status();
      expect(now.state, NarrationServiceState.denied);
      expect(now.detail, CloudVoices.noKey);
      expect((await failure(v.synthesize(const NarrationRequest(text: 'x')))).kind, NarrationErrorKind.unauthorized);
      expect(server.seen, isEmpty);
    });

    test('${s.label}: the key is checked once, not every few seconds', () async {
      server.replies.add(Reply.json(200, {'data': <Object?>[]}));
      final v = voices(s);
      expect((await v.status()).ready, isTrue);
      await v.status();
      expect(server.seen, hasLength(1));
      expect(server.seen.single.method, 'GET', reason: 'it costs nothing');
    });

    test('${s.label}: a wrong key', () async {
      server.replies.add(
        Reply.json(401, {
          'error': {'message': 'Bad key $key'},
        }),
      );
      final now = await voices(s).status();
      expect(now.state, NarrationServiceState.denied);
      expect(now.detail, isNot(contains(key)));
    });
  }

  test('Gemini: says the text, in the voice and at the pace', () async {
    server.replies.add(
      Reply.json(200, {
        'status': 'completed',
        'steps': [
          {
            'type': 'model_output',
            'content': [
              {'type': 'audio', 'mime_type': 'audio/l16;rate=24000', 'data': base64Encode(pcm)},
            ],
          },
        ],
      }),
    );
    final audio = await voices(AiService.gemini)
        .synthesize(const NarrationRequest(text: 'سلام دنیا', voiceId: 'Puck', speed: 1.3));
    expect(audio.seconds, closeTo(0.5, 0.001));
    final info = parseWav(audio.wav)!;
    expect((info.sampleRate, info.channels, info.bitsPerSample), (24000, 1, 16));
    final asked = server.seen.single.text;
    expect(asked, contains('سلام دنیا'));
    expect(asked, contains('"voice":"Puck"'));
    expect(asked, contains('fast pace'));
    expect(server.body(0)['store'], isFalse);
  });

  test('a voice of another service is not asked for', () async {
    server.replies.add(Reply.wav(testWav(seconds: 1)));
    await voices(AiService.grok).synthesize(const NarrationRequest(text: 'Hi', voiceId: 'p-1'));
    expect(server.body(0)['voice_id'], 'eve');
  });

  test('Grok: its voices, WAV as it is or inside JSON', () async {
    server.replies.add(
      Reply.json(200, {
        'voices': [
          {'voice_id': 'rex', 'name': 'Rex', 'language': 'en'},
          {'voice_id': 'eve', 'name': 'Eve', 'language': 'en'},
        ],
      }),
    );
    final v = voices(AiService.grok);
    final c = await v.catalog();
    expect([for (final x in c.voices) x.id], ['eve', 'rex']);
    expect(c.speaks(NarrationLanguage.persian), isFalse, reason: 'it does not promise Persian');
    expect(c.supportsSeed || c.supportsSteps || c.supportsPresets, isFalse);

    server.replies
      ..clear()
      ..add(Reply.wav(testWav(seconds: 1)));
    expect((await v.synthesize(const NarrationRequest(text: 'Hi', voiceId: 'rex'))).seconds, closeTo(1, 0.01));
    expect(server.body(1)['voice_id'], 'rex');
    server.replies
      ..clear()
      ..add(Reply.json(200, {'audio': base64Encode(testWav(seconds: 2)), 'content_type': 'audio/wav'}));
    expect((await v.synthesize(const NarrationRequest(text: 'Hi'))).seconds, closeTo(2, 0.01));
  });

  test('what is no sound is an error', () async {
    server.replies.add(Reply(200, utf8.encode('<html>'), type: 'audio/wav'));
    final e = await failure(voices(AiService.grok).synthesize(const NarrationRequest(text: 'Hi')));
    expect(e.kind, NarrationErrorKind.badAudio);
  });

  group('ChatGPT', () {
    /// Answers with the sound in two pieces and [said] as what it said.
    void speaks(List<String> said, {List<Map<String, Object?>>? seen, String status = 'completed'}) {
      server.onSocket = (socket, _) {
        socket.listen((data) {
          final e = (jsonDecode('$data') as Map).cast<String, Object?>();
          seen?.add(e);
          if (e['type'] != 'response.create') return;
          for (final part in [pcm.sublist(0, 12000), pcm.sublist(12000)]) {
            socket.add(jsonEncode({'type': 'response.output_audio.delta', 'delta': base64Encode(part)}));
          }
          socket
            ..add(
              jsonEncode({
                'type': 'response.output_audio_transcript.done',
                'transcript': said.length > 1 ? said.removeAt(0) : said.single,
              }),
            )
            ..add(
              jsonEncode({
                'type': 'response.done',
                'response': {'status': status},
              }),
            );
        });
      };
    }

    test('reads the text through a conversation', () async {
      final seen = <Map<String, Object?>>[];
      speaks(['Good evening, everyone.'], seen: seen);
      final audio = await voices(AiService.chatgpt)
          .synthesize(const NarrationRequest(text: 'Good evening, everyone.', voiceId: 'cedar', speed: 1.2));
      expect(audio.seconds, closeTo(0.5, 0.001));
      expect(server.seen.single.path, '/v1/realtime');
      expect(server.seen.single.headers['authorization'], 'Bearer $key');
      expect([for (final e in seen) e['type']], ['session.update', 'response.create']);
      expect(jsonEncode(seen), allOf(contains('"cedar"'), contains('Good evening, everyone.')));
    });

    test('that answers instead of reading is asked once more', () async {
      speaks(['Sure!', 'What is the capital of the beautiful country of Iran?']);
      const r = NarrationRequest(text: 'What is the capital of the beautiful country of Iran?');
      expect((await voices(AiService.chatgpt).synthesize(r)).seconds, greaterThan(0));
      expect(server.seen, hasLength(2));

      speaks(['Tehran.']);
      expect((await failure(voices(AiService.chatgpt).synthesize(r))).kind, NarrationErrorKind.server);
    });

    test('a text too long for one answer says so', () async {
      speaks(['x'], status: 'incomplete');
      final e = await failure(voices(AiService.chatgpt).synthesize(const NarrationRequest(text: 'Long')));
      expect(e.kind, NarrationErrorKind.rejected);
      expect(e.message, contains('Split'));
    });

    test('stopping hangs up', () async {
      final closed = Completer<void>();
      server.onSocket = (socket, _) => socket.listen((_) {}, onDone: closed.complete);
      final cancel = NarrationCancel();
      final e = failure(voices(AiService.chatgpt).synthesize(const NarrationRequest(text: 'x'), cancel: cancel));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      cancel.cancel();
      expect((await e).kind, NarrationErrorKind.cancelled);
      await closed.future.timeout(const Duration(seconds: 5));
    });
  });
}
