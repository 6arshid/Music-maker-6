// The five AI services, each against a server on this computer that speaks
// its protocol.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:edner_records_6/services/ai/ai_http.dart';
import 'package:edner_records_6/services/ai/claude_messages.dart';
import 'package:edner_records_6/services/ai/gemini_interactions.dart';
import 'package:edner_records_6/services/ai/openai_responses.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_voicestudio.dart' show Reply;

const key = 'sk-test-1234567890abcdef';

const tool = AiTool(
  name: 'set_song',
  description: 'Sets the tempo.',
  parameters: {
    'type': 'object',
    'properties': {
      'tempo': {'type': 'number'},
    },
  },
);

void main() {
  late FakeAiServer server;
  setUp(() async {
    server = await FakeAiServer.start();
    addTearDown(server.close);
  });

  AiClient client(AiService s) {
    final c = createAiClient(s, key, base: server.base, retryWait: const Duration(milliseconds: 5));
    addTearDown(c.close);
    return c;
  }

  AiSession session(AiService s, {List<AiSaid> earlier = const []}) =>
      client(s).start(model: s.defaultModel, system: 'Be a musician.', tools: const [tool], earlier: earlier);

  Future<AiException> failure(Future<Object?> f) async {
    try {
      await f;
    } on AiException catch (e) {
      return e;
    }
    fail('it did not fail');
  }

  /// One turn that thinks, talks and calls the tool, then one that ends,
  /// in the protocol of each service.
  final turns = <AiService, (Reply, Reply)>{
    AiService.claude: (
      sse(named: true, [
        {'type': 'message_start', 'message': <String, Object?>{}},
        {
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'thinking', 'thinking': '', 'signature': ''},
        },
        {
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'signature_delta', 'signature': 'SIGNED'},
        },
        {'type': 'content_block_stop', 'index': 0},
        {
          'type': 'content_block_start',
          'index': 1,
          'content_block': {'type': 'text', 'text': ''},
        },
        {
          'type': 'content_block_delta',
          'index': 1,
          'delta': {'type': 'text_delta', 'text': 'باشه، '},
        },
        {
          'type': 'content_block_delta',
          'index': 1,
          'delta': {'type': 'text_delta', 'text': '90.'},
        },
        {
          'type': 'content_block_start',
          'index': 2,
          'content_block': {'type': 'tool_use', 'id': 'c1', 'name': 'set_song', 'input': <String, Object?>{}},
        },
        {
          'type': 'content_block_delta',
          'index': 2,
          'delta': {'type': 'input_json_delta', 'partial_json': '{"tem'},
        },
        {
          'type': 'content_block_delta',
          'index': 2,
          'delta': {'type': 'input_json_delta', 'partial_json': 'po": 90}'},
        },
        {
          'type': 'message_delta',
          'delta': {'stop_reason': 'tool_use'},
        },
        {'type': 'message_stop'},
      ]),
      sse(named: true, [
        {
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'text', 'text': ''},
        },
        {
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'text_delta', 'text': 'Done.'},
        },
        {
          'type': 'message_delta',
          'delta': {'stop_reason': 'end_turn'},
        },
        {'type': 'message_stop'},
      ]),
    ),
    for (final s in const [AiService.chatgpt, AiService.grok])
      s: (
        sse(named: true, [
          {'type': 'response.output_text.delta', 'delta': 'باشه، '},
          {'type': 'response.output_text.delta', 'delta': '90.'},
          {
            'type': 'response.completed',
            'response': {
              'status': 'completed',
              'output': [
                {'type': 'reasoning', 'id': 'r1', 'encrypted_content': 'SIGNED', 'summary': <Object?>[]},
                {
                  'type': 'message',
                  'role': 'assistant',
                  'content': [
                    {'type': 'output_text', 'text': 'باشه، 90.'},
                  ],
                },
                {'type': 'function_call', 'call_id': 'c1', 'name': 'set_song', 'arguments': '{"tempo": 90}'},
              ],
            },
          },
        ]),
        sse(named: true, [
          {'type': 'response.output_text.delta', 'delta': 'Done.'},
          {
            'type': 'response.output_item.done',
            'output_index': 0,
            'item': {
              'type': 'message',
              'role': 'assistant',
              'content': [
                {'type': 'output_text', 'text': 'Done.'},
              ],
            },
          },
          {
            'type': 'response.completed',
            'response': {'status': 'completed', 'output': <Object?>[]},
          },
        ]),
      ),
    AiService.deepseek: (
      sse(done: true, [
        for (final delta in <Map<String, Object?>>[
          {'role': 'assistant', 'content': null, 'reasoning_content': 'SIG'},
          {'reasoning_content': 'NED'},
          {'content': 'باشه، '},
          {'content': '90.'},
          {
            'tool_calls': [
              {
                'index': 0,
                'id': 'c1',
                'type': 'function',
                'function': {'name': 'set_song', 'arguments': ''},
              },
            ],
          },
          {
            'tool_calls': [
              {
                'index': 0,
                'function': {'arguments': '{"tempo": 90}'},
              },
            ],
          },
        ])
          {
            'choices': [
              {'index': 0, 'delta': delta, 'finish_reason': null},
            ],
          },
        {
          'choices': [
            {'index': 0, 'delta': <String, Object?>{}, 'finish_reason': 'tool_calls'},
          ],
        },
      ]),
      sse(done: true, [
        {
          'choices': [
            {
              'index': 0,
              'delta': {'content': 'Done.'},
              'finish_reason': null,
            },
          ],
        },
        {
          'choices': [
            {'index': 0, 'delta': <String, Object?>{}, 'finish_reason': 'stop'},
          ],
        },
      ]),
    ),
    AiService.gemini: (
      sse([
        {
          'event_type': 'step.start',
          'index': 0,
          'step': {'type': 'thought'},
        },
        {
          'event_type': 'step.delta',
          'index': 0,
          'delta': {'type': 'thought_signature', 'signature': 'SIGNED'},
        },
        {
          'event_type': 'step.start',
          'index': 1,
          'step': {'type': 'model_output'},
        },
        {
          'event_type': 'step.delta',
          'index': 1,
          'delta': {'type': 'text', 'text': 'باشه، '},
        },
        {
          'event_type': 'step.delta',
          'index': 1,
          'delta': {'type': 'text', 'text': '90.'},
        },
        {
          'event_type': 'step.start',
          'index': 2,
          'step': {'type': 'function_call', 'id': 'c1', 'name': 'set_song', 'arguments': <String, Object?>{}},
        },
        {
          'event_type': 'step.delta',
          'index': 2,
          'delta': {'type': 'arguments_delta', 'arguments': '{"tempo": 90}'},
        },
        {
          'event_type': 'interaction.completed',
          'interaction': {'status': 'requires_action'},
        },
      ]),
      sse([
        {
          'event_type': 'step.start',
          'index': 0,
          'step': {'type': 'model_output'},
        },
        {
          'event_type': 'step.delta',
          'index': 0,
          'delta': {'type': 'text', 'text': 'Done.'},
        },
        {
          'event_type': 'interaction.completed',
          'interaction': {'status': 'completed'},
        },
      ]),
    ),
  };

  // The built-in assistant has no service (see offline_assistant_test).
  for (final s in AiService.values.where((s) => s.chats && !s.keyless)) {
    test('${s.label}: talks, uses a tool, gets the result and ends', () async {
      // A local server speaks the same as DeepSeek.
      final (first, second) = turns[s] ?? turns[AiService.deepseek]!;
      server.replies.addAll([first, second]);
      final chat = session(s, earlier: const [(byUser: true, text: 'Hello'), (byUser: false, text: 'Hi')])
        ..addUser('Make it slower');
      final heard = <String>[];
      final turn = await chat.send(onText: heard.add);
      expect(heard, ['باشه، ', '90.'], reason: 'as it comes');
      expect(turn.text, 'باشه، 90.');
      expect(turn.stop, AiStop.tools);
      expect(turn.calls.single.name, 'set_song');
      expect(turn.calls.single.arguments, {'tempo': 90});

      chat.addResults([AiToolResult(call: turn.calls.single, text: 'Tempo 90')]);
      final end = await chat.send();
      expect(end.text, 'Done.');
      expect(end.stop, AiStop.done);
      expect(end.calls, isEmpty);

      final asked = server.seen.first;
      expect(asked.method, 'POST');
      final header = switch (s) {
        AiService.claude => asked.headers['x-api-key'],
        AiService.gemini => asked.headers['x-goog-api-key'],
        AiService.local => asked.headers['authorization'],
        _ => asked.headers['authorization']!.replaceFirst('Bearer ', ''),
      };
      expect(header, s.address ? isNull : key, reason: 'a server on this computer gets no key');
      expect('${asked.uri}', isNot(contains(key)), reason: 'a key in an address ends up in logs');
      expect(server.body(0)['stream'], isTrue);
      final again = server.seen[1].text;
      expect(again, contains('SIGNED'), reason: 'its thinking goes back as it came');
      expect(again, contains('Tempo 90'));
      expect(again, contains('Make it slower'));
      expect(again, contains('Be a musician.'));
    });

    test('${s.label}: a wrong key, an empty account, a busy service', () async {
      Reply error(int status, String code, String message) => Reply.json(status, {
        'error': {'type': code, 'code': code, 'message': message},
      });
      server.replies.add(error(401, 'invalid_api_key', 'Incorrect API key provided: $key'));
      final wrong = await failure(client(s).models());
      expect(wrong.kind, AiErrorKind.unauthorized);
      // A local server is given no key (its "key" is its address).
      if (!s.address) expect('$wrong', isNot(contains(key)), reason: 'never shown, not even by the service');

      server.replies
        ..clear()
        ..add(error(402, 'insufficient_quota', 'You have no credit'));
      expect((await failure(client(s).models())).kind, AiErrorKind.noCredit);

      server.seen.clear();
      server.replies
        ..clear()
        ..add(error(429, 'rate_limit', 'Slow down'));
      expect((await failure(client(s).models())).kind, AiErrorKind.busy);
      expect(server.seen, hasLength(3), reason: 'asked again twice');
    });
  }

  test('Claude: the version, the fallback for declined requests, and caching', () async {
    server.replies.add(turns[AiService.claude]!.$2);
    final chat = session(AiService.claude)..addUser('Hi');
    await chat.send();
    final asked = server.seen.single;
    expect(asked.path, '/v1/messages');
    expect(asked.headers['anthropic-version'], ClaudeClient.version);
    expect(asked.headers['anthropic-beta'], ClaudeClient.fallbackBeta);
    expect(server.body(0)['fallbacks'], 'default');
    expect(server.body(0).containsKey('thinking'), isFalse, reason: 'it thinks by itself');
    expect(ClaudeClient.hasFallback('claude-haiku-5-5'), isFalse);
  });

  test('Claude: what it declines is not an answer', () async {
    server.replies.add(
      sse([
        {
          'type': 'message_delta',
          'delta': {
            'stop_reason': 'refusal',
            'stop_details': {'category': 'bio', 'explanation': 'Not this.'},
          },
        },
        {'type': 'message_stop'},
      ]),
    );
    final turn = await (session(AiService.claude)..addUser('x')).send();
    expect(turn.stop, AiStop.refused);
    expect(turn.note, 'Not this.');
  });

  test('an answer that breaks off is an error, not half an answer', () async {
    server.replies.add(
      sse([
        {'type': 'response.output_text.delta', 'delta': 'Hal'},
      ]),
    );
    final e = await failure((session(AiService.chatgpt)..addUser('x')).send());
    expect(e.kind, AiErrorKind.server);
  });

  test('an error in the middle of the stream', () async {
    server.replies.add(
      sse([
        {
          'type': 'error',
          'error': {'type': 'overloaded_error', 'message': 'Overloaded'},
        },
      ]),
    );
    expect((await failure((session(AiService.claude)..addUser('x')).send())).kind, AiErrorKind.busy);
  });

  test('arguments that are no JSON are a problem of the call', () {
    final call = toolCall('1', 'play', '{"what": ');
    expect(call.problem, isNotNull);
    expect(call.arguments, isEmpty);
    expect(toolCall('1', 'play', '').problem, isNull, reason: 'no arguments at all are fine');
    expect(toolCall('1', 'play', '[1]').problem, isNotNull);
  });

  test('stopping ends the request at once, also in the middle of an answer', () async {
    final reply = sse([
      {'type': 'response.output_text.delta', 'delta': 'A long answer'},
      {'type': 'response.output_text.delta', 'delta': ' that never ends'},
    ]);
    server.replies.add(Reply(200, reply.body, type: reply.type, stallAfter: reply.body.length ~/ 2));
    final cancel = AiCancel();
    final chat = session(AiService.grok)..addUser('x');
    final e = failure(chat.send(cancel: cancel, onText: (_) => cancel.cancel()));
    expect((await e.timeout(const Duration(seconds: 5))).kind, AiErrorKind.cancelled);
  });

  test('nothing there: offline', () async {
    final claude = client(AiService.claude);
    await server.close();
    expect((await failure(claude.models())).kind, AiErrorKind.offline);
  });

  test('a redirect is not followed: the key stays with its service', () async {
    final other = await FakeAiServer.start();
    addTearDown(other.close);
    other.replies.add(Reply.json(200, {'data': <Object?>[]}));
    server.replies.add(Reply(302, const [], headers: {'location': '${other.base}/v1/models'}));
    await failure(client(AiService.chatgpt).models());
    expect(other.seen, isEmpty);
  });

  test('a key that cannot be one is not sent', () async {
    final c = createAiClient(AiService.chatgpt, 'کلید من', base: server.base);
    addTearDown(c.close);
    expect((await failure(c.models())).kind, AiErrorKind.unauthorized);
    expect(server.seen, isEmpty);
  });

  test('only models for conversations are offered', () async {
    server.replies.add(
      Reply.json(200, {
        'data': [
          {'id': 'gpt-6.2-sol', 'created': 20},
          {'id': 'gpt-5', 'created': 10},
          {'id': 'gpt-realtime-2.1-mini', 'created': 30},
          {'id': 'whisper-1', 'created': 1},
        ],
      }),
    );
    expect([for (final m in await client(AiService.chatgpt).models()) m.id], ['gpt-6.2-sol', 'gpt-5']);
    expect(ResponsesClient.grokChatModel('grok-4.7'), isTrue);
    expect(ResponsesClient.grokChatModel('grok-imagine-image'), isFalse);
    expect(GeminiClient.isChatModel('gemini-4-hydrogen'), isTrue);
    expect(GeminiClient.isChatModel('gemini-3.8-flash-tts'), isFalse);
  });

  test('events are put together from whatever pieces arrive', () {
    final events = <(String, String)>[];
    final p = SseParser((event, data) => events.add((event, data)));
    for (final line in const [': hello', 'event: a', 'data: 1', 'data: 2', '', 'data:3', '', '', 'id: 7', '']) {
      p.line(line);
    }
    expect(events, [('a', '1\n2'), ('', '3')]);
    expect(jsonDecode('"ok"'), 'ok');
  });
}
