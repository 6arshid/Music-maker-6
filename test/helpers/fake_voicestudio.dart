import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// A request the fake service got.
class SeenRequest {
  SeenRequest(this.method, this.uri, this.headers, this.body);

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final Uint8List body;

  String get path => uri.path;
  String get text => utf8.decode(body, allowMalformed: true);
  Object? get json => jsonDecode(utf8.decode(body));

  /// Fields of a multipart/form-data body.
  Map<String, String> get form {
    final boundary = RegExp('boundary=(.+)').firstMatch(headers['content-type'] ?? '')?.group(1);
    if (boundary == null) return const {};
    final out = <String, String>{};
    for (final part in text.split('--$boundary')) {
      final split = part.indexOf('\r\n\r\n');
      if (split < 0) continue;
      final name = RegExp('name="([^"]+)"').firstMatch(part.substring(0, split))?.group(1);
      if (name != null) out[name] = part.substring(split + 4, part.length - 2);
    }
    return out;
  }
}

/// What the fake service answers.
class Reply {
  const Reply(
    this.status,
    this.body, {
    this.type = 'application/json',
    this.headers = const {},
    this.delay,
    this.stallAfter,
  });

  factory Reply.json(int status, Object? body, {Map<String, String> headers = const {}}) =>
      Reply(status, utf8.encode(jsonEncode(body)), headers: headers);

  factory Reply.wav(Uint8List wav, {Map<String, String> headers = const {}, Duration? delay, int? stallAfter}) =>
      Reply(200, wav, type: 'audio/wav', headers: headers, delay: delay, stallAfter: stallAfter);

  final int status;
  final List<int> body;
  final String type;
  final Map<String, String> headers;

  /// Waited before answering (the service is working).
  final Duration? delay;

  /// Only this many bytes come; then the connection stays open, silent.
  final int? stallAfter;
}

typedef Handler = FutureOr<Reply> Function(SeenRequest r);

/// A stand-in for VoiceStudio: a real HTTP server on this computer with
/// the same routes. Its voices are made up.
class FakeVoiceStudio {
  FakeVoiceStudio._(this._server) {
    _server.listen(_serve);
    routes.addAll({
      'GET /health': (_) =>
          Reply.json(200, {'status': 'ok', 'device': 'cuda (Test GPU)', 'engine': 'omnivoice', 'version': '0.6.1'}),
      'GET /openapi.json': (_) => Reply.json(200, openApi()),
      'GET /profiles': (_) => Reply.json(200, [
        {'id': 'demo-1', 'name': 'Alloy Sample', 'language': 'English', 'is_demo': true},
        {'id': 'p-2', 'name': 'zoya', 'language': 'Persian', 'is_demo': false},
        {'id': 'p-1', 'name': 'Bahar', 'language': 'Auto', 'is_demo': false},
        {'name': 'no id'},
      ]),
      'GET /engines/effects/presets': (_) => Reply.json(200, {
        'presets': [
          {'id': 'broadcast', 'label': 'Broadcast', 'icon': '\u{1F4FB}', 'description': 'Radio voice'},
          {'id': 'raw', 'label': 'Raw', 'icon': '\u{1F399}', 'description': 'No effects'},
        ],
      }),
      'GET /engines/tts': (_) => Reply.json(200, {
        'active': 'omnivoice',
        'backends': [
          {
            'id': 'other',
            'supported_language_names': ['german'],
          },
          {
            'id': 'omnivoice',
            'supported_language_names': ['English', 'persian'],
          },
        ],
      }),
      'GET /generate/budget': (_) =>
          Reply.json(200, {'modelLoad': 1200, 'queueWait': 1800, 'executionBase': 600, 'progressExtensionCap': 1800}),
      'GET /model/status': (_) => Reply.json(200, {'status': 'ready', 'loaded': true}),
      'POST /generate': (_) => Reply.wav(testWav(seconds: 1.5), headers: {'x-seed': '4242', 'x-gen-time': '1.60'}),
    });
  }

  static Future<FakeVoiceStudio> start() async =>
      FakeVoiceStudio._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// `METHOD /path` → answer; the ElevenLabs-style route is looked up by
  /// its prefix.
  final routes = <String, Handler>{};
  final seen = <SeenRequest>[];

  /// Requests whose connection was dropped by the client.
  int dropped = 0;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  List<SeenRequest> to(String method, String path) => [
    for (final r in seen)
      if (r.method == method && r.path == path) r,
  ];

  Future<void> stop() => _server.close(force: true);

  Future<void> _serve(HttpRequest request) async {
    final body = BytesBuilder();
    try {
      await for (final chunk in request) {
        body.add(chunk);
      }
    } on Object {
      dropped++;
      return;
    }
    final headers = <String, String>{};
    request.headers.forEach((k, v) => headers[k] = v.join(', '));
    final r = SeenRequest(request.method, request.uri, headers, body.takeBytes());
    seen.add(r);
    final handler =
        routes['${r.method} ${r.path}'] ??
        (r.path.startsWith('/elevenlabs/v1/text-to-speech/') ? routes['${r.method} /elevenlabs'] : null);
    final reply = handler == null ? Reply.json(404, {'detail': 'Not Found'}) : await handler(r);
    if (reply.delay != null) await Future<void>.delayed(reply.delay!);
    final response = request.response;
    try {
      response.statusCode = reply.status;
      response.headers.set('content-type', reply.type);
      reply.headers.forEach(response.headers.set);
      response.contentLength = reply.body.length;
      if (reply.stallAfter case final n?) {
        final socket = await response.detachSocket();
        socket.add(reply.body.sublist(0, n));
        await socket.flush();
        // Ends when the client hangs up.
        await socket.drain<void>();
        socket.destroy();
        dropped++;
        return;
      }
      response.add(reply.body);
      await response.close();
      // A client that hung up is noticed when the answer is written.
      await response.done;
    } on Object {
      dropped++;
    }
  }
}

/// Routes and form fields as VoiceStudio's `/openapi.json` describes them
/// (shortened). [fields] are the fields of `/generate`; null leaves the
/// route out.
Map<String, Object?> openApi({
  List<String>? fields = const [
    'text',
    'language',
    'profile_id',
    'num_step',
    'speed',
    'seed',
    'effect_preset',
    'wav_bits',
    'stream',
  ],
  bool eleven = true,
}) => {
  'openapi': '3.1.0',
  'info': {'title': 'VoiceStudio', 'version': '0.6.1'},
  'paths': {
    '/health': {'get': <String, Object?>{}},
    '/profiles': {'get': <String, Object?>{}, 'post': <String, Object?>{}},
    '/engines/effects/presets': {'get': <String, Object?>{}},
    '/engines/tts': {'get': <String, Object?>{}},
    '/generate/budget': {'get': <String, Object?>{}},
    '/model/status': {'get': <String, Object?>{}},
    if (fields != null)
      '/generate': {
        'post': {
          'requestBody': {
            'content': {
              'multipart/form-data': {
                'schema': {r'$ref': '#/components/schemas/Body_generate'},
              },
            },
          },
        },
      },
    if (eleven) '/elevenlabs/v1/text-to-speech/{voice_id}': {'post': <String, Object?>{}},
  },
  'components': {
    'schemas': {
      if (fields != null)
        'Body_generate': {
          'type': 'object',
          'properties': {
            for (final f in fields)
              f: f == 'wav_bits'
                  ? {
                      'type': 'string',
                      'enum': ['16', '24', '32'],
                    }
                  : {'type': 'string'},
          },
        },
    },
  },
};

/// A WAV file of a quiet sine, [seconds] long.
Uint8List testWav({double seconds = 1, int rate = 24000, int channels = 1, int bits = 16}) {
  final frames = (seconds * rate).round();
  final frame = channels * bits ~/ 8;
  final data = ByteData(44 + frames * frame);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + frames * frame, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * frame, Endian.little);
  data.setUint16(32, frame, Endian.little);
  data.setUint16(34, bits, Endian.little);
  tag(36, 'data');
  data.setUint32(40, frames * frame, Endian.little);
  if (bits == 16) {
    for (var i = 0; i < frames * channels; i++) {
      data.setInt16(44 + i * 2, (2000 * math.sin(i * 2 * math.pi * 220 / rate / channels)).round(), Endian.little);
    }
  }
  return data.buffer.asUint8List();
}
