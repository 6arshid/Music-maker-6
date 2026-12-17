import 'dart:convert';

import 'ai_client.dart';
import 'ai_http.dart';

/// ChatGPT and Grok: both speak the Responses API that OpenAI designed.
class ResponsesClient implements AiClient {
  ResponsesClient(this._http, {required this.isChatModel});

  final AiHttp _http;

  /// The services list their image, speech and other models too.
  final bool Function(String id) isChatModel;

  static bool openAiChatModel(String id) =>
      id.startsWith('gpt-') &&
      !RegExp('image|realtime|live|transcribe|tts|audio|search|instruct|cyber|translate').hasMatch(id) &&
      !RegExp(r'^gpt-(3|4$|4-)').hasMatch(id);

  static bool grokChatModel(String id) =>
      id.startsWith('grok-') && !RegExp('image|imagine|video|voice|tts|stt|embedding').hasMatch(id);

  @override
  Future<List<AiModel>> models() async {
    final j = await _http.getJson('/v1/models');
    final list = [
      for (final m in (j['data'] as List? ?? const []).whereType<Map<String, Object?>>())
        if (m['id'] case final String id when isChatModel(id)) (id, (m['created'] as num?)?.toInt() ?? 0),
    ]..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.compareTo(b.$1));
    return [for (final (id, _) in list) AiModel(id)];
  }

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) => _ResponsesSession(_http, model, system, tools, earlier);

  @override
  void close() => _http.close();
}

class _ResponsesSession implements AiSession {
  _ResponsesSession(this._http, this._model, this._system, List<AiTool> tools, List<AiSaid> earlier)
    : _tools = [
        for (final t in tools)
          {
            'type': 'function',
            'name': t.name,
            'description': t.description,
            'parameters': t.parameters,
            'strict': false,
          },
      ] {
    for (final s in earlier) {
      _input.add({'role': s.byUser ? 'user' : 'assistant', 'content': s.text});
    }
  }

  final AiHttp _http;
  final String _model;
  final String _system;
  final List<Map<String, Object?>> _tools;
  final _input = <Map<String, Object?>>[];

  @override
  void addUser(String text) => _input.add({'role': 'user', 'content': text});

  @override
  void addResults(List<AiToolResult> results) {
    for (final r in results) {
      _input.add({
        'type': 'function_call_output',
        'call_id': r.call.id,
        // There is no field that says it failed.
        'output': r.isError ? 'ERROR: ${r.text}' : r.text,
      });
    }
  }

  @override
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel}) async {
    Map<String, Object?>? response;
    final items = <int, Map<String, Object?>>{};
    await _http.postEvents(
      '/v1/responses',
      {
        'model': _model,
        'instructions': _system,
        'input': _input,
        if (_tools.isNotEmpty) 'tools': _tools,
        // Nothing stays on their servers, so the reasoning travels with the
        // conversation, encrypted.
        'store': false,
        'include': const ['reasoning.encrypted_content'],
        'stream': true,
      },
      (event, e) {
        switch (e['type'] ?? event) {
          case 'response.output_text.delta':
            onText?.call('${e['delta'] ?? ''}');
          case 'response.output_item.done':
            if (e['item'] case final Map<String, Object?> item) items[(e['output_index'] as num?)?.toInt() ?? 0] = item;
          case 'response.completed' || 'response.incomplete' || 'response.failed':
            response = e['response'] as Map<String, Object?>?;
          case 'error':
            throw _failure(e['error'] is Map ? e : {'error': e});
        }
      },
      cancel: cancel,
    );
    final r = response;
    if (r == null) throw const AiException(AiErrorKind.server, 'The answer broke off.');
    if (r['status'] == 'failed') throw _failure(r);

    var output = [...(r['output'] as List? ?? const []).whereType<Map<String, Object?>>()];
    if (output.isEmpty) output = [for (final i in items.keys.toList()..sort()) items[i]!];
    final text = StringBuffer();
    final calls = <AiToolCall>[];
    var refused = false;
    for (final item in output) {
      switch (item['type']) {
        case 'message':
          for (final part in (item['content'] as List? ?? const []).whereType<Map<String, Object?>>()) {
            if (part['type'] == 'output_text') text.write(part['text'] ?? '');
            if (part['type'] == 'refusal') {
              refused = true;
              text.write(part['refusal'] ?? '');
            }
          }
        case 'function_call':
          calls.add(toolCall('${item['call_id']}', '${item['name']}', '${item['arguments'] ?? ''}'));
      }
    }
    _input.addAll(output);
    final details = r['incomplete_details'];
    final reason = details is Map ? '${details['reason'] ?? ''}' : '';
    final cut = r['status'] == 'incomplete';
    return AiTurn(
      text: text.toString(),
      calls: cut ? const [] : calls,
      note: reason,
      stop: cut
          ? (reason == 'content_filter' ? AiStop.refused : AiStop.cutOff)
          : calls.isNotEmpty
          ? AiStop.tools
          : refused
          ? AiStop.refused
          : AiStop.done,
    );
  }

  /// An error inside the stream has no status of its own.
  AiException _failure(Map<String, Object?> j) {
    final text = jsonEncode(j);
    return _http.errorFor(text.contains(RegExp('rate_limit|overloaded')) ? 429 : 500, text);
  }
}
