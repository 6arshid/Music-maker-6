import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../model/narration.dart';
import 'http_body.dart';
import 'narration_provider.dart';
import 'wav.dart';

/// Talks to a running VoiceStudio (https://github.com/debpalash/voicestudio)
/// over its HTTP API. VoiceStudio is a separate, AGPL-licensed program: no
/// part of it is in this app, which only sends it requests.
///
/// Paths and form fields are not assumed: the service's `/openapi.json` is
/// read first, and only routes and fields it lists are used. `/generate`
/// (multipart form) is preferred; its ElevenLabs-compatible route is the
/// fallback. A busy service (503 or 429 with `Retry-After`) is asked
/// again when it says, and every wait and transfer can be cancelled.
class VoiceStudioClient implements NarrationProvider {
  VoiceStudioClient({
    Uri? base,
    String apiKey = '',
    HttpClient? httpClient,
    this.maxBusyWait = const Duration(minutes: 30),
    this.connectTimeout = const Duration(seconds: 5),
  }) : base = base ?? defaultBase,
       _key = apiKey.trim(),
       _http = httpClient ?? HttpClient() {
    _http
      ..connectionTimeout = connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..userAgent = 'EdnerRecords6';
  }

  static const serviceId = 'voicestudio';

  /// Where VoiceStudio listens on this computer.
  static final defaultBase = Uri.parse('http://127.0.0.1:3900');

  /// A user-typed address ("192.168.1.20:3900", "https://host/vs/") as a
  /// base URL; null when it is not an http(s) address.
  static Uri? parseBase(String text) {
    var t = text.trim();
    if (t.isEmpty || t.contains(RegExp(r'\s'))) return null;
    if (!t.contains('://')) t = 'http://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty || (u.scheme != 'http' && u.scheme != 'https')) return null;
    if (u.hasQuery || u.hasFragment || u.userInfo.isNotEmpty) return null;
    final path = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
    return u.replace(path: path);
  }

  final Uri base;
  final String _key;
  final HttpClient _http;

  /// How long a busy service is waited for in total.
  final Duration maxBusyWait;
  final Duration connectTimeout;

  /// The API as the service describes it: read once, again after it went
  /// away or came back as another version (it may have been updated).
  Future<VoiceStudioApi>? _api;
  String _version = '';
  _Budget _budget = const _Budget();

  /// Seconds of generation per unit of work, learned from the service's
  /// `x-gen-time`; null until a take has been made.
  double? _secsPerUnit;

  /// The work of a request, in characters of text: every quality step
  /// takes about as long as [_stepChars] more of them.
  static double _units(NarrationRequest r) => (_stepChars * math.max(1, r.steps) + r.text.length).toDouble();

  /// Measured with VoiceStudio 0.5.10 on an RTX 4070 Laptop: texts of
  /// 13–315 characters, 16 and 32 steps. All came out at about the same
  /// time per unit.
  static const _stepChars = 9;

  @override
  String get id => serviceId;

  bool _closed = false;

  @override
  void close() {
    _closed = true;
    _http.close(force: true);
  }

  // ---- status -------------------------------------------------------------

  @override
  Future<NarrationStatus> status() async {
    final _Response r;
    try {
      r = await _send('GET', _url('/health'), timeout: const Duration(seconds: 5));
    } on NarrationException catch (e) {
      _api = null;
      final denied = e.kind == NarrationErrorKind.unauthorized;
      return NarrationStatus(denied ? NarrationServiceState.denied : NarrationServiceState.offline, detail: e.message);
    }
    final body = _json(r.body);
    String text(String k) => body is Map && body[k] is String ? body[k] as String : '';
    switch (r.status) {
      case 200:
        final version = text('version');
        if (version != _version) {
          _version = version;
          _api = null;
        }
        return NarrationStatus(
          NarrationServiceState.ready,
          version: version,
          device: text('device'),
          engine: text('engine'),
        );
      case 503:
        _api = null;
        return NarrationStatus(NarrationServiceState.starting, detail: _startupStep(body, r.body));
      case 401 || 403:
        return NarrationStatus(NarrationServiceState.denied, detail: _errorText(r));
      default:
        return NarrationStatus(NarrationServiceState.offline, detail: 'HTTP ${r.status}');
    }
  }

  /// What a 503 from /health says the service is doing.
  static String _startupStep(Object? body, Uint8List raw) {
    if (body is Map) {
      for (final k in const ['step', 'detail', 'message', 'status']) {
        final v = body[k];
        if (v is String && v.isNotEmpty) return v;
        if (v is Map && v['message'] is String) return v['message'] as String;
      }
      return '';
    }
    final t = utf8.decode(raw, allowMalformed: true).trim();
    return t.length > 160 ? t.substring(0, 160) : t;
  }

  // ---- discovery ----------------------------------------------------------

  /// The routes and fields the service offers. Only what it described
  /// itself is kept; the documented fallback is looked up again.
  Future<VoiceStudioApi> api() async {
    final known = _api;
    if (known != null) return known;
    final next = _discover();
    _api = next;
    try {
      final api = await next;
      if (!api.discovered && identical(_api, next)) _api = null;
      return api;
    } on Object {
      if (identical(_api, next)) _api = null;
      rethrow;
    }
  }

  Future<VoiceStudioApi> _discover() async {
    final r = await _send('GET', _url('/openapi.json'), timeout: const Duration(seconds: 20));
    if (r.status == 401 || r.status == 403) {
      throw NarrationException(NarrationErrorKind.unauthorized, _errorText(r), r.status);
    }
    if (r.status != 200) return VoiceStudioApi.documented;
    return VoiceStudioApi.fromOpenApi(_json(r.body)) ?? VoiceStudioApi.documented;
  }

  // ---- catalog ------------------------------------------------------------

  @override
  Future<NarrationCatalog> catalog() async {
    final api = await this.api();
    final voices = <NarrationVoice>[];
    if (api.profiles != null) {
      final r = await _send('GET', _url(api.profiles!), timeout: const Duration(seconds: 20));
      _require(r);
      final j = _json(r.body);
      final list = j is List ? j : (j is Map && j['profiles'] is List ? j['profiles'] as List : const []);
      for (final v in list) {
        if (v is! Map) continue;
        final id = v['id'];
        if (id is! String || id.isEmpty) continue;
        final name = v['name'];
        voices.add(
          NarrationVoice(
            id: id,
            name: name is String && name.trim().isNotEmpty ? name.trim() : id,
            language: v['language'] is String ? v['language'] as String : '',
            demo: v['is_demo'] == true,
          ),
        );
      }
      // The user's own voices first, then the samples; each by name.
      voices.sort((a, b) {
        if (a.demo != b.demo) return a.demo ? 1 : -1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }
    final presets = <NarrationPreset>[];
    if (api.presets != null && api.fields.contains('effect_preset')) {
      try {
        final r = await _send('GET', _url(api.presets!), timeout: const Duration(seconds: 20));
        _require(r);
        final j = _json(r.body);
        final list = j is List ? j : (j is Map && j['presets'] is List ? j['presets'] as List : const []);
        for (final p in list) {
          if (p is! Map || p['id'] is! String) continue;
          final id = p['id'] as String;
          // Labels only: the icons it also sends are emoji, which the
          // interface does not show.
          final label = p['label'] is String && (p['label'] as String).trim().isNotEmpty ? p['label'] as String : id;
          presets.add(
            NarrationPreset(
              id: id,
              label: label.trim(),
              description: p['description'] is String ? (p['description'] as String).trim() : '',
            ),
          );
        }
      } on NarrationException catch (e) {
        if (e.kind == NarrationErrorKind.unauthorized || e.kind == NarrationErrorKind.offline) rethrow;
      }
    }
    var languages = <String>{};
    if (api.engines != null) {
      try {
        final r = await _send('GET', _url(api.engines!), timeout: const Duration(seconds: 20));
        if (r.status == 200) languages = _languages(_json(r.body));
      } on NarrationException {
        // Optional.
      }
    }
    if (api.budget != null) {
      try {
        final r = await _send('GET', _url(api.budget!), timeout: const Duration(seconds: 10));
        if (r.status == 200) _budget = _Budget.fromJson(_json(r.body));
      } on NarrationException {
        // Optional: the documented budget stays.
      }
    }
    final viaGenerate = api.generate != null;
    return NarrationCatalog(
      voices: List.unmodifiable(voices),
      presets: List.unmodifiable(presets),
      languages: Set.unmodifiable(languages),
      supportsSteps: viaGenerate && api.fields.contains('num_step'),
      supportsPresets: viaGenerate && api.fields.contains('effect_preset') && presets.isNotEmpty,
      supportsSeed: viaGenerate ? api.fields.contains('seed') : api.eleven != null,
      maxChars: viaGenerate ? 0 : VoiceStudioApi.elevenMaxChars,
    );
  }

  /// Languages of the active text-to-speech engine in `/engines/tts`.
  static Set<String> _languages(Object? j) {
    if (j is! Map || j['backends'] is! List) return {};
    final active = j['active'];
    for (final b in j['backends'] as List) {
      if (b is! Map || b['id'] != active) continue;
      final names = b['supported_language_names'];
      if (names is! List) return {};
      return {
        for (final n in names)
          if (n is String && n.isNotEmpty) n.toLowerCase(),
      };
    }
    return {};
  }

  // ---- speech -------------------------------------------------------------

  @override
  Future<NarrationAudio> synthesize(
    NarrationRequest request, {
    NarrationCancel? cancel,
    void Function(NarrationProgress progress)? onProgress,
  }) async {
    final text = request.text.trim();
    if (text.isEmpty) throw const NarrationException(NarrationErrorKind.rejected, 'empty text');
    final api = await this.api();
    if (cancel?.cancelled ?? false) throw const NarrationException(NarrationErrorKind.cancelled);
    final timeout = await _generateTimeout(api, request.copyWithText(text));
    if (api.generate != null) {
      try {
        return await _busyRetry(
          () => _postGenerate(api, request.copyWithText(text), timeout, cancel, onProgress),
          cancel,
          onProgress,
        );
      } on NarrationException catch (e) {
        // Not there after all (an older build): try the other route.
        if (!(api.eleven != null && (e.status == 404 || e.status == 405))) rethrow;
      }
    }
    if (api.eleven != null) {
      if (text.length > VoiceStudioApi.elevenMaxChars) {
        throw const NarrationException(
          NarrationErrorKind.rejected,
          'text longer than ${VoiceStudioApi.elevenMaxChars}',
        );
      }
      return _busyRetry(
        () => _postEleven(api, request.copyWithText(text), timeout, cancel, onProgress),
        cancel,
        onProgress,
      );
    }
    throw const NarrationException(NarrationErrorKind.server, 'no speech route');
  }

  /// A long backstop for one take: the service's own budget for a run,
  /// plus time per character of text, plus loading the model when it is
  /// not loaded yet. Cancelling is the way to stop sooner.
  Future<Duration> _generateTimeout(VoiceStudioApi api, NarrationRequest r) async {
    var loaded = true;
    if (api.modelStatus != null) {
      try {
        final r = await _send('GET', _url(api.modelStatus!), timeout: const Duration(seconds: 5));
        final j = _json(r.body);
        if (r.status == 200 && j is Map && j['loaded'] == false) loaded = false;
      } on NarrationException {
        // Unknown: assume loaded.
      }
    }
    final speaking = math.max((_secsPerUnit ?? 0) * _units(r), 0.25 * r.text.length) * 2;
    final secs =
        _budget.executionBase + math.min(_budget.progressExtensionCap, speaking) + (loaded ? 0 : _budget.modelLoad);
    return Duration(seconds: secs.ceil());
  }

  /// How long [r] will probably take, from the takes made before it.
  Duration? _expected(NarrationRequest r) {
    final per = _secsPerUnit;
    if (per == null) return null;
    return Duration(milliseconds: math.max(500, (per * _units(r) * 1000).round()));
  }

  void _learn(NarrationRequest r, double secs) {
    final units = _units(r);
    if (secs <= 0 || units <= 0) return;
    final per = secs / units;
    _secsPerUnit = _secsPerUnit == null ? per : _secsPerUnit! * 0.6 + per * 0.4;
  }

  /// Runs [attempt] again while the service answers busy (503 / 429),
  /// waiting as its `Retry-After` says (seconds or a date; 5 s doubling to
  /// 30 s when it says nothing), at most [maxBusyWait] in total.
  Future<NarrationAudio> _busyRetry(
    Future<NarrationAudio> Function() attempt,
    NarrationCancel? cancel,
    void Function(NarrationProgress)? onProgress,
  ) async {
    var waited = Duration.zero;
    var fallback = const Duration(seconds: 5);
    for (var n = 1; ; n++) {
      try {
        return await attempt();
      } on _Busy catch (busy) {
        var wait = busy.retryAfter ?? fallback;
        if (busy.retryAfter == null) fallback = Duration(seconds: math.min(30, fallback.inSeconds * 2));
        if (wait < const Duration(milliseconds: 200)) wait = const Duration(milliseconds: 200);
        if (waited + wait > maxBusyWait) {
          throw NarrationException(NarrationErrorKind.busy, busy.message, busy.status);
        }
        onProgress?.call(NarrationProgress(NarrationPhase.waiting, retryAt: DateTime.now().add(wait), attempt: n + 1));
        await _sleep(wait, cancel);
        waited += wait;
      }
    }
  }

  static Future<void> _sleep(Duration d, NarrationCancel? cancel) async {
    if (cancel == null) return Future.delayed(d);
    if (cancel.cancelled) throw const NarrationException(NarrationErrorKind.cancelled);
    final timer = Completer<void>();
    final t = Timer(d, timer.complete);
    try {
      await Future.any([timer.future, cancel.whenCancelled]);
    } finally {
      t.cancel();
    }
    if (cancel.cancelled) throw const NarrationException(NarrationErrorKind.cancelled);
  }

  Future<NarrationAudio> _postGenerate(
    VoiceStudioApi api,
    NarrationRequest r,
    Duration timeout,
    NarrationCancel? cancel,
    void Function(NarrationProgress)? onProgress,
  ) async {
    final f = api.fields;
    final fields = <String, String>{
      'text': r.text,
      if (f.contains('language') && r.language != NarrationLanguage.auto) 'language': _languageName(r.language),
      if (f.contains('profile_id') && r.voiceId.isNotEmpty) 'profile_id': r.voiceId,
      if (f.contains('num_step')) 'num_step': '${r.steps}',
      if (f.contains('speed')) 'speed': _num(r.speed),
      if (f.contains('seed') && r.seed >= 0) 'seed': '${r.seed}',
      if (f.contains('effect_preset') && r.preset.isNotEmpty) 'effect_preset': r.preset,
      if (f.contains('wav_bits') && api.wavBits.contains('24')) 'wav_bits': '24',
    };
    final boundary = '----mm6-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final body = multipartBody(fields, boundary);
    onProgress?.call(const NarrationProgress(NarrationPhase.connecting));
    final started = DateTime.now();
    final res = await _send(
      'POST',
      _url(api.generate!),
      headers: {'content-type': 'multipart/form-data; boundary=$boundary', 'accept': 'audio/wav'},
      body: body,
      timeout: timeout,
      cancel: cancel,
      onSent: () => onProgress?.call(NarrationProgress(NarrationPhase.generating, expected: _expected(r))),
      onBytes: (got, total) =>
          onProgress?.call(NarrationProgress(NarrationPhase.receiving, received: got, total: total)),
    );
    final audio = _audio(res, route: 'generate', fallbackSeed: r.seed);
    _learn(
      r,
      double.tryParse(res.headers.value('x-gen-time') ?? '') ??
          DateTime.now().difference(started).inMilliseconds / 1000,
    );
    return audio;
  }

  Future<NarrationAudio> _postEleven(
    VoiceStudioApi api,
    NarrationRequest r,
    Duration timeout,
    NarrationCancel? cancel,
    void Function(NarrationProgress)? onProgress,
  ) async {
    final voice = r.voiceId.isEmpty ? 'default' : r.voiceId;
    final path = api.eleven!.replaceFirst(RegExp(r'\{[^}]+\}'), Uri.encodeComponent(voice));
    final json = <String, Object?>{
      'text': r.text,
      if (r.language != NarrationLanguage.auto) 'language_code': r.language.code,
      'voice_settings': {'speed': r.speed},
      if (r.seed >= 0) 'seed': r.seed,
    };
    onProgress?.call(const NarrationProgress(NarrationPhase.connecting));
    final started = DateTime.now();
    final res = await _send(
      'POST',
      _url(path, {'output_format': 'wav_44100'}),
      headers: {'content-type': 'application/json', 'accept': 'audio/wav'},
      body: utf8.encode(jsonEncode(json)),
      timeout: timeout,
      cancel: cancel,
      onSent: () => onProgress?.call(NarrationProgress(NarrationPhase.generating, expected: _expected(r))),
      onBytes: (got, total) =>
          onProgress?.call(NarrationProgress(NarrationPhase.receiving, received: got, total: total)),
    );
    final audio = _audio(res, route: 'elevenlabs', fallbackSeed: r.seed);
    _learn(r, DateTime.now().difference(started).inMilliseconds / 1000);
    return audio;
  }

  /// The WAV in a speech response, or the error it carries.
  NarrationAudio _audio(_Response r, {required String route, required int fallbackSeed}) {
    _check(r);
    final info = parseWav(r.body);
    if (info == null) {
      final type = r.headers.contentType?.mimeType ?? '';
      throw NarrationException(NarrationErrorKind.badAudio, type.isEmpty ? 'not a WAV file' : type, r.status);
    }
    final reported = double.tryParse(r.headers.value('x-audio-duration') ?? '');
    return NarrationAudio(
      wav: r.body,
      seconds: info.seconds > 0 ? info.seconds : (reported ?? 0),
      seed: int.tryParse(r.headers.value('x-seed') ?? '') ?? fallbackSeed,
      route: route,
    );
  }

  /// Throws for an error answer: busy ones as [_Busy] (retried), the rest
  /// as [NarrationException].
  void _check(_Response r) {
    if (r.status >= 200 && r.status < 300) return;
    final message = _errorText(r);
    if (r.status == 503 || r.status == 429) {
      throw _Busy(parseRetryAfter(r.headers.value('retry-after'), DateTime.now()), message, r.status);
    }
    final kind = switch (r.status) {
      401 || 403 => NarrationErrorKind.unauthorized,
      400 || 404 || 405 || 409 || 413 || 415 || 422 => NarrationErrorKind.rejected,
      504 => NarrationErrorKind.timeout,
      _ => NarrationErrorKind.server,
    };
    throw NarrationException(kind, message, r.status);
  }

  /// [_check] for requests that are not retried: busy is an error too.
  void _require(_Response r) {
    try {
      _check(r);
    } on _Busy catch (b) {
      throw NarrationException(NarrationErrorKind.busy, b.message, b.status);
    }
  }

  /// What an error answer says: FastAPI's `detail` as a string, a list of
  /// field errors or `{status, message}` (the ElevenLabs-style shape).
  static String _errorText(_Response r) => errorText(r.status, r.body);

  @visibleForTesting
  static String errorText(int status, List<int> body) {
    final j = _json(body);
    if (j is Map) {
      final d = j['detail'] ?? j['error'] ?? j['message'];
      if (d is String && d.trim().isNotEmpty) return d.trim();
      if (d is Map) {
        final m = d['message'] ?? d['detail'] ?? d['status'];
        if (m is String && m.trim().isNotEmpty) return m.trim();
      }
      if (d is List && d.isNotEmpty) {
        return [
          for (final e in d.take(4))
            if (e is Map)
              [
                if (e['loc'] is List) (e['loc'] as List).where((x) => x != 'body').join('.'),
                if (e['msg'] is String) e['msg'] as String,
              ].where((s) => s.isNotEmpty).join(': ')
            else
              '$e',
        ].join('; ');
      }
    }
    final t = utf8.decode(body, allowMalformed: true).trim();
    if (t.isEmpty || t.startsWith('<')) return 'HTTP $status';
    return t.length > 300 ? '${t.substring(0, 300)}…' : t;
  }

  // ---- HTTP ---------------------------------------------------------------

  Uri _url(String path, [Map<String, String>? query]) {
    final prefix = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
    return base.replace(path: '$prefix$path', queryParameters: query == null || query.isEmpty ? null : query);
  }

  /// One request. Errors without an answer become [NarrationException]s
  /// (offline, timeout, cancelled); answers of any status are returned.
  Future<_Response> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    required Duration timeout,
    NarrationCancel? cancel,
    VoidCallback? onSent,
    void Function(int received, int total)? onBytes,
  }) async {
    if (_closed || (cancel?.cancelled ?? false)) throw const NarrationException(NarrationErrorKind.cancelled);
    HttpClientRequest? request;
    var aborted = false;
    unawaited(
      cancel?.whenCancelled.then((_) {
        aborted = true;
        request?.abort(const _Aborted());
      }),
    );
    try {
      request = await _http.openUrl(method, url).timeout(connectTimeout + const Duration(seconds: 1));
      if (aborted) {
        request.abort(const _Aborted());
        throw const NarrationException(NarrationErrorKind.cancelled);
      }
      request.followRedirects = method == 'GET';
      headers.forEach(request.headers.set);
      if (_key.isNotEmpty) {
        try {
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_key');
        } on FormatException {
          // Letters a header cannot carry (Persian ones, say): no service
          // has such a key.
          request.abort(const _Aborted());
          throw const NarrationException(NarrationErrorKind.unauthorized, 'the key cannot be sent');
        }
      }
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final pending = request.close();
      onSent?.call();
      final response = await pending.timeout(timeout);
      final total = response.contentLength;
      final out = BytesBuilder(copy: false);
      await readBody(response, cancel: cancel, idle: const Duration(minutes: 2), (chunk) {
        out.add(chunk);
        if (out.length > _maxBytes) {
          throw const NarrationException(NarrationErrorKind.badAudio, 'answer too large');
        }
        if (response.statusCode < 300) onBytes?.call(out.length, total);
      });
      return _Response(response.statusCode, response.headers, out.takeBytes());
    } on NarrationException {
      rethrow;
    } on _Aborted {
      throw const NarrationException(NarrationErrorKind.cancelled);
    } on TimeoutException {
      request?.abort();
      if (aborted || _closed) throw const NarrationException(NarrationErrorKind.cancelled);
      throw const NarrationException(NarrationErrorKind.timeout);
    } on IOException catch (e) {
      if (aborted || _closed) throw const NarrationException(NarrationErrorKind.cancelled);
      throw NarrationException(NarrationErrorKind.offline, switch (e) {
        SocketException(:final osError?) => osError.message,
        SocketException(:final message) || HttpException(:final message) => message,
        _ => '$e',
      });
    }
  }

  /// Largest answer read (a WAV of several minutes is far smaller).
  static const _maxBytes = 512 * 1024 * 1024;

  static Object? _json(List<int> body) {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(body));
    } on FormatException {
      return null;
    }
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : '$v';

  /// The language as VoiceStudio names it (it also takes ISO codes).
  static String _languageName(NarrationLanguage l) => switch (l) {
    NarrationLanguage.persian => 'Persian',
    NarrationLanguage.english => 'English',
    NarrationLanguage.auto => 'Auto',
  };
}

/// `Retry-After` as a wait: delay-seconds or an HTTP date (RFC 9110).
/// Null when absent or unreadable; never negative.
Duration? parseRetryAfter(String? value, DateTime now) {
  final v = value?.trim();
  if (v == null || v.isEmpty) return null;
  final secs = int.tryParse(v);
  if (secs != null) return Duration(seconds: math.max(0, secs));
  try {
    final at = HttpDate.parse(v);
    final d = at.difference(now.toUtc());
    return d.isNegative ? Duration.zero : d;
  } on Object {
    return null;
  }
}

/// A multipart/form-data body of text fields (UTF-8).
@visibleForTesting
Uint8List multipartBody(Map<String, String> fields, String boundary) {
  final b = BytesBuilder(copy: false);
  for (final e in fields.entries) {
    b
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('content-disposition: form-data; name="${e.key}"\r\n'))
      ..add(utf8.encode('content-type: text/plain; charset=utf-8\r\n\r\n'))
      ..add(utf8.encode(e.value))
      ..add(utf8.encode('\r\n'));
  }
  b.add(utf8.encode('--$boundary--\r\n'));
  return b.takeBytes();
}

/// Routes and form fields of a VoiceStudio, from its OpenAPI document.
@immutable
class VoiceStudioApi {
  const VoiceStudioApi({
    this.discovered = false,
    this.generate,
    this.fields = const {},
    this.wavBits = const [],
    this.eleven,
    this.profiles,
    this.presets,
    this.budget,
    this.engines,
    this.modelStatus,
    this.version = '',
  });

  /// What the VoiceStudio documentation describes, used when the service
  /// does not publish `/openapi.json`.
  static const documented = VoiceStudioApi(
    generate: '/generate',
    fields: {'text', 'language', 'profile_id', 'num_step', 'speed', 'seed', 'effect_preset'},
    eleven: '/elevenlabs/v1/text-to-speech/{voice_id}',
    profiles: '/profiles',
    presets: '/engines/effects/presets',
  );

  /// Longest text the ElevenLabs-compatible route takes.
  static const elevenMaxChars = 4096;

  /// Read from the service rather than assumed.
  final bool discovered;

  /// Multipart speech route and its fields; null when absent.
  final String? generate;
  final Set<String> fields;
  final List<String> wavBits;

  /// ElevenLabs-compatible speech route (`{voice_id}` in the path).
  final String? eleven;
  final String? profiles;
  final String? presets;
  final String? budget;
  final String? engines;
  final String? modelStatus;
  final String version;

  /// Null when [doc] is not an OpenAPI document.
  static VoiceStudioApi? fromOpenApi(Object? doc) {
    if (doc is! Map || doc['paths'] is! Map) return null;
    final paths = (doc['paths'] as Map).cast<String, Object?>();
    final schemas = (doc['components'] is Map && (doc['components'] as Map)['schemas'] is Map)
        ? ((doc['components'] as Map)['schemas'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    Map<String, Object?>? op(String path, String method) {
      final p = paths[path];
      if (p is! Map) return null;
      final o = p[method];
      return o is Map ? o.cast<String, Object?>() : null;
    }

    Map<String, Object?>? resolve(Object? schema) {
      var s = schema;
      for (var i = 0; i < 8 && s is Map && s[r'$ref'] is String; i++) {
        s = schemas[(s[r'$ref'] as String).split('/').last];
      }
      return s is Map ? s.cast<String, Object?>() : null;
    }

    String? generate;
    var fields = <String>{};
    var wavBits = <String>[];
    final gen = op('/generate', 'post');
    final form = gen?['requestBody'] is Map ? ((gen!['requestBody'] as Map)['content'] as Map?) : null;
    final multipart = form?['multipart/form-data'];
    if (multipart is Map) {
      final schema = resolve(multipart['schema']);
      final props = schema?['properties'];
      if (props is Map && props.containsKey('text')) {
        generate = '/generate';
        fields = {for (final k in props.keys) '$k'};
        final bits = resolve(props['wav_bits']);
        if (bits?['enum'] is List) wavBits = [for (final b in bits!['enum'] as List) '$b'];
      }
    }
    String? eleven;
    final tts = RegExp(r'^/elevenlabs/v1/text-to-speech/\{[^}/]+\}$');
    for (final path in paths.keys) {
      if (tts.hasMatch(path) && op(path, 'post') != null) {
        eleven = path;
        break;
      }
    }
    String? get(String path) => op(path, 'get') != null ? path : null;
    final info = doc['info'];
    return VoiceStudioApi(
      discovered: true,
      generate: generate,
      fields: Set.unmodifiable(fields),
      wavBits: List.unmodifiable(wavBits),
      eleven: eleven,
      profiles: get('/profiles'),
      presets: get('/engines/effects/presets'),
      budget: get('/generate/budget'),
      engines: get('/engines/tts'),
      modelStatus: get('/model/status'),
      version: info is Map && info['version'] is String ? info['version'] as String : '',
    );
  }
}

/// The service's time budget for a generation, in seconds.
@immutable
class _Budget {
  const _Budget({this.modelLoad = 1200, this.executionBase = 600, this.progressExtensionCap = 1800});

  factory _Budget.fromJson(Object? j) {
    if (j is! Map) return const _Budget();
    double n(String k, double def) => switch (j[k]) {
      final num v when v.isFinite && v > 0 => v.toDouble(),
      _ => def,
    };
    return _Budget(
      modelLoad: n('modelLoad', 1200),
      executionBase: n('executionBase', 600),
      progressExtensionCap: n('progressExtensionCap', 1800),
    );
  }

  final double modelLoad;
  final double executionBase;
  final double progressExtensionCap;
}

class _Response {
  _Response(this.status, this.headers, this.body);
  final int status;
  final HttpHeaders headers;
  final Uint8List body;
}

/// A busy answer, retried by [VoiceStudioClient._busyRetry].
class _Busy implements Exception {
  const _Busy(this.retryAfter, this.message, this.status);
  final Duration? retryAfter;
  final String message;
  final int status;
}

class _Aborted implements Exception {
  const _Aborted();
}

extension on NarrationRequest {
  NarrationRequest copyWithText(String text) => NarrationRequest(
    text: text,
    language: language,
    voiceId: voiceId,
    speed: speed,
    steps: steps,
    seed: seed,
    preset: preset,
  );
}
