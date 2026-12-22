// The conversation with the AI assistant, with a model whose turns the test
// decides; and the keys and the MCP server behind the settings.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/assistant/ai_prefs.dart';
import 'package:edner_records_6/features/assistant/assistant_chat.dart';
import 'package:edner_records_6/features/assistant/mcp_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_narration.dart';

void main() {
  late FakeAi ai;
  late ProviderContainer c;

  Future<void> start([Map<String, Object> prefs = const {'ai.claude.apiKey': 'c-key'}]) async {
    SharedPreferences.setMockInitialValues({'settings.language': 'en', ...prefs});
    ai = FakeAi();
    final temp = '${Directory.systemTemp.path}/mm6_assistant_tests';
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        engineApiProvider.overrideWithValue(FakeEngineApi()),
        appDirsProvider.overrideWithValue(AppDirs(support: temp, cache: temp, documents: temp)),
        ...narrationOverrides(FakeNarration(), FakeHost(), files: {}),
        ...ai.overrides,
      ],
    );
    addTearDown(c.dispose);
    c.listen(assistantChatProvider, (_, _) {});
  }

  setUp(start);

  AssistantChat chat() => c.read(assistantChatProvider);
  AssistantChatNotifier bot() => c.read(assistantChatProvider.notifier);
  List<(ChatKind, String)> said() => [for (final x in chat().items) (x.kind, x.text)];

  Future<void> quiet() async {
    for (var i = 0; i < 200 && chat().busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(chat().busy, isFalse);
  }

  Future<void> tell(String text) async {
    expect(bot().send(text), isTrue);
    await quiet();
  }

  group('the conversation', () {
    test('an answer comes in pieces', () async {
      ai.script.add((_, say, _) {
        say('Hel');
        expect(said().last, (ChatKind.assistant, 'Hel'));
        say('lo.');
        return const AiTurn(text: 'Hello.');
      });
      expect(bot().send('  '), isFalse);
      expect(bot().send(' Hi '), isTrue);
      expect(chat().busy, isTrue);
      expect(bot().send('again'), isFalse, reason: 'one thing at a time');
      await quiet();
      expect(said(), [(ChatKind.user, 'Hi'), (ChatKind.assistant, 'Hello.')]);
      expect(ai.clients, [(AiService.claude, 'c-key')]);
      expect(ai.sessions.single.model, AiService.claude.defaultModel);
      expect(ai.sessions.single.tools, isNotEmpty);
      expect(ai.sessions.single.messages, ['Hi']);
    });

    test('it works in the project and gets to know what came of it', () async {
      ai.script.addAll([
        uses('set_song', {'tempo': 92}),
        uses('set_song', {'tempo': 9000}),
        says('Done.'),
      ]);
      await tell('Slower');
      expect(
        [for (final x in chat().items) (x.kind, x.action)],
        [
          (ChatKind.user, ActionState.done),
          (ChatKind.action, ActionState.done),
          (ChatKind.action, ActionState.failed),
          (ChatKind.assistant, ActionState.done),
        ],
      );
      expect(chat().items[1].text, 'Song settings');
      expect(chat().items[2].detail, contains('between'));
      final results = ai.sessions.single.results;
      expect([for (final r in results) r.isError], [false, true]);

      // The same conversation goes on, and it knows its own changes.
      ai.script.add(says('Sure.'));
      await tell('Thanks');
      expect(ai.sessions, hasLength(1));
      expect(ai.sessions.single.messages.last, 'Thanks');

      // What the user changed it is told.
      c.read(projectProvider.notifier).addTrack();
      ai.script.add(says('I see.'));
      await tell('And now?');
      expect(ai.sessions.single.messages.last, allOf(contains('project changed'), endsWith('And now?')));
    });

    test('a call that cannot be read is sent back, not carried out', () async {
      final before = c.read(projectProvider);
      ai.script.addAll([
        (_, _, _) => const AiTurn(
          calls: [AiToolCall(id: 'x', name: 'clear_song', arguments: {}, problem: 'cut short')],
          stop: AiStop.tools,
        ),
        says('Sorry.'),
      ]);
      await tell('Go');
      expect(c.read(projectProvider), same(before));
      expect(ai.sessions.single.results.single.text, contains('cut short'));
    });

    test('stopping', () async {
      ai.script.addAll([
        uses('set_song', {'tempo': 92}),
        waits(),
      ]);
      bot().send('Go');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(chat().busy, isTrue);
      bot().stop();
      await quiet();
      expect(said().last, (ChatKind.note, 'Stopped.'));
      expect(chat().canRetry, isTrue);

      // A new session is told the conversation, and what was done.
      ai.script.add(says('Going on.'));
      await tell('go on');
      expect(ai.sessions, hasLength(2));
      expect(ai.sessions.last.earlier, [(byUser: true, text: 'Go')]);
      expect(ai.sessions.last.messages.single, allOf(contains('You already did this'), contains('song settings')));
    });

    test('trying again sends the same message once more', () async {
      ai.script.addAll([fails(AiErrorKind.offline), says('Hello.')]);
      await tell('Hi');
      expect(said().last.$1, ChatKind.problem);
      expect(said().last.$2, contains('cannot be reached'));
      expect(chat().canRetry, isTrue);
      bot().retry();
      await quiet();
      expect(ai.sessions.last.messages, ['Hi']);
      expect(ai.sessions.last.earlier, isEmpty);
      expect(said().where((x) => x.$1 == ChatKind.user), hasLength(1));
      expect(chat().canRetry, isFalse);
    });

    test('trying again after half an answer goes on from there', () async {
      ai.script.addAll([
        (_, say, _) {
          say('First');
          throw const AiException(AiErrorKind.timeout);
        },
        says('then this.'),
      ]);
      await tell('Tell me');
      bot().retry();
      await quiet();
      expect(ai.sessions.last.earlier, [(byUser: true, text: 'Tell me'), (byUser: false, text: 'First')]);
      expect(ai.sessions.last.messages.single, contains('from where you stopped'));
    });

    test('each error says what to do', () async {
      for (final (kind, text) in [
        (AiErrorKind.unauthorized, 'refuses the API key'),
        (AiErrorKind.noCredit, 'no credit'),
        (AiErrorKind.busy, 'is busy'),
        (AiErrorKind.rejected, 'the reason'),
        (AiErrorKind.server, 'the reason'),
      ]) {
        ai.script.add(fails(kind, 'the reason'));
        await tell('Hi');
        expect(said().last.$2, contains(text));
      }
      ai.script.add((_, _, _) => throw StateError('a bug'));
      await tell('Hi');
      expect(said().last.$1, ChatKind.problem, reason: 'it does not think for ever');
    });

    test('refused, cut off, and going round in circles', () async {
      ai.script.add((_, _, _) => const AiTurn(stop: AiStop.refused));
      await tell('Hi');
      expect(said().last.$1, ChatKind.problem);
      expect(said().last.$2, contains('declined'));
      ai.script.add((_, say, _) {
        say('So long');
        return const AiTurn(text: 'So long', stop: AiStop.cutOff);
      });
      await tell('Hi');
      expect(said().last.$2, contains('cut off'));
      ai.script.addAll([for (var i = 0; i < 60; i++) uses('get_project')]);
      await tell('Hi');
      expect(said().last.$2, contains('40 rounds'));
    });

    test('another service takes over the conversation', () async {
      await start({'ai.claude.apiKey': 'c-key', 'ai.grok.apiKey': 'g-key'});
      ai.script.addAll([says('One.'), says('Two.')]);
      await tell('First');
      c.read(aiPrefsProvider.notifier).choose(AiService.grok);
      await tell('Second');
      expect(ai.clients.last, (AiService.grok, 'g-key'));
      expect(ai.sessions.last.earlier, [(byUser: true, text: 'First'), (byUser: false, text: 'One.')]);
    });

    test('opening another project ends the work', () async {
      ai.script.add(waits());
      bot().send('Go');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      c.read(projectProvider.notifier).replace(Project.initial());
      await quiet();
      expect(said().last, (ChatKind.note, 'Another project was opened, so the work stopped.'));
      ai.script.add(says('Fine.'));
      await tell('Hi');
      expect(ai.sessions.last.messages.single, contains('Another project is open'));
    });

    test('a new conversation forgets the old one, also while it answers', () async {
      ai.script.add(waits());
      bot().send('Go');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      bot().clear();
      await quiet();
      expect(chat().items, isEmpty);
      ai.script.add(says('Hello.'));
      await tell('Hi');
      expect(ai.sessions.last.earlier, isEmpty);
    });

    test('without a key of a model service the built-in assistant answers', () async {
      await start(const {'ai.elevenlabs.apiKey': 'e-key', 'ai.service': 'elevenlabs'});
      expect(c.read(aiPrefsProvider).service, AiService.builtin, reason: 'ElevenLabs has voices, not answers');
      expect(c.read(aiPrefsProvider).hasKey(AiService.builtin), isTrue);
    });
  });

  group('keys', () {
    test('each service has its own, sealed', () async {
      await start(const {});
      final prefs = c.read(aiPrefsProvider.notifier);
      for (final s in AiService.values) {
        prefs.setKey(s, ' key-of-${s.name} ');
      }
      final p = c.read(sharedPreferencesProvider);
      for (final s in AiService.values) {
        expect(c.read(aiPrefsProvider).keyOf(s), 'key-of-${s.name}');
        final stored = p.getString('ai.${s.name}.apiKey')!;
        if (Platform.isWindows) expect(stored, isNot(contains('key-of')), reason: 'not readable in the file');
      }
      c.invalidate(aiPrefsProvider);
      expect(c.read(aiPrefsProvider).keyOf(AiService.grok), 'key-of-grok', reason: 'it is there the next time');
      prefs.setKey(AiService.grok, '');
      expect(p.getString('ai.grok.apiKey'), isNull);
      expect(c.read(aiPrefsProvider).hasKey(AiService.grok), isFalse);
      expect(c.read(aiPrefsProvider).hasKey(AiService.gemini), isTrue);
    });

    test('a key is checked with the list of its models', () async {
      final checks = c.read(aiKeyChecksProvider.notifier);
      await checks.check(AiService.claude);
      expect(c.read(aiKeyChecksProvider)[AiService.claude]!.good, isTrue);
      expect(c.read(aiPrefsProvider).modelOf(AiService.claude), 'model-a', reason: 'the usual one is not open to it');
      ai.modelsError = const AiException(AiErrorKind.unauthorized);
      await checks.check(AiService.claude);
      expect(c.read(aiKeyChecksProvider)[AiService.claude]!.good, isFalse);
      c.read(aiPrefsProvider.notifier).setKey(AiService.claude, 'another');
      expect(c.read(aiKeyChecksProvider)[AiService.claude], isNull, reason: 'nothing is known about it yet');
    });
  });

  group('the MCP server of the app', () {
    Future<int> freePort() async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = s.port;
      await s.close();
      return port;
    }

    McpState mcp() => c.read(mcpServerProvider);

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 300 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ok(), isTrue, reason: '${mcp().phase}');
    }

    Future<Map<String, Object?>> ask(int port, String token, String method, [Map<String, Object?>? params]) async {
      final client = HttpClient();
      try {
        final r = await client.post('127.0.0.1', port, '/mcp');
        r.headers
          ..set('content-type', 'application/json')
          ..set('accept', 'application/json, text/event-stream')
          ..set('authorization', 'Bearer $token');
        r.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params ?? {}}));
        final a = await r.close();
        final text = await utf8.decodeStream(a);
        return {'status': a.statusCode, if (a.statusCode == 200) ...jsonDecode(text) as Map<String, Object?>};
      } finally {
        client.close(force: true);
      }
    }

    const hello = {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'tester', 'version': '1'},
    };

    test('off until it is switched on, then it works in the open project', () async {
      final port = await freePort();
      c.listen(mcpServerProvider, (_, _) {});
      expect(mcp().phase, McpPhase.off);
      final prefs = c.read(aiPrefsProvider.notifier);
      expect(prefs.setMcpPort(80), isFalse);
      expect(prefs.setMcpPort(port), isTrue);
      prefs.setMcp(true);
      await until(() => mcp().phase == McpPhase.running);
      final token = c.read(aiPrefsProvider).mcpToken;
      expect(token.length, greaterThan(30));

      expect((await ask(port, 'wrong', 'initialize', hello))['status'], 401);
      expect((await ask(port, token, 'initialize', hello))['status'], 200);
      expect(mcp().client, 'tester');
      final a = await ask(port, token, 'tools/call', {
        'name': 'set_song',
        'arguments': {'swing': 30},
      });
      expect((a['result']! as Map)['isError'], isNot(isTrue));
      expect(c.read(projectProvider).swing, 0.3);

      // Another secret: the old one is out.
      prefs.newMcpToken();
      final fresh = c.read(aiPrefsProvider).mcpToken;
      expect(fresh, isNot(token));
      await until(() => mcp() == const McpState(McpPhase.running));
      expect((await ask(port, token, 'initialize', hello))['status'], 401);
      expect((await ask(port, fresh, 'initialize', hello))['status'], 200);

      prefs.setMcp(false);
      expect(mcp().phase, McpPhase.off);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await expectLater(ask(port, fresh, 'initialize', hello), throwsA(isA<SocketException>()));
    });

    test('a port that is taken is said, and another one helps', () async {
      final other = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(other.close);
      c.listen(mcpServerProvider, (_, _) {});
      final prefs = c.read(aiPrefsProvider.notifier)
        ..setMcpPort(other.port)
        ..setMcp(true);
      await until(() => mcp().phase == McpPhase.failed);
      prefs.setMcpPort(await freePort());
      await until(() => mcp().phase == McpPhase.running);
    });

    test('the setup for each program', () {
      String of(McpClient x) => mcpSetup(x, port: 6406, token: 'T');
      expect(
        of(McpClient.claudeCode),
        'claude mcp add --transport http edner-records-6 http://127.0.0.1:6406/mcp --header "Authorization: Bearer T"',
      );
      expect(of(McpClient.codex), contains('[mcp_servers.edner-records-6]'));
      for (final x in [McpClient.geminiCli, McpClient.other]) {
        final server = ((jsonDecode(of(x)) as Map)['mcpServers'] as Map)['edner-records-6'] as Map;
        expect(server['headers'], {'Authorization': 'Bearer T'});
        expect(server.values, contains('http://127.0.0.1:6406/mcp'));
      }
    });
  });
}
