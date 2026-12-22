import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../ai/ai_client.dart';

/// One tool as MCP clients see it.
@immutable
class McpTool {
  const McpTool(this.spec, {required this.title, this.readOnly = false, this.destructive = false});

  final AiTool spec;
  final String title;

  /// It changes nothing.
  final bool readOnly;

  /// It takes things away.
  final bool destructive;

  Map<String, Object?> toJson() => {
    'name': spec.name,
    'title': title,
    'description': spec.description,
    'inputSchema': spec.parameters,
    'annotations': {'title': title, 'readOnlyHint': readOnly, if (!readOnly) 'destructiveHint': destructive},
  };
}

typedef McpCall = Future<({String text, bool isError})> Function(
  String name,
  Map<String, Object?> arguments,
  AiCancel cancel,
);

/// A server for the Model Context Protocol (modelcontextprotocol.io) over
/// Streamable HTTP: one address, `/mcp`, that AI programs on this computer
/// send JSON-RPC requests to.
///
/// It speaks the current revision, where every request stands alone, and
/// the ones before it, which begin with `initialize`. It keeps no sessions
/// in either.
///
/// Only this computer can connect, only with the secret, and never a web
/// page that was opened in a browser here (its `Origin` gives it away, and
/// so does its `Host` when it pretends to be local).
class McpServer {
  McpServer._(
    this._http, {
    required this.tools,
    required this.call,
    required String token,
    required this.version,
    required this.instructions,
    required this.onClient,
    required this.patience,
  }) : _token = utf8.encode(token);

  static const current = '2026-07-28';
  static const before = ['2025-11-25', '2025-06-18', '2025-03-26'];
  static const supported = [current, ...before];
  static const serverName = 'edner-records-6';

  /// Larger than any song, small enough to never fill the memory.
  static const maxBody = 4 * 1024 * 1024;

  static const _meta = 'io.modelcontextprotocol/';

  final HttpServer _http;
  final List<McpTool> tools;
  final McpCall call;
  final List<int> _token;
  final String version;
  final String instructions;
  final void Function(String name)? onClient;

  /// How long an answer may take before the client is kept waiting with
  /// signs of life.
  final Duration patience;

  final _running = <(Object id, AiCancel cancel)>[];

  /// Starts listening. Throws [SocketException] when the port is taken;
  /// port 0 takes any free one.
  static Future<McpServer> start({
    required int port,
    required String token,
    required List<McpTool> tools,
    required McpCall call,
    String version = '1.0.0',
    String instructions = '',
    void Function(String name)? onClient,
    Duration patience = const Duration(seconds: 3),
  }) async {
    if (token.isEmpty) throw ArgumentError.value('', 'token', 'must not be empty');
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    http
      ..serverHeader = null
      ..idleTimeout = const Duration(minutes: 2);
    final server = McpServer._(
      http,
      tools: tools,
      call: call,
      token: token,
      version: version,
      instructions: instructions,
      onClient: onClient,
      patience: patience,
    );
    http.listen((r) => unawaited(server._serve(r)), onError: (Object _) {});
    return server;
  }

  int get port => _http.port;

  static Uri addressFor(int port) => Uri.parse('http://127.0.0.1:$port/mcp');

  /// Stops; whatever tools are running for a client are stopped too.
  Future<void> close() async {
    for (final (_, cancel) in [..._running]) {
      cancel.cancel();
    }
    await _http.close(force: true);
  }

  // ---- HTTP ---------------------------------------------------------------------

  Future<void> _serve(HttpRequest r) async {
    try {
      final refusal = _refusal(r);
      if (refusal != null) return await _plain(r.response, refusal);
      final body = await _read(r);
      if (body == null) return await _plain(r.response, HttpStatus.requestEntityTooLarge);
      Object? message;
      try {
        message = jsonDecode(utf8.decode(body));
      } on FormatException {
        return await _json(r.response, _failure(null, -32700, 'This is not JSON.'), HttpStatus.badRequest);
      }
      await _message(r, message);
    } on Object {
      // The client went away, or sent something that is not HTTP.
      try {
        await r.response.close();
      } on Object {
        // Nothing left to close.
      }
    }
  }

  /// The status to turn [r] away with, or null.
  int? _refusal(HttpRequest r) {
    bool here(String? host) => host == '127.0.0.1' || host == 'localhost';
    final host = r.headers.value(HttpHeaders.hostHeader);
    if (host == null || !here(Uri.tryParse('http://$host')?.host)) return HttpStatus.forbidden;
    final origin = r.headers.value('origin');
    if (origin != null && !here(Uri.tryParse(origin)?.host)) return HttpStatus.forbidden;
    if (r.uri.path != '/mcp' && r.uri.path != '/mcp/') return HttpStatus.notFound;
    if (!_allowed(r.headers.value(HttpHeaders.authorizationHeader))) {
      r.response.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer realm="$serverName"');
      return HttpStatus.unauthorized;
    }
    if (r.method != 'POST') {
      r.response.headers.set(HttpHeaders.allowHeader, 'POST');
      return HttpStatus.methodNotAllowed;
    }
    if (r.headers.contentType?.mimeType != 'application/json') return HttpStatus.unsupportedMediaType;
    return null;
  }

  /// Compares the whole secret whatever comes, so the time it takes tells
  /// nothing about it.
  bool _allowed(String? header) {
    final m = RegExp(r'^Bearer +(\S+)$', caseSensitive: false).firstMatch(header?.trim() ?? '');
    final given = utf8.encode(m?[1] ?? '');
    var wrong = given.length ^ _token.length;
    for (var i = 0; i < _token.length; i++) {
      wrong |= _token[i] ^ (i < given.length ? given[i] : 0);
    }
    return wrong == 0;
  }

  Future<Uint8List?> _read(HttpRequest r) async {
    if (r.contentLength > maxBody) return null;
    final all = BytesBuilder(copy: false);
    await for (final piece in r.timeout(const Duration(seconds: 30))) {
      all.add(piece);
      if (all.length > maxBody) return null;
    }
    return all.takeBytes();
  }

  Future<void> _plain(HttpResponse out, int status) {
    out
      ..statusCode = status
      ..contentLength = 0;
    if (status == HttpStatus.requestEntityTooLarge) out.persistentConnection = false;
    return out.close();
  }

  Future<void> _json(HttpResponse out, Object body, [int status = HttpStatus.ok]) {
    final bytes = utf8.encode(jsonEncode(body));
    out
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..contentLength = bytes.length
      ..add(bytes);
    return out.close();
  }

  // ---- JSON-RPC -----------------------------------------------------------------

  static Map<String, Object?> _failure(Object? id, int code, String message, [Object? data]) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message, 'data': ?data},
  };

  static Map<String, Object?> _success(Object? id, Map<String, Object?> result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  Future<void> _message(HttpRequest r, Object? message) async {
    final out = r.response;
    final header = r.headers.value('mcp-protocol-version')?.trim();
    // The oldest revision could send several at once.
    if (message is List && message.isNotEmpty && (header == null || header == before.last)) {
      final answers = <Object?>[];
      for (final m in message) {
        if (m is! Map || m['method'] is! String) continue;
        final id = m['id'];
        if (id == null) {
          _notified(m.cast());
        } else {
          answers.add(await _old(id as Object, m['method'] as String, _map(m['params']), AiCancel()));
        }
      }
      return answers.isEmpty ? _plain(out, HttpStatus.accepted) : _json(out, answers);
    }
    if (message is! Map) {
      return _json(out, _failure(null, -32600, 'This is not a JSON-RPC message.'), HttpStatus.badRequest);
    }
    final m = message.cast<String, Object?>();
    final method = m['method'];
    final id = m['id'];
    if (method is! String) {
      // An answer to something never asked; anything else is nonsense.
      if (m.containsKey('result') || m.containsKey('error')) return _plain(out, HttpStatus.accepted);
      return _json(out, _failure(id, -32600, 'This is not a JSON-RPC message.'), HttpStatus.badRequest);
    }
    if (id == null) {
      _notified(m);
      return _plain(out, HttpStatus.accepted);
    }
    if (id is! String && id is! num) {
      return _json(out, _failure(null, -32600, '"id" must be a string or a number.'), HttpStatus.badRequest);
    }
    final params = _map(m['params']);
    final meta = _map(params['_meta']);
    final inBody = meta['${_meta}protocolVersion'];

    if (method == 'initialize' || (inBody == null && (header == null || before.contains(header)))) {
      return _answer(r, id, method, params, meta, modern: false);
    }
    // From here on it is the current revision, which says everything twice
    // so that what stands between can read it without opening the message.
    for (final v in [header, inBody]) {
      if (v != null && !supported.contains(v)) {
        return _json(
          out,
          _failure(id, -32022, 'This protocol version is not supported.', {'supported': supported, 'requested': v}),
          HttpStatus.badRequest,
        );
      }
    }
    final mismatch = header == null
        ? 'The header MCP-Protocol-Version is missing.'
        : header != inBody
        ? 'The header MCP-Protocol-Version does not match the message.'
        : r.headers.value('mcp-method')?.trim() != method
        ? 'The header Mcp-Method is missing or does not match the message.'
        : method == 'tools/call' && _plainHeader(r.headers.value('mcp-name')) != params['name']
        ? 'The header Mcp-Name is missing or does not match the message.'
        : null;
    if (mismatch != null) return _json(out, _failure(id, -32020, mismatch), HttpStatus.badRequest);
    return _answer(r, id, method, params, meta, modern: header == current);
  }

  static Map<String, Object?> _map(Object? v) => v is Map ? v.cast<String, Object?>() : const {};

  /// A header value that could not be written as it is comes as
  /// `=?base64?…?=`.
  static String? _plainHeader(String? v) {
    final t = v?.trim();
    final m = RegExp(r'^=\?base64\?(.*)\?=$').firstMatch(t ?? '');
    if (m == null) return t;
    try {
      return utf8.decode(base64.decode(m[1]!));
    } on FormatException {
      return null;
    }
  }

  void _notified(Map<String, Object?> m) {
    if (m['method'] != 'notifications/cancelled') return;
    final id = _map(m['params'])['requestId'];
    final of = _running.where((x) => x.$1 == id).toList();
    // Two programs may count alike; then it is not clear whose it is.
    if (of.length == 1) of.single.$2.cancel();
  }

  void _seen(Object? info) {
    final name = _map(info)['title'] ?? _map(info)['name'];
    if (name is! String) return;
    // Nothing that would change how the line around it reads.
    bool plain(int c) =>
        c >= 0x20 &&
        c != 0x7f &&
        c != 0x200e &&
        c != 0x200f &&
        !(c >= 0x202a && c <= 0x202e) &&
        !(c >= 0x2066 && c <= 0x2069);
    final clean = String.fromCharCodes(name.runes.where(plain).take(40)).trim();
    if (clean.isEmpty) return;
    onClient?.call(clean);
  }

  Future<void> _answer(
    HttpRequest r,
    Object id,
    String method,
    Map<String, Object?> params,
    Map<String, Object?> meta, {
    required bool modern,
  }) async {
    final out = r.response;
    if (modern) _seen(meta['${_meta}clientInfo']);
    final cancel = AiCancel();
    final work = modern ? _new(id, method, params, cancel) : _old(id, method, params, cancel);
    int statusOf(Map<String, Object?> answer) {
      if (!modern) return HttpStatus.ok;
      return switch (_map(answer['error'])['code']) {
        null => HttpStatus.ok,
        -32601 => HttpStatus.notFound,
        _ => HttpStatus.badRequest,
      };
    }

    final streams = (r.headers.value(HttpHeaders.acceptHeader) ?? '').contains('text/event-stream');
    if (method != 'tools/call' || !streams) {
      final answer = await work;
      return _json(out, answer, statusOf(answer));
    }
    // Most tools are done at once. Speaking takes a while: the client then
    // gets a stream with signs of life until the answer is there, and when
    // it goes away meanwhile that is noticed.
    final quick = await Future.any<Map<String, Object?>?>([
      work,
      Future<Map<String, Object?>?>.delayed(patience, () => null),
    ]);
    if (quick != null) return _json(out, quick, statusOf(quick));
    out
      ..headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream; charset=utf-8')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..bufferOutput = false;
    var gone = false;
    void lost([Object? _]) {
      gone = true;
      // Only the current revision says that going away means stop.
      if (modern) cancel.cancel();
    }

    unawaited(out.done.then((_) {}, onError: lost));
    final token = meta['progressToken'];
    var beats = 0;
    void beat() {
      if (gone) return;
      beats++;
      out.write(
        token == null
            ? ': working\n\n'
            : 'event: message\ndata: ${jsonEncode({
                'jsonrpc': '2.0',
                'method': 'notifications/progress',
                'params': {'progressToken': token, 'progress': beats},
              })}\n\n',
      );
      unawaited(out.flush().then((_) {}, onError: lost));
    }

    beat();
    final life = Timer.periodic(patience, (_) => beat());
    final answer = await work;
    life.cancel();
    if (gone) return;
    out.write('event: message\ndata: ${jsonEncode(answer)}\n\n');
    await out.close();
  }

  static const _capabilities = <String, Object?>{'tools': <String, Object?>{}};
  Map<String, Object?> get _info => {'name': serverName, 'title': 'Edner records 6', 'version': version};

  Future<Map<String, Object?>> _new(Object id, String method, Map<String, Object?> params, AiCancel cancel) async {
    const fresh = {'ttlMs': 300000, 'cacheScope': 'public'};
    switch (method) {
      case 'server/discover':
        return _success(id, {
          'resultType': 'complete',
          'supportedVersions': supported,
          'capabilities': _capabilities,
          'instructions': instructions,
          ...fresh,
          '_meta': {'${_meta}serverInfo': _info},
        });
      case 'tools/list':
        return _success(id, {
          'resultType': 'complete',
          'tools': [for (final t in tools) t.toJson()],
          ...fresh,
        });
      case 'tools/call':
        return _call(id, params, cancel, more: {'resultType': 'complete'});
      default:
        return _failure(id, -32601, 'There is no method "$method".');
    }
  }

  Future<Map<String, Object?>> _old(Object id, String method, Map<String, Object?> params, AiCancel cancel) async {
    switch (method) {
      case 'initialize':
        _seen(params['clientInfo']);
        final wanted = params['protocolVersion'];
        return _success(id, {
          'protocolVersion': before.contains(wanted) ? wanted : before.first,
          'capabilities': _capabilities,
          'serverInfo': _info,
          'instructions': instructions,
        });
      case 'ping':
        return _success(id, const {});
      case 'tools/list':
        return _success(id, {
          'tools': [for (final t in tools) t.toJson()],
        });
      case 'tools/call':
        return _call(id, params, cancel);
      default:
        return _failure(id, -32601, 'There is no method "$method".');
    }
  }

  Future<Map<String, Object?>> _call(
    Object id,
    Map<String, Object?> params,
    AiCancel cancel, {
    Map<String, Object?> more = const {},
  }) async {
    final name = params['name'];
    final arguments = params['arguments'];
    if (name is! String || !tools.any((t) => t.spec.name == name)) {
      return _failure(id, -32602, 'There is no tool "$name".');
    }
    if (arguments != null && arguments is! Map) return _failure(id, -32602, '"arguments" must be an object.');
    final entry = (id, cancel);
    _running.add(entry);
    try {
      final answer = await call(name, _map(arguments), cancel);
      return _success(id, {
        ...more,
        'content': [
          {'type': 'text', 'text': answer.text},
        ],
        'isError': answer.isError,
      });
    } on Object {
      return _failure(id, -32603, 'Something went wrong in the app.');
    } finally {
      _running.remove(entry);
    }
  }
}
