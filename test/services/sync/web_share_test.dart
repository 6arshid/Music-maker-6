// The page for phones without the app, asked the way a browser asks.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/sync/sync_files.dart';
import 'package:edner_records_6/services/sync/sync_store.dart';
import 'package:edner_records_6/services/sync/web_share.dart';
import 'package:path/path.dart' as p;

const _texts = WebShareTexts(
  language: 'en',
  title: 'Edner records 6',
  intro: 'From </script><b>Desk</b>',
  songs: 'Songs',
  recordings: 'Recordings',
  projects: 'Projects',
  files: 'Files',
  empty: 'Nothing </script> here',
  save: 'Save',
  send: 'Send',
  sendHint: 'Anything',
  sending: 'Sending',
  sent: 'Sent',
  failed: 'Failed',
);

void main() {
  late Directory root;
  late WebShare web;
  late HttpClient http;
  final arrived = <String>[];

  File file(String path) => File(p.joinAll([root.path, ...path.split('/')]));
  void write(String path, List<int> bytes) => file(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('mm6_web_');
    arrived.clear();
    http = HttpClient();
    web = await WebShare.start(
      store: SyncStore(
        roots: {for (final f in SyncFolder.values) f: p.join(root.path, f.wire)},
        cache: p.join(root.path, 'cache'),
        older: p.join(root.path, 'older'),
        memory: p.join(root.path, 'files.json'),
      ),
      texts: _texts,
      dark: const {'bg': '#000'},
      light: const {'bg': '#fff'},
      address: InternetAddress.loopbackIPv4,
      onArrived: arrived.add,
    );
  });
  tearDown(() async {
    http.close(force: true);
    await web.close();
    root.deleteSync(recursive: true);
  });

  Future<(int, HttpHeaders, List<int>)> ask(
    String method,
    String path, {
    Map<String, String> headers = const {},
    List<int>? body,
    String? base,
  }) async {
    final r = await http.openUrl(method, Uri.parse('${base ?? web.linkAt('127.0.0.1')}$path'));
    headers.forEach(r.headers.set);
    if (body != null) {
      r.contentLength = body.length;
      r.add(body);
    }
    final a = await r.close();
    return (a.statusCode, a.headers, await a.fold(<int>[], (List<int> all, x) => all..addAll(x)));
  }

  String url(String path, [String more = '']) => 'file?path=${Uri.encodeQueryComponent(path)}$more';

  test('the page comes with its texts, and nothing in them becomes code', () async {
    final (status, headers, body) = await ask('GET', '');
    expect(status, 200);
    expect(headers.contentType?.mimeType, 'text/html');
    expect(headers.value('referrer-policy'), 'no-referrer');
    final html = utf8.decode(body);
    expect(html, contains('From &lt;'));
    expect('</script>'.allMatches(html), hasLength(1));
    expect(html, isNot(contains('http://')));
    expect(html, isNot(contains('https://')));
  });

  test('without the secret there is nothing', () async {
    write('Exports/Song.wav', [1, 2, 3]);
    final host = 'http://127.0.0.1:${web.port}/';
    for (final path in ['', 'list', 'x/list', '${'a' * 22}/list']) {
      expect((await ask('GET', path, base: host)).$1, 404, reason: path);
    }
  });

  test('lists what can be heard and saved, and no other folder', () async {
    write('Exports/Song.wav', [1, 2, 3]);
    write('Projects/Album/آهنگ.mm6', [1]);
    write('Templates/Mine.mm6', [1]);
    write('Narration/take.wav', [1]);
    write('Shared/half.mp3.mm6part', [1]);
    final list = jsonDecode(utf8.decode((await ask('GET', 'list')).$3)) as List;
    expect(
      [for (final f in list.cast<Map<String, Object?>>()) (f['path'], f['audio'])],
      [('Exports/Song.wav', true), ('Projects/Album/آهنگ.mm6', false)],
    );
    expect((await ask('GET', url('Templates/Mine.mm6'))).$1, 404);
    for (final bad in ['Exports/../Templates/Mine.mm6', '../files.json', 'Exports/..%2f..%2fx', 'Exports', '']) {
      expect((await ask('GET', url(bad))).$1, 404, reason: bad);
    }
  });

  test('plays in parts, as phones ask for it', () async {
    write('Exports/Song.mp3', List.generate(1000, (i) => i % 256));
    final (all, headers, body) = await ask('GET', url('Exports/Song.mp3'));
    expect((all, headers.contentType?.mimeType, body.length), (200, 'audio/mpeg', 1000));
    expect(headers.value('content-disposition'), isNull);

    Future<(int, String?, int)> part(String range) async {
      final (s, h, b) = await ask('GET', url('Exports/Song.mp3'), headers: {'range': range});
      return (s, h.value('content-range'), b.length);
    }

    expect(await part('bytes=0-1'), (206, 'bytes 0-1/1000', 2));
    expect(await part('bytes=900-'), (206, 'bytes 900-999/1000', 100));
    expect(await part('bytes=-10'), (206, 'bytes 990-999/1000', 10));
    expect(await part('bytes=990-5000'), (206, 'bytes 990-999/1000', 10));
    expect((await part('bytes=1000-')).$1, 416);
    expect((await part('bytes=5-2')).$1, 416);
    expect((await part('nonsense')).$1, 200);
  });

  test('saves under its own name', () async {
    write("Exports/It's آهنگ.wav", [1]);
    final (_, headers, _) = await ask('GET', url("Exports/It's آهنگ.wav", '&save=1'));
    expect(headers.value('content-disposition'), startsWith("attachment; filename*=UTF-8''It%27s%20%D8%A2"));
  });

  test('takes files, songs to the projects, and replaces none', () async {
    Future<int> send(String name, List<int> body) async =>
        (await ask('POST', 'upload?name=${Uri.encodeQueryComponent(name)}', body: body)).$1;
    expect(await send('memo.m4a', [1, 2]), 201);
    expect(await send('memo.m4a', [3]), 201);
    expect(await send('Song.mm6', [4]), 201);
    expect(await send(r'C:\evil\..\..\x?.txt', [5]), 201);
    expect(arrived, ['Shared/memo.m4a', 'Shared/memo (copy).m4a', 'Projects/Song.mm6', 'Shared/x_.txt']);
    expect(file('Shared/memo.m4a').readAsBytesSync(), [1, 2]);
    expect(file('Shared/memo (copy).m4a').readAsBytesSync(), [3]);
    for (final bad in ['', '..', '.hidden', 'x.part', 'con']) {
      expect(await send(bad, [1]), 400, reason: bad);
    }
    expect(arrived, hasLength(4));
  });

  test('an upload that breaks off leaves nothing', () async {
    final s = await Socket.connect(InternetAddress.loopbackIPv4, web.port);
    final path = Uri.parse(web.linkAt('x')).path;
    s.write('POST ${path}upload?name=a.wav HTTP/1.1\r\nHost: x\r\nContent-Length: 1000\r\n\r\nabc');
    await s.flush();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    s.destroy();
    for (var i = 0; i < 30 && Directory(p.join(root.path, 'Shared')).listSync().isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(Directory(p.join(root.path, 'Shared')).listSync(), isEmpty);
    expect(arrived, isEmpty);
  });
}
