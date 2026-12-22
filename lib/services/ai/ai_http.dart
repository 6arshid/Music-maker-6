import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ai_client.dart';

/// An answer read whole.
typedef AiAnswer = ({String type, Uint8List bytes});

/// Requests to one service with one key: JSON out, JSON or a stream of
/// events back, errors as [AiException]. A busy service is asked again a
/// few times, as long as nothing of the answer has come.
class AiHttp {
  AiHttp({
    required this.base,
    required this._key,
    required this._headers,
    HttpClient? httpClient,
    this.idle = const Duration(minutes: 5),
    this.retries = 2,
    this.firstWait = const Duration(seconds: 2),
  }) : _http = httpClient ?? HttpClient() {
    _http
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30)
      ..userAgent = 'EdnerRecords6';
  }

  final Uri base;
  final String _key;
  final Map<String, String> _headers;
  final HttpClient _http;

  /// The longest silence: a model can think for minutes.
  final Duration idle;
  final int retries;
  final Duration firstWait;

  /// The longest a service is waited for when it says how long.
  static const _maxWait = Duration(seconds: 30);

  void close() => _http.close(force: true);

  /// Keys are plain ASCII; anything else cannot be sent in a header.
  static bool validKey(String key) => RegExp(r'^[\x21-\x7e]+$').hasMatch(key);

  Uri _url(String path) {
    final at = Uri.parse(path);
    final root = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
    return base.replace(path: '$root${at.path}', query: at.hasQuery ? at.query : null);
  }

  Future<Map<String, Object?>> getJson(String path, {AiCancel? cancel}) async =>
      _object((await _whole('GET', path, null, cancel)).bytes);

  Future<Map<String, Object?>> postJson(String path, Object body, {AiCancel? cancel}) async =>
      _object((await _whole('POST', path, body, cancel)).bytes);

  Future<AiAnswer> postBytes(String path, Object body, {AiCancel? cancel}) => _whole('POST', path, body, cancel);

  /// Posts [body] and hands every server-sent event to [onEvent].
  Future<void> postEvents(
    String path,
    Object body,
    void Function(String event, Map<String, Object?> data) onEvent, {
    Map<String, String> headers = const {},
    AiCancel? cancel,
  }) => _guard(cancel, () async {
    final r = await _open('POST', path, body, cancel, {'accept': 'text/event-stream', ...headers});
    final events = SseParser((event, data) {
      if (data == '[DONE]') return;
      final Object? j;
      try {
        j = jsonDecode(data);
      } on FormatException {
        return;
      }
      if (j is Map<String, Object?>) onEvent(event, j);
    });
    final text = const Utf8Decoder(allowMalformed: true).startChunkedConversion(_Lines(events));
    await _read(r, text.add, cancel);
    text.close();
  });

  Future<AiAnswer> _whole(String method, String path, Object? body, AiCancel? cancel) => _guard(cancel, () async {
    final r = await _open(method, path, body, cancel, const {});
    final bytes = BytesBuilder(copy: false);
    await _read(r, bytes.add, cancel);
    return (type: r.headers.contentType?.mimeType ?? '', bytes: bytes.takeBytes());
  });

  /// Sends the request and returns the answer once its status is good.
  Future<HttpClientResponse> _open(
    String method,
    String path,
    Object? body,
    AiCancel? cancel,
    Map<String, String> headers,
  ) async {
    if (!validKey(_key)) throw const AiException(AiErrorKind.unauthorized);
    for (var attempt = 0; ; attempt++) {
      if (cancel?.cancelled ?? false) throw const AiException(AiErrorKind.cancelled);
      final request = await _http.openUrl(method, _url(path));
      unawaited(cancel?.whenCancelled.then((_) => request.abort(const AiException(AiErrorKind.cancelled))));
      // A redirect could take the key to another host.
      request.followRedirects = false;
      for (final h in {..._headers, ...headers}.entries) {
        request.headers.set(h.key, h.value);
      }
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        request.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final r = await request.close().timeout(idle);
      if (r.statusCode >= 200 && r.statusCode < 300) return r;
      final bytes = BytesBuilder(copy: false);
      await _read(r, bytes.add, cancel);
      final error = errorFor(r.statusCode, utf8.decode(bytes.takeBytes(), allowMalformed: true));
      final again = error.kind == AiErrorKind.busy || error.kind == AiErrorKind.server;
      if (!again || attempt >= retries) throw error;
      final asked = int.tryParse(r.headers.value('retry-after') ?? '');
      final wait = asked == null ? firstWait * math.pow(2, attempt) : Duration(seconds: math.max(0, asked));
      if (wait > _maxWait) throw error;
      await Future.any([Future<void>.delayed(wait), ?cancel?.whenCancelled]);
    }
  }

  Future<void> _read(Stream<List<int>> body, void Function(List<int>) onChunk, AiCancel? cancel) {
    final done = Completer<void>();
    late final StreamSubscription<List<int>> reading;
    void fail(Object error, [StackTrace? stack]) {
      if (done.isCompleted) return;
      done.completeError(error, stack);
      unawaited(reading.cancel());
    }

    reading = body
        .timeout(idle)
        .listen(
          (chunk) {
            if (done.isCompleted) return;
            try {
              onChunk(chunk);
            } on Object catch (e, s) {
              fail(e, s);
            }
          },
          onError: fail,
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
        );
    unawaited(cancel?.whenCancelled.then((_) => fail(const AiException(AiErrorKind.cancelled))));
    return done.future;
  }

  /// Turns what can go wrong on the way into [AiException]s.
  Future<T> _guard<T>(AiCancel? cancel, Future<T> Function() f) async {
    try {
      return await f();
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw const AiException(AiErrorKind.timeout);
    } on IOException catch (e) {
      if (cancel?.cancelled ?? false) throw const AiException(AiErrorKind.cancelled);
      throw AiException(AiErrorKind.offline, clean(_said(e)));
    } on StateError {
      // The client was closed (another key, the app closing).
      throw const AiException(AiErrorKind.cancelled);
    }
  }

  static String _said(IOException e) => switch (e) {
    SocketException(:final osError, :final message) => osError?.message ?? message,
    TlsException(:final message) => message,
    HttpException(:final message) => message,
    _ => '',
  };

  static Map<String, Object?> _object(Uint8List bytes) {
    try {
      final j = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      if (j is Map<String, Object?>) return j;
    } on FormatException {
      // Said below.
    }
    throw const AiException(AiErrorKind.server, 'The answer is not JSON.');
  }

  /// What an answer with [status] and [body] means.
  AiException errorFor(int status, String body) {
    final (message, code) = _errorText(body);
    final about = '$code $message'.toLowerCase();
    final poor =
        status == 402 ||
        about.contains('insufficient_quota') ||
        about.contains('quota_exceeded') ||
        about.contains('insufficient_credits') ||
        about.contains('billing_error') ||
        about.contains('credit balance') ||
        about.contains('insufficient balance');
    // Gemini and xAI can answer 400 to a key they do not know.
    // The key is good, but the plan or the rights of the key do not reach.
    final closed = status == 403 && code.contains(RegExp('subscription|not_available|permissions|access_denied'));
    final badKey =
        status == 401 || (status == 403 && !closed) || (status == 400 && about.contains(RegExp('api[ _]key')));
    final kind = poor
        ? AiErrorKind.noCredit
        : badKey
        ? AiErrorKind.unauthorized
        : switch (status) {
            429 || 529 || 503 => AiErrorKind.busy,
            408 || 504 => AiErrorKind.timeout,
            >= 500 => AiErrorKind.server,
            _ => AiErrorKind.rejected,
          };
    return AiException(kind, clean(message), status);
  }

  /// The message and code in an error answer. The services put them in
  /// `error.message`, `error` (a text) or `message`; Gemini sometimes sends
  /// a list with one of them. ElevenLabs has a `detail`: an object, a text
  /// or a list of what is wrong with the request.
  static (String, String) _errorText(String body) {
    Object? j;
    try {
      j = jsonDecode(body);
    } on FormatException {
      return ('', '');
    }
    if (j is List && j.isNotEmpty) j = j.first;
    if (j is! Map) return ('', '');
    final detail = j['detail'];
    if (detail is String) return (detail, '');
    if (detail is List) return (detail.whereType<Map<String, Object?>>().map((x) => x['msg']).nonNulls.join(' '), '');
    if (detail is Map) {
      final data = detail['data'];
      final better = data is Map ? data['prompt_suggestion'] : null;
      return (
        '${detail['message'] ?? ''}${better is String ? ' Suggested instead: $better' : ''}',
        [detail['code'], detail['status'], detail['type']].nonNulls.join(' '),
      );
    }
    final e = j['error'];
    if (e is Map) return ('${e['message'] ?? ''}', [e['code'], e['type'], e['status']].nonNulls.join(' '));
    return ('${e ?? j['message'] ?? ''}', '${j['code'] ?? ''}');
  }

  /// [message] short enough to show and without the key (some services
  /// repeat parts of it).
  String clean(String message) {
    var m = message.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (_key.length >= 8) m = m.replaceAll(_key, '…');
    m = m.replaceAll(RegExp(r'[-\w]*\*{2,}[-\w*]*'), '…');
    return m.length <= 300 ? m : '${m.substring(0, 300)}…';
  }
}

/// Puts server-sent events together from lines.
class SseParser {
  SseParser(this.onEvent);

  final void Function(String event, String data) onEvent;

  String _event = '';
  final _data = <String>[];

  void line(String line) {
    if (line.isEmpty) return close();
    if (line.startsWith(':')) return;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') _event = value;
    if (field == 'data') _data.add(value);
  }

  /// The event is complete.
  void close() {
    final event = _event;
    final data = _data.join('\n');
    _event = '';
    _data.clear();
    if (data.isNotEmpty) onEvent(event, data);
  }
}

/// Cuts text into lines for an [SseParser], as it comes in.
class _Lines implements Sink<String> {
  _Lines(this.parser);

  final SseParser parser;
  final _rest = StringBuffer();

  @override
  void add(String text) {
    var from = 0;
    for (var at = text.indexOf('\n'); at >= 0; at = text.indexOf('\n', from)) {
      _rest.write(text.substring(from, at));
      _line();
      from = at + 1;
    }
    _rest.write(text.substring(from));
  }

  void _line() {
    var s = _rest.toString();
    _rest.clear();
    if (s.endsWith('\r')) s = s.substring(0, s.length - 1);
    parser.line(s);
  }

  @override
  void close() {
    if (_rest.isNotEmpty) _line();
    parser.close();
  }
}

/// A tool call whose arguments arrived as JSON text.
AiToolCall toolCall(String id, String name, String json) {
  if (json.trim().isEmpty) return AiToolCall(id: id, name: name);
  try {
    final j = jsonDecode(json);
    if (j is Map<String, Object?>) return AiToolCall(id: id, name: name, arguments: j);
  } on FormatException catch (e) {
    return AiToolCall(id: id, name: name, problem: 'The arguments are not valid JSON: ${e.message}');
  }
  return AiToolCall(id: id, name: name, problem: 'The arguments must be a JSON object.');
}
