// The MCP server, spoken to the way MCP clients do: those of the current
// revision and those of the ones before.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:edner_records_6/services/mcp/mcp_server.dart';

typedef Answer = ({int status, Map<String, String> headers, String text});

const secret = 'the-secret-of-this-test';
const meta = 'io.modelcontextprotocol/';

void main() {
  late McpServer server;
  late HttpClient http;
  final called = <(String, Map<String, Object?>)>[];
  final clients = <String>[];
  final cancelled = <String>[];
  Completer<void>? hold;

  setUp(() async {
    called.clear();
    clients.clear();
    cancelled.clear();
    hold = null;
    http = HttpClient();
    server = await McpServer.start(
      port: 0,
      token: secret,
      version: '1.2.3',
      instructions: 'Make music.',
      patience: const Duration(milliseconds: 60),
      onClient: clients.add,
      tools: const [
        McpTool(
          AiTool(name: 'get_project', description: 'Looks.', parameters: {'type': 'object'}),
          title: 'Look',
          readOnly: true,
        ),
        McpTool(
          AiTool(name: 'clear_song', description: 'Clears.', parameters: {'type': 'object'}),
          title: 'Clear',
          destructive: true,
        ),
      ],
      call: (name, arguments, cancel) async {
        called.add((name, arguments));
        unawaited(cancel.whenCancelled.then((_) => cancelled.add(name)));
        if (hold case final h?) await Future.any([h.future, cancel.whenCancelled]);
        return arguments['bad'] == true
            ? (text: 'No such channel.', isError: true)
            : (text: '{"ok":true}', isError: false);
      },
    );
    addTearDown(() async {
      http.close(force: true);
      await server.close();
    });
  });

  Future<HttpClientResponse> open(
    Object? body, {
    Map<String, String> headers = const {},
    String method = 'POST',
    String path = '/mcp',
    String? token = secret,
  }) async {
    final r = await http.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}$path'));
    r.headers
      ..set('content-type', 'application/json')
      ..set('accept', 'application/json, text/event-stream');
    if (token != null) r.headers.set('authorization', 'Bearer $token');
    headers.forEach(r.headers.set);
    if (body != null) r.add(utf8.encode(body is String ? body : jsonEncode(body)));
    return r.close();
  }

  Future<Answer> send(
    Object? body, {
    Map<String, String> headers = const {},
    String method = 'POST',
    String path = '/mcp',
    String? token = secret,
  }) async {
    final r = await open(body, headers: headers, method: method, path: path, token: token);
    final all = <String, String>{};
    r.headers.forEach((k, v) => all[k] = v.join(','));
    return (status: r.statusCode, headers: all, text: await utf8.decodeStream(r));
  }

  Map<String, Object?> json(Answer a) => jsonDecode(a.text) as Map<String, Object?>;
  Map<String, Object?> result(Answer a) => json(a)['result']! as Map<String, Object?>;
  int? code(Answer a) => (json(a)['error'] as Map?)?['code'] as int?;

  Map<String, Object?> rpc(String method, [Map<String, Object?> params = const {}, Object? id = 1]) => {
    'jsonrpc': '2.0',
    'id': ?id,
    'method': method,
    'params': params,
  };

  /// A request of the current revision.
  Future<Answer> now(
    String method, {
    Map<String, Object?> params = const {},
    Map<String, String> headers = const {},
    String version = McpServer.current,
  }) => send(
    rpc(method, {
      ...params,
      '_meta': {
        '${meta}protocolVersion': version,
        '${meta}clientInfo': {'name': 'test-client', 'version': '1'},
        '${meta}clientCapabilities': <String, Object?>{},
      },
    }),
    headers: {
      'mcp-protocol-version': version,
      'mcp-method': method,
      if (params['name'] case final String n) 'mcp-name': n,
      ...headers,
    },
  );

  group('who gets in', () {
    test('only with the secret', () async {
      for (final t in [null, '', 'wrong', '${secret}x', secret.substring(1)]) {
        final a = await send(rpc('ping'), token: t);
        expect(a.status, 401, reason: '$t');
        expect(a.headers['www-authenticate'], startsWith('Bearer'));
        expect(a.text, isEmpty);
      }
      expect((await send(rpc('ping'))).status, 200);
      expect(called, isEmpty);
    });

    test('no web page, not even one that calls itself local', () async {
      expect((await send(rpc('ping'), headers: {'origin': 'https://evil.example'})).status, 403);
      expect((await send(rpc('ping'), headers: {'origin': 'null'})).status, 403);
      expect((await send(rpc('ping'), headers: {'host': 'evil.example:${server.port}'})).status, 403);
      expect((await send(rpc('ping'), headers: {'origin': 'http://localhost:5173'})).status, 200);
    });

    test('only on this computer', () {
      expect(McpServer.addressFor(6406).host, '127.0.0.1');
    });

    test('only what it understands', () async {
      expect((await send(null, method: 'GET')).status, 405);
      expect((await send(null, method: 'DELETE')).status, 405);
      expect((await send(rpc('ping'), path: '/')).status, 404);
      expect((await send(rpc('ping'), headers: {'content-type': 'text/plain'})).status, 415);
      expect(code(await send('{not json')), -32700);
      expect(code(await send('"hello"')), -32600);
      // Turned away while it is still sending, it may not hear why.
      int? status;
      try {
        status = (await send('"${'x' * (McpServer.maxBody + 10)}"')).status;
      } on IOException {
        status = 413;
      }
      expect(status, 413);
      expect((await send(rpc('ping'))).status, 200, reason: 'the next one is served');
    });
  });

  group('the current revision', () {
    test('discover, list, call', () async {
      final about = result(await now('server/discover'));
      expect(about['resultType'], 'complete');
      expect(about['supportedVersions'], contains(McpServer.current));
      expect(about['instructions'], 'Make music.');
      expect((about['capabilities']! as Map).keys, ['tools']);
      expect((about['_meta']! as Map)['${meta}serverInfo'], containsPair('version', '1.2.3'));
      expect(clients, ['test-client']);

      final tools = (result(await now('tools/list'))['tools']! as List).cast<Map<String, Object?>>();
      expect([for (final t in tools) t['name']], ['get_project', 'clear_song']);
      expect(tools.first['inputSchema'], {'type': 'object'});
      expect(tools.first['annotations'], containsPair('readOnlyHint', true));
      expect(tools.last['annotations'], containsPair('destructiveHint', true));

      final a = await now(
        'tools/call',
        params: {
          'name': 'get_project',
          'arguments': {'x': 1},
        },
      );
      expect(a.status, 200);
      expect(called.single.$1, 'get_project');
      expect(called.single.$2, {'x': 1});
      expect(result(a), {
        'resultType': 'complete',
        'content': [
          {'type': 'text', 'text': '{"ok":true}'},
        ],
        'isError': false,
      });
      final bad = await now(
        'tools/call',
        params: {
          'name': 'get_project',
          'arguments': {'bad': true},
        },
      );
      expect(bad.status, 200, reason: 'the model has to read it');
      expect(result(bad)['isError'], isTrue);
    });

    test('headers must say what the message says', () async {
      Future<void> wrong(Map<String, String> headers) async {
        final a = await now('tools/call', params: {'name': 'get_project'}, headers: headers);
        expect(a.status, 400, reason: '$headers');
        expect(code(a), -32020, reason: '$headers');
      }

      await wrong({'mcp-method': 'tools/list'});
      await wrong({'mcp-name': 'clear_song'});
      await wrong({'mcp-protocol-version': '2025-11-25'});
      expect(called, isEmpty);
      final coded = await now(
        'tools/call',
        params: {'name': 'get_project'},
        headers: {'mcp-name': '=?base64?${base64.encode(utf8.encode('get_project'))}?='},
      );
      expect(coded.status, 200);
    });

    test('a version from the future is told what there is', () async {
      final a = await now('server/discover', version: '2031-01-01');
      expect(a.status, 400);
      expect(code(a), -32022);
      expect(((json(a)['error']! as Map)['data'] as Map)['supported'], McpServer.supported);
    });

    test('unknown methods and tools', () async {
      final a = await now('resources/list');
      expect(a.status, 404);
      expect(code(a), -32601);
      expect(code(await now('tools/call', params: {'name': 'format_disk'})), -32602);
    });
  });

  group('the revisions before', () {
    test('initialize, initialized, list, call', () async {
      final a = await send(
        rpc('initialize', {
          'protocolVersion': '2025-06-18',
          'capabilities': <String, Object?>{},
          'clientInfo': {'name': 'old-client', 'title': 'Old\nClient\u202E', 'version': '1'},
        }),
      );
      expect(result(a)['protocolVersion'], '2025-06-18');
      expect(result(a)['serverInfo'], containsPair('name', 'edner-records-6'));
      expect(result(a)['instructions'], 'Make music.');
      expect(clients, ['OldClient'], reason: 'nothing that plays with the line it is shown in');

      const v = {'mcp-protocol-version': '2025-06-18'};
      final done = await send(rpc('notifications/initialized', const {}, null), headers: v);
      expect((done.status, done.text), (202, ''));
      expect(result(await send(rpc('ping'), headers: v)), isEmpty);
      expect(result(await send(rpc('tools/list'), headers: v))['tools'], hasLength(2));
      final call = await send(rpc('tools/call', {'name': 'clear_song'}, 'abc'), headers: v);
      expect(json(call)['id'], 'abc');
      expect(result(call).containsKey('resultType'), isFalse);
      expect(called.single.$1, 'clear_song');
    });

    test('a version it does not know gets the newest of them', () async {
      final a = await send(rpc('initialize', {'protocolVersion': '1999-01-01'}));
      expect(result(a)['protocolVersion'], '2025-11-25');
    });

    test('several at once, as the oldest could', () async {
      final a = await send([
        rpc('ping', const {}, 1),
        rpc('notifications/x', const {}, null),
        rpc('tools/list', const {}, 2),
      ]);
      final list = (jsonDecode(a.text) as List).cast<Map<String, Object?>>();
      expect([for (final x in list) x['id']], [1, 2]);
    });
  });

  group('what takes long', () {
    test('is kept alive and answered in a stream', () async {
      hold = Completer();
      final answer = now('tools/call', params: {'name': 'get_project'});
      await Future<void>.delayed(const Duration(milliseconds: 250));
      hold!.complete();
      final a = await answer;
      expect(a.headers['content-type'], startsWith('text/event-stream'));
      expect(a.text, contains(': working'));
      final data = a.text.split('\n').lastWhere((x) => x.startsWith('data: ')).substring(6);
      expect((jsonDecode(data) as Map)['result'], containsPair('isError', false));
    });

    test('reports progress to a client that wants it', () async {
      hold = Completer();
      final answer = send(
        rpc('tools/call', {
          'name': 'get_project',
          '_meta': {'progressToken': 'p1'},
        }),
        headers: {'mcp-protocol-version': '2025-11-25'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      hold!.complete();
      expect((await answer).text, contains('"progressToken":"p1"'));
    });

    test('stops when the client says so', () async {
      hold = Completer();
      const v = {'mcp-protocol-version': '2025-11-25'};
      final answer = send(rpc('tools/call', {'name': 'get_project'}, 7), headers: v);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await send(rpc('notifications/cancelled', {'requestId': 7}, null), headers: v);
      await answer;
      expect(cancelled, ['get_project']);
    });

    test('stops when the server is closed', () async {
      hold = Completer();
      unawaited(now('tools/call', params: {'name': 'get_project'}).then((_) {}, onError: (Object _) {}));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await server.close();
      expect(cancelled, ['get_project']);
    });
  });

  test('a port that is taken', () async {
    await expectLater(
      McpServer.start(
        port: server.port,
        token: secret,
        tools: const [],
        call: (_, _, _) async => (text: '', isError: false),
      ),
      throwsA(isA<SocketException>()),
    );
  });
}
