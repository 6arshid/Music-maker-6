import 'dart:convert';

import 'ai_client.dart';
import 'ai_http.dart';

/// Gemini over Google's Interactions API.
class GeminiClient implements AiClient {
  GeminiClient(this._http);

  final AiHttp _http;

  static bool isChatModel(String id) =>
      id.startsWith('gemini-') &&
      !RegExp('tts|live|image|transcribe|embedding|robotics|audio|computer|translate').hasMatch(id);

  @override
  Future<List<AiModel>> models() async {
    final j = await _http.getJson('/v1beta/models?pageSize=1000');
    final list = [
      for (final m in (j['models'] as List? ?? const []).whereType<Map<String, Object?>>())
        if ('${m['name']}'.replaceFirst('models/', '') case final id when isChatModel(id))
          AiModel(id, m['displayName'] as String? ?? ''),
    ];
    // Its list starts with the oldest.
    return list.reversed.toList();
  }

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) => _GeminiSession(_http, model, system, tools, earlier);

  @override
  void close() => _http.close();
}

/// What an error object of the Interactions API means ([e] has it as
/// `error`); it carries no HTTP status.
AiException geminiFailure(AiHttp http, Map<String, Object?> e) {
  final text = jsonEncode(e);
  final t = text.toLowerCase();
  final status = t.contains(RegExp('resource_exhausted|overloaded|unavailable|rate_limit'))
      ? 429
      : t.contains('invalid')
      ? 400
      : 500;
  return http.errorFor(status, text);
}

class _GeminiSession implements AiSession {
  _GeminiSession(this._http, this._model, this._system, List<AiTool> tools, List<AiSaid> earlier)
    : _tools = [
        for (final t in tools)
          {'type': 'function', 'name': t.name, 'description': t.description, 'parameters': t.parameters},
      ] {
    for (final s in earlier) {
      _steps.add({'type': s.byUser ? 'user_input' : 'model_output', 'content': _text(s.text)});
    }
  }

  final AiHttp _http;
  final String _model;
  final String _system;
  final List<Map<String, Object?>> _tools;
  final _steps = <Map<String, Object?>>[];

  static List<Object?> _text(String text) => [
    {'type': 'text', 'text': text},
  ];

  @override
  void addUser(String text) => _steps.add({'type': 'user_input', 'content': _text(text)});

  @override
  void addResults(List<AiToolResult> results) {
    for (final r in results) {
      _steps.add({
        'type': 'function_result',
        'name': r.call.name,
        'call_id': r.call.id,
        'result': _text(r.text),
        if (r.isError) 'is_error': true,
      });
    }
  }

  @override
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel}) async {
    final steps = <int, Map<String, Object?>>{};
    final arguments = <int, StringBuffer>{};
    Map<String, Object?>? end;
    await _http.postEvents(
      '/v1beta/interactions?alt=sse',
      {
        'model': _model,
        'system_instruction': _system,
        'input': _steps,
        if (_tools.isNotEmpty) 'tools': _tools,
        'store': false,
        'stream': true,
      },
      (event, e) {
        final i = (e['index'] as num?)?.toInt() ?? 0;
        switch (e['event_type'] ?? event) {
          case 'step.start':
            steps[i] = {...?e['step'] as Map<String, Object?>?};
          case 'step.delta':
            final step = steps[i];
            final d = e['delta'];
            if (step == null || d is! Map) return;
            switch (d['type']) {
              case 'text':
                _append(step, '${d['text'] ?? ''}');
                onText?.call('${d['text'] ?? ''}');
              case 'thought_signature':
                step['signature'] = d['signature'];
              case 'thought_summary':
                if (d['content'] case final Object part) step['summary'] = [...?step['summary'] as List?, part];
              case 'arguments_delta':
                (arguments[i] ??= StringBuffer()).write(d['arguments'] ?? '');
            }
          case 'interaction.completed':
            end = e['interaction'] as Map<String, Object?>?;
          case 'error':
            throw geminiFailure(_http, e);
        }
      },
      cancel: cancel,
    );
    final whole = end;
    if (whole == null) throw const AiException(AiErrorKind.server, 'The answer broke off.');
    final status = whole['status'];
    if (status == 'failed') {
      final errors = whole['errors'];
      throw geminiFailure(_http, {'error': errors is List ? errors.firstOrNull : whole['error']});
    }

    final text = StringBuffer();
    final calls = <AiToolCall>[];
    for (final i in steps.keys.toList()..sort()) {
      final step = steps[i]!;
      switch (step['type']) {
        case 'model_output':
          for (final part in (step['content'] as List? ?? const []).whereType<Map<String, Object?>>()) {
            if (part['type'] == 'text') text.write(part['text'] ?? '');
          }
        case 'function_call':
          final streamed = arguments[i]?.toString() ?? '';
          final given = step['arguments'];
          final call = streamed.isNotEmpty
              ? toolCall('${step['id']}', '${step['name']}', streamed)
              : AiToolCall(
                  id: '${step['id']}',
                  name: '${step['name']}',
                  arguments: given is Map<String, Object?> ? given : const {},
                );
          step['arguments'] = call.arguments;
          calls.add(call);
      }
      _steps.add(step);
    }
    final cut = status == 'incomplete';
    return AiTurn(
      text: text.toString(),
      calls: cut ? const [] : calls,
      stop: cut
          ? AiStop.cutOff
          : calls.isNotEmpty
          ? AiStop.tools
          : AiStop.done,
    );
  }

  /// Adds streamed text to the last text part of [step].
  static void _append(Map<String, Object?> step, String piece) {
    final parts = [...?step['content'] as List?];
    final last = parts.lastOrNull;
    if (last is Map<String, Object?> && last['type'] == 'text') {
      parts[parts.length - 1] = {...last, 'text': '${last['text'] ?? ''}$piece'};
    } else {
      parts.add({'type': 'text', 'text': piece});
    }
    step['content'] = parts;
  }
}
