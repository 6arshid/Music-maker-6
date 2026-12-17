import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ai_client.dart';
import 'ai_http.dart';

/// The key of ElevenLabs. It has voices, music and sound effects, but no
/// model to talk with.
class ElevenLabsClient implements AiClient {
  ElevenLabsClient(this._http);

  final AiHttp _http;

  /// A request that costs nothing and needs what narration needs.
  static const checkPath = '/v2/voices?page_size=1';

  @override
  Future<List<AiModel>> models() async {
    await _http.getJson(checkPath);
    return [AiModel(AiService.elevenlabs.defaultModel)];
  }

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) => throw UnsupportedError('ElevenLabs has no chat model');

  @override
  void close() => _http.close();
}

/// Makes finished recordings from a description: music and sound effects.
/// They come as MP3 files, which every plan of the service may have.
abstract interface class SoundMaker {
  static const minMusicSeconds = 3.0, maxMusicSeconds = 600.0;
  static const minEffectSeconds = 0.5, maxEffectSeconds = 30.0;

  /// Without [seconds] the service chooses the length. Throws
  /// [AiException], as [effect] does.
  Future<Uint8List> music(String description, {double? seconds, bool vocals = false, AiCancel? cancel});

  Future<Uint8List> effect(String description, {double? seconds, bool loop = false, AiCancel? cancel});

  void close();
}

/// [SoundMaker] of ElevenLabs; [base] and [httpClient] are for tests.
class ElevenLabsSounds implements SoundMaker {
  ElevenLabsSounds(String key, {Uri? base, HttpClient? httpClient})
    : _http = AiHttp(
        base: base ?? Uri.parse(AiService.elevenlabs.api),
        key: key,
        headers: aiHeaders(AiService.elevenlabs, key),
        httpClient: httpClient,
        // Nothing comes until the whole piece is done.
        idle: const Duration(minutes: 10),
        // Each attempt may be paid for.
        retries: 0,
      );

  static const musicModel = 'music_v2_5';
  static const effectModel = 'eleven_text_to_sound_v3';

  final AiHttp _http;

  @override
  Future<Uint8List> music(String description, {double? seconds, bool vocals = false, AiCancel? cancel}) =>
      _make('/v1/music', {
        'prompt': description,
        'model_id': musicModel,
        'force_instrumental': !vocals,
        if (seconds != null) 'music_length_ms': (seconds * 1000).round(),
      }, cancel);

  @override
  Future<Uint8List> effect(String description, {double? seconds, bool loop = false, AiCancel? cancel}) => _make(
    '/v1/sound-generation?output_format=mp3_44100_128',
    {'text': description, 'model_id': effectModel, 'duration_seconds': ?seconds, if (loop) 'loop': true},
    cancel,
  );

  Future<Uint8List> _make(String path, Object body, AiCancel? cancel) async {
    final answer = await _http.postBytes(path, body, cancel: cancel);
    if (!isMp3(answer.bytes)) throw const AiException(AiErrorKind.server, 'The answer is not a sound.');
    return answer.bytes;
  }

  /// An MP3 file begins with its tags or with a frame.
  static bool isMp3(Uint8List b) =>
      b.length > 4 &&
      (String.fromCharCodes(b, 0, math.min(3, b.length)) == 'ID3' || (b[0] == 0xFF && (b[1] & 0xE0) == 0xE0));

  @override
  void close() => _http.close();
}
