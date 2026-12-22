import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/narration.dart';
import 'package:edner_records_6/services/narration/narration_provider.dart';
import 'package:edner_records_6/services/narration/voicestudio_client.dart';
import 'package:edner_records_6/services/narration/wav.dart';

import '../helpers/fake_voicestudio.dart';

const hello = NarrationRequest(text: 'Hello there.', language: NarrationLanguage.english);

/// The [NarrationException] a request ends with.
Future<NarrationException> errorOf(Future<Object?> f) async {
  try {
    await f;
  } on NarrationException catch (e) {
    return e;
  }
  fail('expected a NarrationException');
}

void main() {
  late FakeVoiceStudio vs;
  late VoiceStudioClient client;

  setUp(() async {
    vs = await FakeVoiceStudio.start();
    client = VoiceStudioClient(base: vs.base);
  });
  tearDown(() async {
    client.close();
    await vs.stop();
  });

  group('status', () {
    test('running, with version and device', () async {
      final s = await client.status();
      expect(s.state, NarrationServiceState.ready);
      expect((s.version, s.device, s.engine), ('0.6.1', 'cuda (Test GPU)', 'omnivoice'));
    });

    test('loading, with the step it is at', () async {
      vs.routes['GET /health'] = (_) => Reply.json(503, {'status': 'starting', 'step': 'Loading the model'});
      final s = await client.status();
      expect((s.state, s.detail), (NarrationServiceState.starting, 'Loading the model'));
      expect(s.answers, isTrue);
      expect(s.ready, isFalse);
    });

    test('refusing the key', () async {
      vs.routes['GET /health'] = (_) => Reply.json(401, {'detail': 'Invalid API key'});
      expect((await client.status()).state, NarrationServiceState.denied);
    });

    test('a key that cannot be sent is a wrong key', () async {
      final c = VoiceStudioClient(base: vs.base, apiKey: 'کلید من');
      addTearDown(c.close);
      expect((await c.status()).state, NarrationServiceState.denied);
      expect((await errorOf(c.catalog())).kind, NarrationErrorKind.unauthorized);
      expect((await errorOf(c.synthesize(hello))).kind, NarrationErrorKind.unauthorized);
      expect(vs.seen, isEmpty);
    });

    test('off', () async {
      await vs.stop();
      final s = await client.status();
      expect(s.state, NarrationServiceState.offline);
      expect(s.answers, isFalse);
    });

    test('something else at the address is not VoiceStudio', () async {
      vs.routes['GET /health'] = (_) => const Reply(404, [], type: 'text/html');
      expect((await client.status()).state, NarrationServiceState.offline);
    });
  });

  group('catalog', () {
    test('voices (own first, then samples), presets without icons, languages', () async {
      final c = await client.catalog();
      expect(
        [for (final v in c.voices) (v.id, v.name, v.demo)],
        [('p-1', 'Bahar', false), ('p-2', 'zoya', false), ('demo-1', 'Alloy Sample', true)],
      );
      expect(
        [for (final p in c.presets) (p.id, p.label, p.description)],
        [('broadcast', 'Broadcast', 'Radio voice'), ('raw', 'Raw', 'No effects')],
      );
      expect(c.languages, {'english', 'persian'});
      expect(c.speaks(NarrationLanguage.persian), isTrue);
      expect((c.supportsSteps, c.supportsPresets, c.supportsSeed, c.maxChars), (true, true, true, 0));
    });

    test('an engine that does not speak Persian', () async {
      vs.routes['GET /engines/tts'] = (_) => Reply.json(200, {
        'active': 'other',
        'backends': [
          {
            'id': 'other',
            'supported_language_names': ['english', 'german'],
          },
        ],
      });
      final c = await client.catalog();
      expect(c.speaks(NarrationLanguage.persian), isFalse);
      expect(c.speaks(NarrationLanguage.english), isTrue);
      expect(c.speaks(NarrationLanguage.auto), isTrue);
    });

    test('optional parts may be missing', () async {
      vs.routes
        ..remove('GET /engines/tts')
        ..remove('GET /generate/budget')
        ..remove('GET /engines/effects/presets');
      final c = await client.catalog();
      expect(c.voices, hasLength(3));
      expect(c.presets, isEmpty);
      expect(c.languages, isEmpty);
      expect(c.speaks(NarrationLanguage.persian), isTrue, reason: 'not known');
    });

    test('a refused key is said so', () async {
      vs.routes['GET /profiles'] = (_) => Reply.json(401, {'detail': 'API key required'});
      final e = await errorOf(client.catalog());
      expect((e.kind, e.message), (NarrationErrorKind.unauthorized, 'API key required'));
    });

    test('a busy service is an error here, not an endless wait', () async {
      vs.routes['GET /profiles'] = (_) => Reply.json(503, {'detail': 'busy'}, headers: {'retry-after': '60'});
      expect((await errorOf(client.catalog())).kind, NarrationErrorKind.busy);
    });
  });

  group('speech', () {
    test('sends the settings as form fields and returns the WAV', () async {
      final phases = <NarrationPhase>[];
      final audio = await client.synthesize(
        const NarrationRequest(
          text: '  سلام دنیا، «خوبی؟»\nخط دوم  ',
          language: NarrationLanguage.persian,
          voiceId: 'p-1',
          speed: 1.25,
          steps: 48,
          seed: 7,
          preset: 'warm',
        ),
        onProgress: (p) => phases.add(p.phase),
      );
      final r = vs.to('POST', '/generate').single;
      expect(r.form, {
        'text': 'سلام دنیا، «خوبی؟»\nخط دوم',
        'language': 'Persian',
        'profile_id': 'p-1',
        'num_step': '48',
        'speed': '1.25',
        'seed': '7',
        'effect_preset': 'warm',
        'wav_bits': '24',
      });
      expect(r.headers['content-type'], startsWith('multipart/form-data; boundary='));
      expect(r.headers['user-agent'], 'EdnerRecords6');
      expect(r.headers.containsKey('authorization'), isFalse);
      expect(audio.seconds, closeTo(1.5, 0.001));
      expect(audio.seed, 4242, reason: 'the seed it used');
      expect(audio.route, 'generate');
      expect(parseWav(audio.wav)!.sampleRate, 24000);
      expect(phases.first, NarrationPhase.connecting);
      expect(phases, containsAllInOrder([NarrationPhase.generating, NarrationPhase.receiving]));
    });

    test('the defaults: no voice, language or seed, 32 steps, broadcast', () async {
      await client.synthesize(const NarrationRequest(text: 'Hi'));
      expect(vs.to('POST', '/generate').single.form, {
        'text': 'Hi',
        'num_step': '32',
        'speed': '1.0',
        'effect_preset': 'broadcast',
        'wav_bits': '24',
      });
    });

    test('only fields the service lists are sent', () async {
      vs.routes['GET /openapi.json'] = (_) => Reply.json(200, openApi(fields: ['text', 'profile_id', 'speed']));
      await client.synthesize(
        const NarrationRequest(text: 'Hi', language: NarrationLanguage.english, voiceId: 'p-1', seed: 3),
      );
      expect(vs.to('POST', '/generate').single.form, {'text': 'Hi', 'profile_id': 'p-1', 'speed': '1.0'});
      final c = await client.catalog();
      expect((c.supportsSteps, c.supportsPresets, c.supportsSeed), (false, false, false));
    });

    test('the API key goes along as a bearer token', () async {
      final keyed = VoiceStudioClient(base: vs.base, apiKey: ' secret ');
      addTearDown(keyed.close);
      await keyed.synthesize(hello);
      expect(vs.seen, isNotEmpty);
      expect(vs.seen.every((r) => r.headers['authorization'] == 'Bearer secret'), isTrue);
    });

    test('an address with a path keeps it', () async {
      final sub = VoiceStudioClient(base: Uri.parse('${vs.base}/vs'));
      addTearDown(sub.close);
      await sub.status();
      expect(vs.seen.single.path, '/vs/health');
    });

    test('the description is read once, and again after it was away', () async {
      await client.synthesize(hello);
      await client.synthesize(hello);
      expect(vs.to('GET', '/openapi.json'), hasLength(1));
      vs.routes['GET /health'] = (_) => Reply.json(503, {'status': 'starting'});
      await client.status();
      await client.synthesize(hello);
      expect(vs.to('GET', '/openapi.json'), hasLength(2));
    });

    test('without a description the documented API is used, but looked up again', () async {
      vs.routes['GET /openapi.json'] = (_) => const Reply(404, [], type: 'text/plain');
      await client.synthesize(hello);
      final form = vs.to('POST', '/generate').single.form;
      expect(form['num_step'], '32');
      expect(form.containsKey('wav_bits'), isFalse, reason: 'not known to be there');
      await client.synthesize(hello);
      expect(vs.to('GET', '/openapi.json'), hasLength(2));
    });

    test('how long it takes is learned from the takes before', () async {
      final expected = <Duration?>[];
      void note(NarrationProgress p) {
        if (p.phase == NarrationPhase.generating) expected.add(p.expected);
      }

      await client.synthesize(hello, onProgress: note);
      await client.synthesize(hello, onProgress: note);
      expect(expected[0], isNull);
      expect(expected[1]!.inMilliseconds, closeTo(1600, 5));

      // A step counts as nine characters: 32 steps and 12 characters are
      // 300, twice the steps 588.
      await client.synthesize(const NarrationRequest(text: 'Hello there.', steps: 64), onProgress: note);
      expect(expected[2]!.inMilliseconds, closeTo(1600 * 588 / 300, 5));
    });

    test('an empty text is not sent', () async {
      expect(
        (await errorOf(client.synthesize(const NarrationRequest(text: ' \n ')))).kind,
        NarrationErrorKind.rejected,
      );
      expect(vs.seen, isEmpty);
    });
  });

  group('busy service', () {
    test('waits as long as Retry-After says, then goes on', () async {
      var n = 0;
      vs.routes['POST /generate'] = (_) => ++n < 3
          ? Reply.json(n == 1 ? 503 : 429, {'detail': 'Queue is full'}, headers: {'retry-after': '1'})
          : Reply.wav(testWav());
      final progress = <NarrationProgress>[];
      final clock = Stopwatch()..start();
      final audio = await client.synthesize(hello, onProgress: progress.add);
      expect(audio.seconds, closeTo(1, 0.01));
      expect(clock.elapsedMilliseconds, inInclusiveRange(1900, 6000));
      final waits = [
        for (final p in progress)
          if (p.phase == NarrationPhase.waiting) p,
      ];
      expect([for (final w in waits) w.attempt], [2, 3]);
      expect(waits.first.retryAt!.difference(DateTime.now()).inSeconds, lessThanOrEqualTo(1));
      expect(
        progress.indexWhere((p) => p.phase == NarrationPhase.receiving),
        greaterThan(progress.lastIndexWhere((p) => p.phase == NarrationPhase.waiting)),
        reason: 'an error text is not audio coming in',
      );
    });

    test('gives up when it would take longer than allowed', () async {
      final short = VoiceStudioClient(base: vs.base, maxBusyWait: const Duration(seconds: 3));
      addTearDown(short.close);
      vs.routes['POST /generate'] = (_) => Reply.json(503, {'detail': 'Model is loading'});
      final e = await errorOf(short.synthesize(hello));
      expect((e.kind, e.message, e.status), (NarrationErrorKind.busy, 'Model is loading', 503));
    });

    test('cancelling ends the wait at once', () async {
      vs.routes['POST /generate'] = (_) => Reply.json(503, {'detail': 'busy'}, headers: {'retry-after': '600'});
      final cancel = NarrationCancel();
      final clock = Stopwatch()..start();
      final run = errorOf(
        client.synthesize(
          hello,
          cancel: cancel,
          onProgress: (p) {
            if (p.phase == NarrationPhase.waiting) Timer(const Duration(milliseconds: 100), cancel.cancel);
          },
        ),
      );
      expect((await run).kind, NarrationErrorKind.cancelled);
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  test('cancelling while it speaks closes the connection', () async {
    final asked = Completer<void>();
    vs.routes['POST /generate'] = (_) async {
      asked.complete();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      return Reply.wav(testWav(seconds: 30));
    };
    final cancel = NarrationCancel();
    final run = errorOf(client.synthesize(hello, cancel: cancel));
    await asked.future;
    final clock = Stopwatch()..start();
    cancel.cancel();
    expect((await run).kind, NarrationErrorKind.cancelled);
    expect(clock.elapsedMilliseconds, lessThan(600), reason: 'before the answer');
    // The next one works as usual.
    vs.routes['POST /generate'] = (_) => Reply.wav(testWav());
    expect((await client.synthesize(hello)).seconds, closeTo(1, 0.01));
  });

  test('cancelling while the audio comes in does not wait for the rest', () async {
    vs.routes['POST /generate'] = (_) => Reply.wav(testWav(seconds: 30), stallAfter: 5000);
    final cancel = NarrationCancel();
    final run = errorOf(
      client.synthesize(
        hello,
        cancel: cancel,
        onProgress: (p) {
          if (p.phase == NarrationPhase.receiving) cancel.cancel();
        },
      ),
    );
    expect((await run.timeout(const Duration(seconds: 5))).kind, NarrationErrorKind.cancelled);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(vs.dropped, 1, reason: 'the connection is closed');
  });

  test('a cancelled request is not even started', () async {
    final cancel = NarrationCancel()..cancel();
    expect((await errorOf(client.synthesize(hello, cancel: cancel))).kind, NarrationErrorKind.cancelled);
    expect(vs.to('POST', '/generate'), isEmpty);
  });

  test('a closed client is done, also in the middle of a request', () async {
    vs.routes['POST /generate'] = (_) => Reply.wav(testWav(), delay: const Duration(seconds: 2));
    final run = errorOf(client.synthesize(hello));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    client.close();
    expect((await run).kind, NarrationErrorKind.cancelled);
    expect((await errorOf(client.synthesize(hello))).kind, NarrationErrorKind.cancelled);
    expect((await client.status()).state, NarrationServiceState.offline);
  });

  group('errors say what the service said', () {
    Future<NarrationException> answer(Reply r) {
      vs.routes['POST /generate'] = (_) => r;
      return errorOf(client.synthesize(hello));
    }

    test('a field error (422)', () async {
      final e = await answer(
        Reply.json(422, {
          'detail': [
            {
              'loc': ['body', 'num_step'],
              'msg': 'Input should be a valid integer',
              'type': 'int_parsing',
            },
          ],
        }),
      );
      expect((e.kind, e.status), (NarrationErrorKind.rejected, 422));
      expect(e.message, 'num_step: Input should be a valid integer');
    });

    test('a plain one (400), an ElevenLabs-style one, a crash (500)', () async {
      var e = await answer(Reply.json(400, {'detail': "Unknown effect preset 'x'"}));
      expect((e.kind, e.message), (NarrationErrorKind.rejected, "Unknown effect preset 'x'"));
      e = await answer(
        Reply.json(400, {
          'detail': {'status': 'bad_voice', 'message': 'Voice not found'},
        }),
      );
      expect(e.message, 'Voice not found');
      e = await answer(const Reply(500, [60, 104, 49, 62], type: 'text/html'));
      expect((e.kind, e.message), (NarrationErrorKind.server, 'HTTP 500'));
      e = await answer(Reply.json(401, {'detail': 'API key required'}));
      expect(e.kind, NarrationErrorKind.unauthorized);
    });

    test('an answer that is not a WAV file', () async {
      final e = await answer(Reply.json(200, {'ok': true}));
      expect((e.kind, e.message), (NarrationErrorKind.badAudio, 'application/json'));
    });

    test('nothing there any more', () async {
      await client.api();
      await vs.stop();
      expect((await errorOf(client.synthesize(hello))).kind, NarrationErrorKind.offline);
    });
  });

  group('the ElevenLabs-compatible route', () {
    setUp(() {
      vs.routes['POST /elevenlabs'] = (_) => Reply.wav(testWav(seconds: 2, rate: 44100));
    });

    test('is used when the service has no /generate', () async {
      vs.routes['GET /openapi.json'] = (_) => Reply.json(200, openApi(fields: null));
      final audio = await client.synthesize(
        const NarrationRequest(
          text: 'سلام',
          language: NarrationLanguage.persian,
          voiceId: 'a b/c',
          speed: 1.5,
          seed: 9,
        ),
      );
      final r = vs.seen.last;
      expect(r.method, 'POST');
      expect('${r.uri}', '/elevenlabs/v1/text-to-speech/a%20b%2Fc?output_format=wav_44100');
      expect(r.headers['content-type'], startsWith('application/json'));
      expect(r.json, {
        'text': 'سلام',
        'language_code': 'fa',
        'voice_settings': {'speed': 1.5},
        'seed': 9,
      });
      expect((audio.route, audio.seed), ('elevenlabs', 9));
      expect(audio.seconds, closeTo(2, 0.001));
      final c = await client.catalog();
      expect((c.supportsSteps, c.supportsPresets, c.maxChars), (false, false, 4096));
    });

    test('is used when /generate turns out not to be there', () async {
      vs.routes.remove('POST /generate');
      final audio = await client.synthesize(hello);
      expect(audio.route, 'elevenlabs');
      expect(vs.seen.last.uri.path, '/elevenlabs/v1/text-to-speech/default');
    });

    test('a text it would refuse is not sent', () async {
      vs.routes['GET /openapi.json'] = (_) => Reply.json(200, openApi(fields: null));
      final e = await errorOf(client.synthesize(NarrationRequest(text: 'a' * 4097)));
      expect(e.kind, NarrationErrorKind.rejected);
      expect(vs.to('POST', '/elevenlabs/v1/text-to-speech/default'), isEmpty);
    });

    test('with neither route there is nothing to ask', () async {
      vs.routes['GET /openapi.json'] = (_) => Reply.json(200, openApi(fields: null, eleven: false));
      expect((await errorOf(client.synthesize(hello))).kind, NarrationErrorKind.server);
    });
  });

  group('addresses', () {
    const cases = <(String, String?)>[
      ('192.168.1.20:3900', 'http://192.168.1.20:3900'),
      (' http://localhost:3900/ ', 'http://localhost:3900'),
      ('https://voice.example/vs/', 'https://voice.example/vs'),
      ('ftp://host', null),
      ('http://', null),
      ('', null),
      ('http://user:pass@host', null),
      ('http://host?x=1', null),
      ('not an address', null),
    ];
    for (final (text, want) in cases) {
      test('"$text"', () => expect(VoiceStudioClient.parseBase(text)?.toString(), want));
    }
  });

  group('Retry-After', () {
    final now = DateTime.utc(2026, 12, 15, 12);
    test('seconds, dates and nonsense', () {
      expect(parseRetryAfter('7', now), const Duration(seconds: 7));
      expect(parseRetryAfter(' -3 ', now), Duration.zero);
      expect(parseRetryAfter(HttpDate.format(now.add(const Duration(seconds: 90))), now), const Duration(seconds: 90));
      expect(parseRetryAfter(HttpDate.format(now.subtract(const Duration(days: 1))), now), Duration.zero);
      expect(parseRetryAfter('soon', now), isNull);
      expect(parseRetryAfter(null, now), isNull);
      expect(parseRetryAfter('', now), isNull);
    });
  });

  test('a multipart body is UTF-8 and ends as it should', () {
    final b = utf8.decode(multipartBody({'text': 'سلام', 'speed': '1.0'}, 'XX'));
    expect(b, startsWith('--XX\r\ncontent-disposition: form-data; name="text"\r\n'));
    expect(b, contains('\r\n\r\nسلام\r\n--XX\r\n'));
    expect(b, endsWith('1.0\r\n--XX--\r\n'));
  });

  group('WAV headers', () {
    test('format and length', () {
      final i = parseWav(testWav(seconds: 0.5, rate: 48000, channels: 2, bits: 24))!;
      expect((i.channels, i.sampleRate, i.bitsPerSample, i.format), (2, 48000, 24, 1));
      expect(i.seconds, closeTo(0.5, 1e-6));
    });

    test('a streamed file whose size is not known', () {
      final w = testWav(seconds: 1);
      ByteData.sublistView(w).setUint32(40, 0xFFFFFFFF, Endian.little);
      expect(parseWav(w)!.seconds, closeTo(1, 1e-6));
    });

    test('extra chunks before the data', () {
      final w = testWav(seconds: 1);
      final list = BytesBuilder()
        ..add(Uint8List.sublistView(w, 0, 36))
        ..add(ascii.encode('LIST'))
        ..add([3, 0, 0, 0, 1, 2, 3, 0]) // odd size, padded
        ..add(Uint8List.sublistView(w, 36));
      expect(parseWav(list.takeBytes())!.seconds, closeTo(1, 1e-6));
    });

    test('anything else is refused', () {
      expect(parseWav(Uint8List(0)), isNull);
      expect(parseWav(Uint8List.fromList(utf8.encode('{"detail": "no audio here at all"}'))), isNull);
      final w = testWav();
      expect(parseWav(Uint8List.sublistView(w, 0, 30)), isNull);
      ByteData.sublistView(w).setUint16(22, 0, Endian.little);
      expect(parseWav(w), isNull, reason: 'no channels');
    });
  });
}
