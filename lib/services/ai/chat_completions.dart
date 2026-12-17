import 'dart:convert';

import 'ai_client.dart';
import 'ai_http.dart';

/// DeepSeek over its Chat Completions API.
class ChatCompletionsClient implements AiClient {
  ChatCompletionsClient(this._http);

  final AiHttp _http;

  @override
  Future<List<AiModel>> models() async {
    final j = await _http.getJson('/models');
    return [
      for (final m in (j['data'] as List? ?? const []).whereType<Map<String, Object?>>())
        if (m['id'] case final String id) AiModel(id),
    ];
  }

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) => _ChatSession(_http, model, system, tools, earlier);

  @override
  void close() => _http.close();
}

class _ChatSession implements AiSession {
  _ChatSession(this._http, this._model, String system, List<AiTool> tools, List<AiSaid> earlier)
    : _tools = [
        for (final t in tools)
          {
            'type': 'function',
            'function': {'name': t.name, 'description': t.description, 'parameters': t.parameters},
          },
      ] {
    _messages.add({'role': 'system', 'content': system});
    for (final s in earlier) {
      _messages.add({'role': s.byUser ? 'user' : 'assistant', 'content': s.text});
    }
  }

  final AiHttp _http;
  final String _model;
  final List<Map<String, Object?>> _tools;
  final _messages = <Map<String, Object?>>[];

  @override
  void addUser(String text) => _messages.add({'role': 'user', 'content': text});

  @override
  void addResults(List<AiToolResult> results) {
    for (final r in results) {
      _messages.add({
        'role': 'tool',
        'tool_call_id': r.call.id,
        // There is no field that says it failed.
        'content': r.isError ? 'ERROR: ${r.text}' : r.text,
      });
    }
  }

  @override
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel}) async {
    final text = StringBuffer();
    final reasoning = StringBuffer();
    final ids = <int, String>{};
    final names = <int, String>{};
    final arguments = <int, StringBuffer>{};
    var finish = '';
    await _http.postEvents(
      '/chat/completions',
      {'model': _model, 'messages': _messages, if (_tools.isNotEmpty) 'tools': _tools, 'stream': true},
      (_, e) {
        if (e['error'] != null) throw _http.errorFor(500, jsonEncode(e));
        final choice = (e['choices'] as List?)?.firstOrNull;
        if (choice is! Map) return;
        if (choice['finish_reason'] case final String f) finish = f;
        final d = choice['delta'];
        if (d is! Map) return;
        if (d['reasoning_content'] case final String s) reasoning.write(s);
        if (d['content'] case final String s when s.isNotEmpty) {
          text.write(s);
          onText?.call(s);
        }
        for (final c in (d['tool_calls'] as List? ?? const []).whereType<Map<String, Object?>>()) {
          final i = (c['index'] as num?)?.toInt() ?? 0;
          if (c['id'] case final String id when id.isNotEmpty) ids[i] = id;
          final f = c['function'];
          if (f is! Map) continue;
          if (f['name'] case final String n when n.isNotEmpty) names[i] = n;
          (arguments[i] ??= StringBuffer()).write(f['arguments'] ?? '');
        }
      },
      cancel: cancel,
    );
    if (finish.isEmpty) throw const AiException(AiErrorKind.server, 'The answer broke off.');
    if (finish == 'insufficient_system_resource' || finish == 'aborted') throw const AiException(AiErrorKind.busy);

    final order = finish == 'tool_calls' ? (names.keys.toList()..sort()) : const <int>[];
    final calls = [for (final i in order) toolCall(ids[i] ?? 'call_$i', names[i]!, arguments[i]?.toString() ?? '')];
    _messages.add({
      'role': 'assistant',
      'content': text.toString(),
      // With tools in play it wants its own reasoning back.
      if (reasoning.isNotEmpty) 'reasoning_content': reasoning.toString(),
      if (calls.isNotEmpty)
        'tool_calls': [
          for (final (n, c) in calls.indexed)
            {
              'id': c.id,
              'type': 'function',
              'function': {'name': c.name, 'arguments': arguments[order[n]]?.toString() ?? '{}'},
            },
        ],
    });
    return AiTurn(
      text: text.toString(),
      calls: calls,
      stop: switch (finish) {
        'tool_calls' => AiStop.tools,
        'length' => AiStop.cutOff,
        'content_filter' => AiStop.refused,
        _ => AiStop.done,
      },
    );
  }
}
