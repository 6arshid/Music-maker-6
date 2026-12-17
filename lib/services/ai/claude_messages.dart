import 'dart:convert';

import 'ai_client.dart';
import 'ai_http.dart';

/// Claude over the Messages API of Anthropic.
class ClaudeClient implements AiClient {
  ClaudeClient(this._http);

  static const version = '2026-10-21';
  static const fallbackBeta = 'server-side-fallback-2026-07-01';

  final AiHttp _http;

  /// Models whose declined requests Anthropic can answer with another one.
  /// That is asked for, so a false alarm of a safety filter does not end
  /// the work.
  static bool hasFallback(String model) =>
      model.startsWith('claude-fable-5') || model.startsWith('claude-opus-5') || model == 'claude-sonnet-5-5';

  @override
  Future<List<AiModel>> models() async {
    final j = await _http.getJson('/v1/models?limit=100');
    return [
      for (final m in (j['data'] as List? ?? const []).whereType<Map<String, Object?>>())
        if (m['id'] case final String id) AiModel(id, m['display_name'] as String? ?? ''),
    ];
  }

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) => _ClaudeSession(_http, model, system, tools, earlier);

  @override
  void close() => _http.close();
}

class _ClaudeSession implements AiSession {
  _ClaudeSession(this._http, this._model, this._system, List<AiTool> tools, List<AiSaid> earlier)
    : _tools = [
        for (final t in tools)
          {'name': t.name, 'description': t.description, 'input_schema': t.parameters, 'eager_input_streaming': true},
      ] {
    for (final s in earlier) {
      _messages.add({'role': s.byUser ? 'user' : 'assistant', 'content': s.text});
    }
  }

  final AiHttp _http;
  final String _model;
  final String _system;
  final List<Map<String, Object?>> _tools;
  final _messages = <Map<String, Object?>>[];

  @override
  void addUser(String text) => _messages.add({'role': 'user', 'content': text});

  @override
  void addResults(List<AiToolResult> results) => _messages.add({
    'role': 'user',
    'content': [
      for (final r in results)
        {'type': 'tool_result', 'tool_use_id': r.call.id, 'content': r.text, if (r.isError) 'is_error': true},
    ],
  });

  @override
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel}) async {
    final fallback = ClaudeClient.hasFallback(_model);
    final blocks = <int, Map<String, Object?>>{};
    final inputs = <int, StringBuffer>{};
    var stop = '';
    var note = '';
    var ended = false;
    await _http.postEvents(
      '/v1/messages',
      {
        'model': _model,
        'max_tokens': 64000,
        'system': _system,
        'messages': _messages,
        if (_tools.isNotEmpty) 'tools': _tools,
        'cache_control': const {'type': 'ephemeral'},
        'stream': true,
        if (fallback) 'fallbacks': 'default',
      },
      (_, e) {
        final i = (e['index'] as num?)?.toInt() ?? 0;
        switch (e['type']) {
          case 'content_block_start':
            blocks[i] = {...?e['content_block'] as Map<String, Object?>?};
          case 'content_block_delta':
            final block = blocks[i];
            final d = e['delta'];
            if (block == null || d is! Map) return;
            void append(String field) => block[field] = '${block[field] ?? ''}${d[field] ?? ''}';
            switch (d['type']) {
              case 'text_delta':
                append('text');
                onText?.call('${d['text'] ?? ''}');
              case 'thinking_delta':
                append('thinking');
              case 'signature_delta':
                append('signature');
              case 'input_json_delta':
                (inputs[i] ??= StringBuffer()).write(d['partial_json'] ?? '');
            }
          case 'message_delta':
            final d = e['delta'];
            if (d is Map && d['stop_reason'] is String) {
              stop = d['stop_reason'] as String;
              final details = d['stop_details'];
              if (details is Map) note = '${details['explanation'] ?? details['category'] ?? ''}';
            }
          case 'message_stop':
            ended = true;
          case 'error':
            final error = e['error'];
            final status = switch (error is Map ? error['type'] : '') {
              'overloaded_error' => 529,
              'rate_limit_error' => 429,
              'authentication_error' => 401,
              'permission_error' => 403,
              'invalid_request_error' => 400,
              _ => 500,
            };
            throw _http.errorFor(status, jsonEncode(e));
        }
      },
      headers: {if (fallback) 'anthropic-beta': ClaudeClient.fallbackBeta},
      cancel: cancel,
    );
    if (!ended) throw const AiException(AiErrorKind.server, 'The answer broke off.');

    final order = blocks.keys.toList()..sort();
    final lastFallback = order.lastIndexWhere((i) => blocks[i]!['type'] == 'fallback');
    final content = <Map<String, Object?>>[];
    final calls = <AiToolCall>[];
    final text = StringBuffer();
    for (final (n, i) in order.indexed) {
      final block = blocks[i]!;
      final type = block['type'];
      // What one model began before another took over is not its
      // successor's: only the text goes back.
      if (n < lastFallback && type != 'text' && type != 'fallback') continue;
      if (type == 'text') {
        if (block['text'] == '') continue;
        text.write(block['text']);
      }
      if (type == 'tool_use') {
        final call = toolCall('${block['id']}', '${block['name']}', inputs[i]?.toString() ?? '');
        block['input'] = call.arguments;
        calls.add(call);
      }
      content.add(block);
    }
    if (content.isNotEmpty) _messages.add({'role': 'assistant', 'content': content});
    return AiTurn(
      text: text.toString(),
      calls: stop == 'tool_use' ? calls : const [],
      note: _http.clean(note),
      stop: switch (stop) {
        'tool_use' => AiStop.tools,
        'max_tokens' || 'model_context_window_exceeded' => AiStop.cutOff,
        'refusal' => AiStop.refused,
        'pause_turn' => AiStop.paused,
        _ => AiStop.done,
      },
    );
  }
}
