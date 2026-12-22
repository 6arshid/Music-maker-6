import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:edner_records_6/features/assistant/ai_prefs.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:edner_records_6/services/ai/elevenlabs.dart';

import 'fake_voicestudio.dart' show Reply, SeenRequest;

/// Server-sent events, the way the services send them.
Reply sse(List<Object> events, {bool named = false, bool done = false, int? stallAfter}) => Reply(
  200,
  utf8.encode(
    [
      for (final e in events)
        '${named && e is Map && e['type'] != null ? 'event: ${e['type']}\n' : ''}data: ${jsonEncode(e)}\n\n',
      if (done) 'data: [DONE]\n\n',
    ].join(),
  ),
  type: 'text/event-stream',
  stallAfter: stallAfter,
);

/// A stand-in for an AI service: a real HTTP server on this computer that
/// answers with [replies], one after the other (the last one again and
/// again), and remembers what it was asked.
class FakeAiServer {
  FakeAiServer._(this._server) {
    _server.listen(_serve);
  }

  static Future<FakeAiServer> start() async => FakeAiServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final replies = <Reply>[];
  final seen = <SeenRequest>[];

  /// Answers a WebSocket; null = there is none.
  void Function(WebSocket socket, SeenRequest request)? onSocket;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  /// What was posted with request [i].
  Map<String, Object?> body(int i) => seen[i].json! as Map<String, Object?>;

  Future<void> close() => _server.close(force: true);

  Future<void> _serve(HttpRequest r) async {
    final headers = <String, String>{};
    r.headers.forEach((name, values) => headers[name] = values.join(', '));
    if (WebSocketTransformer.isUpgradeRequest(r)) {
      final request = SeenRequest(r.method, r.uri, headers, utf8.encode(''));
      seen.add(request);
      final answer = onSocket;
      if (answer == null) {
        r.response.statusCode = 403;
        return r.response.close();
      }
      return answer(await WebSocketTransformer.upgrade(r), request);
    }
    final bytes = await r.fold(<int>[], (all, piece) => all..addAll(piece));
    seen.add(SeenRequest(r.method, r.uri, headers, utf8.encode(utf8.decode(bytes))));
    final reply = replies.length > 1 ? replies.removeAt(0) : replies.single;
    if (reply.delay case final wait?) await Future<void>.delayed(wait);
    final out = r.response
      ..statusCode = reply.status
      ..headers.set('content-type', reply.type);
    reply.headers.forEach(out.headers.set);
    try {
      if (reply.stallAfter case final n?) {
        out
          ..bufferOutput = false
          ..add(reply.body.sublist(0, n));
        await out.flush();
        return;
      }
      out.add(reply.body);
      await out.close();
    } on Object {
      // The client went away, as some tests want.
    }
  }
}

/// What a scripted model does when it is asked: it gets the session, and
/// answers with a turn (or throws).
typedef Think = FutureOr<AiTurn> Function(FakeSession session, void Function(String piece) say, AiCancel? cancel);

/// A model whose turns the test decides.
class FakeAi {
  /// The turns, one after the other.
  final script = <Think>[];

  final sessions = <FakeSession>[];
  final clients = <(AiService, String)>[];
  List<AiModel> models = const [AiModel('model-a', 'Model A'), AiModel('model-b', 'Model B')];

  /// What asking for the models ends in, instead of [models].
  AiException? modelsError;

  List<Override> get overrides => [
    aiClientFactoryProvider.overrideWithValue((service, key) {
      clients.add((service, key));
      return _FakeClient(this);
    }),
  ];
}

class _FakeClient implements AiClient {
  _FakeClient(this.ai);
  final FakeAi ai;

  @override
  Future<List<AiModel>> models() async {
    if (ai.modelsError case final e?) throw e;
    return ai.models;
  }

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) {
    final s = FakeSession(ai, model, system, tools, earlier);
    ai.sessions.add(s);
    return s;
  }

  @override
  void close() {}
}

class FakeSession implements AiSession {
  FakeSession(this.ai, this.model, this.system, this.tools, this.earlier);

  final FakeAi ai;
  final String model;
  final String system;
  final List<AiTool> tools;
  final List<AiSaid> earlier;

  /// The messages of the user, and the answers of the tools.
  final messages = <String>[];
  final results = <AiToolResult>[];

  @override
  void addUser(String text) => messages.add(text);

  @override
  void addResults(List<AiToolResult> r) => results.addAll(r);

  @override
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel}) async =>
      ai.script.removeAt(0)(this, onText ?? (_) {}, cancel);
}

/// A turn that says [text].
Think says(String text) => (_, say, _) {
  say(text);
  return AiTurn(text: text);
};

int _calls = 0;

/// A turn that uses one tool.
Think uses(String name, [Map<String, Object?> arguments = const {}]) =>
    (_, _, _) => AiTurn(
      calls: [AiToolCall(id: 'call-${_calls++}', name: name, arguments: arguments)],
      stop: AiStop.tools,
    );

/// A turn that goes wrong.
Think fails(AiErrorKind kind, [String message = '']) =>
    (_, _, _) => throw AiException(kind, message);

/// A turn that only ends when it is stopped.
Think waits() => (_, _, cancel) async {
  await cancel!.whenCancelled;
  throw const AiException(AiErrorKind.cancelled);
};

/// Makes "recordings" as the test says, and remembers what was wanted.
class FakeSounds implements SoundMaker {
  final asked = <String>[];
  Future<Uint8List> Function(AiCancel? cancel) make = (_) async => Uint8List.fromList('ID3 fake'.codeUnits);

  @override
  Future<Uint8List> music(String description, {double? seconds, bool vocals = false, AiCancel? cancel}) {
    asked.add('music|$description|$seconds|$vocals');
    return make(cancel);
  }

  @override
  Future<Uint8List> effect(String description, {double? seconds, bool loop = false, AiCancel? cancel}) {
    asked.add('effect|$description|$seconds|$loop');
    return make(cancel);
  }

  @override
  void close() {}
}
