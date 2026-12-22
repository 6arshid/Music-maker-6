// Two devices on this computer, with real files and real connections.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/sync/sync_client.dart';
import 'package:edner_records_6/services/sync/sync_files.dart';
import 'package:edner_records_6/services/sync/sync_identity.dart';
import 'package:edner_records_6/services/sync/sync_pairing.dart';
import 'package:edner_records_6/services/sync/sync_run.dart';
import 'package:path/path.dart' as p;

import '../../helpers/sync_devices.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('mm6_sync_'));
  tearDown(() => root.deleteSync(recursive: true));

  Matcher fails(SyncErrorKind kind) => throwsA(isA<SyncException>().having((e) => e.kind, 'kind', kind));
  DateTime ago(int minutes) => DateTime.now().subtract(Duration(minutes: minutes));

  group('a run', () {
    test('brings everything to both, also what is in folders, and then has nothing to do', () async {
      final (a, b) = await twoDevices(root);
      a
        ..write('Projects/Song.mm6', 'one')
        ..write('Projects/Album/Two.mm6', 'two')
        ..write('Exports/Song.wav', 'x' * 300000)
        ..write('Narration/take.wav', 'a take');
      b
        ..write('Projects/آهنگ.mm6', 'three')
        ..write('Shared/lyrics.txt', 'la la');
      final seen = <SyncProgress>[];
      final r = await b.sync(a, onProgress: seen.add);
      expect(r.received, unorderedEquals(['Projects/Song.mm6', 'Projects/Album/Two.mm6', 'Exports/Song.wav']));
      expect(r.sent, unorderedEquals(['Projects/آهنگ.mm6', 'Shared/lyrics.txt']));
      expect(r.complete, isTrue);
      expect({...a.everything}..remove('Narration/take.wav'), b.everything);
      expect(b.everything, hasLength(5));
      // The date comes along.
      final dates = [
        for (final d in [a, b]) d.file('Projects/Song.mm6').lastModifiedSync(),
      ];
      expect(dates[0].difference(dates[1]).inSeconds, 0);
      expect(seen.last.value, 1);
      final copied = [
        for (final x in seen)
          if (x.phase == SyncPhase.copying) x.done,
      ];
      expect(copied, orderedEquals([...copied]..sort()));

      expect((await b.sync(a)).changed, isFalse);
      expect((await a.sync(b)).changed, isFalse);
      expect(a.arrived, unorderedEquals(['Projects/آهنگ.mm6', 'Shared/lyrics.txt']));
    });

    test('a newer version replaces the older one, which is kept', () async {
      final (a, b) = await twoDevices(root);
      a.write('Projects/Song.mm6', 'one');
      await a.sync(b);
      b.write('Projects/Song.mm6', 'two', at: ago(1));
      await a.sync(b);
      expect(a.read('Projects/Song.mm6'), 'two');
      expect(await a.olderTexts(), ['one']);
      a.write('Projects/Song.mm6', 'three', at: ago(0));
      // The other side does it this time: it knows what both had.
      await b.sync(a);
      expect(b.read('Projects/Song.mm6'), 'three');
      expect(b.everything, hasLength(1));
    });

    for (final older in [true, false]) {
      test('changed on both: both stay, whoever asks (${older ? 'the older' : 'the newer'})', () async {
        final (a, b) = await twoDevices(root);
        a.write('Projects/Song.mm6', 'one');
        await a.sync(b);
        a.write('Projects/Song.mm6', 'older', at: ago(3));
        b.write('Projects/Song.mm6', 'newer', at: ago(1));
        final r = older ? await a.sync(b) : await b.sync(a);
        expect(r.conflicts, ['Projects/Song (Desk).mm6']);
        expect(r.problems, isEmpty);
        const both = {'Projects/Song.mm6': 'newer', 'Projects/Song (Desk).mm6': 'older'};
        expect(a.everything, both);
        expect(b.everything, both);
        expect((await a.sync(b)).changed, isFalse);
      });
    }

    test('what is deleted stays where it is, or follows where that is wanted', () async {
      final (a, b) = await twoDevices(root);
      a
        ..write('Projects/Keep.mm6', 'keep')
        ..write('Projects/Drop.mm6', 'drop');
      await a.sync(b);
      b.delete('Projects/Drop.mm6');
      expect((await b.sync(a)).changed, isFalse);
      expect((await a.sync(b)).changed, isFalse);
      expect(a.read('Projects/Drop.mm6'), 'drop');
      expect(b.read('Projects/Drop.mm6'), isNull);

      a.node.removes = true;
      expect((await b.sync(a)).removed, ['Projects/Drop.mm6']);
      expect(a.read('Projects/Drop.mm6'), isNull);
      expect(await a.olderTexts(), ['drop']);
      final path = await a.node.store.restore((await a.node.store.olderVersions()).single, 'older');
      expect(path, 'Projects/Drop.mm6');
      // It is there again, so it is a new file for the other one.
      await a.sync(b);
      expect(b.read('Projects/Drop.mm6'), 'drop');
    });

    test('each file is told of when it is here, not when all are', () async {
      final (a, b) = await twoDevices(root);
      a
        ..write('Projects/Song.mm6', 'song')
        ..write('Shared/big.bin', 'x' * (3 << 20))
        ..write('Recordings/take.wav', 'take');
      final here = <String>[];
      final copying = <String>[];
      await b.sync(
        a,
        onHere: (path) {
          here.add(path);
          expect(b.read(path), isNotNull);
        },
        onProgress: (x) {
          // While the big one comes, the ones before it are known already.
          if (x.file == 'Shared/big.bin' && copying.isEmpty) copying.addAll(here);
        },
      );
      expect(here, unorderedEquals(['Projects/Song.mm6', 'Shared/big.bin', 'Recordings/take.wav']));
      expect(copying, isNot(contains('Shared/big.bin')));

      a.file('Recordings/take.wav').renameSync(a.file('Recordings/Guitar.wav').path);
      a.node.removes = b.node.removes = true;
      a.delete('Projects/Song.mm6');
      here.clear();
      await b.sync(a, onHere: here.add);
      expect(here, unorderedEquals(['Recordings/take.wav', 'Recordings/Guitar.wav', 'Projects/Song.mm6']));
    });

    test('a new name does not send the file again', () async {
      final (a, b) = await twoDevices(root);
      a.write('Recordings/take.wav', 'sound' * 1000);
      await a.sync(b);
      a.file('Recordings/take.wav').renameSync(a.file('Recordings/Guitar.wav').path);
      final r = await a.sync(b);
      expect(r.moved, ['Recordings/Guitar.wav']);
      expect(r.sent, isEmpty);
      expect(b.everything.keys, ['Recordings/Guitar.wav']);
      expect((await b.sync(a)).changed, isFalse);
    });

    test('a file that is open is not changed under the hands of the user', () async {
      final (a, b) = await twoDevices(root);
      a.write('Projects/Song.mm6', 'one');
      await a.sync(b);
      b.write('Projects/Song.mm6', 'two', at: ago(1));
      a.open.add(p.canonicalize(a.file('Projects/Song.mm6').path));
      var r = await a.sync(b);
      expect(r.held, ['Projects/Song.mm6']);
      expect(a.read('Projects/Song.mm6'), 'one');
      r = await b.sync(a);
      expect(r.problems.single.why, 'held');
      // Saving now makes it a second version instead of losing one.
      a.write('Projects/Song.mm6', 'mine', at: ago(0));
      a.open.clear();
      await a.sync(b);
      expect(a.everything.values, unorderedEquals(['two', 'mine']));
      expect(b.everything, a.everything);
    });

    for (final down in [true, false]) {
      test('goes on where it was interrupted (${down ? 'fetching' : 'sending'})', () async {
        final (a, b) = await twoDevices(root);
        final random = Random(1);
        final big = base64Encode([for (var i = 0; i < 3000000; i++) random.nextInt(256)]);
        (down ? a : b).write('Exports/Big.wav', big);
        final cancel = SyncCancel();
        await expectLater(
          b.sync(
            a,
            cancel: cancel,
            onProgress: (x) {
              if (x.phase == SyncPhase.copying && x.done > 1000000) cancel.cancel();
            },
          ),
          fails(SyncErrorKind.stopped),
        );
        final to = down ? b : a;
        expect(to.everything, isEmpty);
        // What had arrived is there still, and is not sent again.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final part = Directory(p.join(to.root.path, 'cache')).listSync().single as File;
        final have = part.lengthSync();
        expect(have, inExclusiveRange(0, big.length));
        final seen = <int>[];
        await b.sync(
          a,
          onProgress: (x) {
            if (x.phase == SyncPhase.copying && x.done > 0) seen.add(x.done);
          },
        );
        expect(to.read('Exports/Big.wav'), big);
        expect(seen.first, greaterThanOrEqualTo(have));
        expect(part.existsSync(), isFalse);
      });
    }

    test('damage on the way is noticed', () async {
      final (a, b) = await twoDevices(root);
      a.write('Projects/Song.mm6', 'the song');
      final f = (await a.node.store.scan()).files.values.single;
      // Wrong bytes from an earlier try.
      b.node.store.staged(f.hash)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('xx');
      final r = await b.sync(a);
      expect(r.problems.single.why, 'damaged');
      expect(b.everything, isEmpty);
      expect((await b.sync(a)).complete, isTrue);
      expect(b.read('Projects/Song.mm6'), 'the song');
    });

    test('three devices end up with the same', () async {
      final (a, b) = await twoDevices(root);
      final c = await TestDevice.start(root, 2, 'Studio');
      await pairByLink(c.node, b.link(), port: c.server.port);
      a.write('Projects/A.mm6', 'a');
      c.write('Projects/C.mm6', 'c');
      await a.sync(b);
      await c.sync(b);
      await a.sync(b);
      expect(a.everything, {'Projects/A.mm6': 'a', 'Projects/C.mm6': 'c'});
      expect(b.everything, a.everything);
      expect(c.everything, a.everything);
    });

    test('both at the same moment: one of them does it', () async {
      final (a, b) = await twoDevices(root);
      a.write('Projects/A.mm6', 'a');
      b.write('Projects/B.mm6', 'b');
      final results = await Future.wait([
        for (final (x, y) in [(a, b), (b, a)]) x.sync(y).then<Object>((r) => r, onError: (Object e) => e),
      ]);
      expect(results.whereType<SyncResult>(), isNotEmpty);
      for (final e in results.whereType<SyncException>()) {
        expect(e.kind, SyncErrorKind.busy);
      }
      expect(a.everything, hasLength(2));
      expect(b.everything, a.everything);
      expect(a.node.workingWith, isNull);
    });

    test('a drive that is gone loses nothing', () async {
      final (a, b) = await twoDevices(root);
      a.write('Projects/Song.mm6', 'one');
      await a.sync(b);
      b.node.removes = true;
      Directory(a.node.store.roots[SyncFolder.projects]!).deleteSync(recursive: true);
      final r = await a.sync(b);
      expect(r.skipped, {SyncFolder.projects});
      expect(b.read('Projects/Song.mm6'), 'one');
    });

    test('a lot of files', () async {
      final (a, b) = await twoDevices(root);
      for (var i = 0; i < 150; i++) {
        (i.isEven ? a : b).write('Projects/Song $i.mm6', 'song $i');
      }
      final r = await a.sync(b);
      expect(r.complete, isTrue);
      expect(a.everything, hasLength(150));
      expect(b.everything, a.everything);
    });
  });

  group('pairing', () {
    test('the code holds all that is needed, and works once', () async {
      final a = await TestDevice.start(root, 0, 'میز کار & co');
      final b = await TestDevice.start(root, 1, 'Phone', kind: SyncDeviceKind.phone);
      final link = SyncLink.parse('${a.link()}')!;
      expect(link.device, a.node.self);
      final peer = await pairByLink(b.node, link, port: b.server.port);
      expect(peer.device.name, 'میز کار & co');
      expect(a.node.peers[b.node.self.id]!.secret, peer.secret);
      expect(a.node.peers[b.node.self.id]!.device.kind, SyncDeviceKind.phone);
      final c = await TestDevice.start(root, 2, 'Other');
      await expectLater(pairByLink(c.node, link, port: 1), fails(SyncErrorKind.refused));
      expect(a.node.peers, hasLength(1));
    });

    test('whoever answers in the place of the device is not talked to', () async {
      final a = await TestDevice.start(root, 0, 'Desk');
      final b = await TestDevice.start(root, 1, 'Phone');
      final wrong = SyncLink(
        device: SyncDevice(
          id: a.node.self.id,
          name: 'Desk',
          kind: SyncDeviceKind.computer,
          fingerprint: testIdentities[2].fingerprint,
        ),
        hosts: const ['127.0.0.1'],
        port: a.server.port,
        token: a.server.newToken(),
      );
      await expectLater(pairByLink(b.node, wrong, port: 1), fails(SyncErrorKind.stranger));
      expect(a.node.peers, isEmpty);
    });

    test('text that is no code', () {
      for (final t in ['', 'hello', 'https://example.com', 'mm6://pair', 'mm6://pair?v=1&i=x', 'mm6://other?v=1']) {
        expect(SyncLink.parse(t), isNull, reason: t);
      }
    });

    test('by number: both see the same one and agree', () async {
      final a = await TestDevice.start(root, 0, 'Desk');
      final b = await TestDevice.start(root, 1, 'Laptop');
      final shown = <String>[];
      final peer = await pairByNumber(
        b.node,
        hosts: const ['127.0.0.1'],
        port: a.server.port,
        ownPort: b.server.port,
        compare: (device, number) async {
          expect(device.name, 'Desk');
          shown.add(number);
          return true;
        },
      );
      expect(shown.single, matches(RegExp(r'^\d{6}$')));
      expect(a.numbers, shown);
      expect(a.node.peers[b.node.self.id]!.secret, peer.secret);
      a.write('Projects/Song.mm6', 'one');
      await a.sync(b);
      expect(b.read('Projects/Song.mm6'), 'one');
    });

    test('by number: either user can say no', () async {
      final a = await TestDevice.start(root, 0, 'Desk');
      final b = await TestDevice.start(root, 1, 'Laptop');
      Future<void> pair(Future<bool> Function() here) => pairByNumber(
        b.node,
        hosts: const ['127.0.0.1'],
        port: a.server.port,
        ownPort: b.server.port,
        compare: (_, _) => here(),
      );
      a.answer = (_) async => false;
      await expectLater(pair(() async => true), fails(SyncErrorKind.refused));
      a.answer = (_) => Completer<bool>().future;
      await expectLater(pair(() async => false), fails(SyncErrorKind.stopped));
      expect(a.node.peers, isEmpty);
      expect(b.node.peers, isEmpty);
      // It can be tried again at once.
      a.answer = (_) async => true;
      await pair(() async => true);
      expect(a.node.peers, hasLength(1));
      a.takesStrangers = false;
      await expectLater(pair(() async => true), fails(SyncErrorKind.closed));
    });

    test('the number depends on both certificates', () {
      SyncDevice d(int cert) => SyncDevice(
        id: 'A' * 16,
        name: 'x',
        kind: SyncDeviceKind.phone,
        fingerprint: testIdentities[cert].fingerprint,
      );
      String n(int a, int b) => pairingNumber(asking: d(a), asked: d(b), nonceA: 'n', nonceB: 'm');
      expect({n(0, 1), n(1, 0), n(0, 2), n(2, 1)}, hasLength(4));
    });
  });

  group('others', () {
    Future<(int, String)> ask(
      TestDevice d,
      String method,
      String path, {
      String? auth,
      Object? body,
      String? origin,
    }) async {
      final http = HttpClient(context: SecurityContext(withTrustedRoots: false))
        ..badCertificateCallback = (_, _, _) => true;
      final r = await http.openUrl(method, Uri.parse('https://127.0.0.1:${d.server.port}$path'));
      if (auth != null) r.headers.set('authorization', auth);
      if (origin != null) r.headers.set('origin', origin);
      if (body != null) r.add(utf8.encode(jsonEncode(body)));
      final a = await r.close();
      final text = await utf8.decodeStream(a);
      http.close(force: true);
      return (a.statusCode, text);
    }

    test('strangers get nothing, and friends only what is in the folders', () async {
      final (a, b) = await twoDevices(root);
      a
        ..write('Projects/Song.mm6', 'one')
        ..write('Narration/take.wav', 'private');
      File(p.join(a.root.path, 'Music', 'secret.txt')).writeAsStringSync('secret');
      for (final auth in [null, 'Mm6 ${b.node.self.id} wrong', 'Mm6 nobody x', 'Bearer x']) {
        expect((await ask(a, 'GET', '/v1/index', auth: auth)).$1, 401, reason: '$auth');
      }
      final good = 'Mm6 ${b.node.self.id} ${b.node.peers[a.node.self.id]!.secret}';
      final (status, text) = await ask(a, 'GET', '/v1/index', auth: good);
      expect(status, 200);
      expect(text, contains('Song.mm6'));
      expect(text, isNot(contains('take.wav')));
      final hash = 'a' * 64;
      for (final path in ['Projects/../secret.txt', '../secret.txt', 'secret.txt', 'Narration/take.wav']) {
        final q = 'path=${Uri.encodeQueryComponent(path)}&hash=$hash';
        expect((await ask(a, 'GET', '/v1/file?$q', auth: good)).$1, 403);
        final offer = {
          'file': [path, 3, 0, hash],
        };
        expect((await ask(a, 'POST', '/v1/offer', auth: good, body: offer)).$1, anyOf(400, 403));
      }
      expect((await ask(a, 'PUT', '/v1/content?hash=$hash&from=0', auth: good, body: 'x')).$1, 409);
      final remove = {'path': 'Projects/Song.mm6', 'hash': hash};
      expect((await ask(a, 'POST', '/v1/remove', auth: good, body: remove)).$1, 403);
      expect((await ask(a, 'GET', '/v1/hello', origin: 'https://example.com')).$1, 403);
      expect((await ask(a, 'GET', '/v1/hello')).$1, 200);
      final pair = {'device': b.node.self.toJson(), 'token': 'x'};
      expect((await ask(a, 'POST', '/v1/pair/link', body: pair)).$1, 403);
    });

    test('an unpaired device is told so', () async {
      final (a, b) = await twoDevices(root);
      final c = await SyncClient.toPeer(b.node, b.node.peers[a.node.self.id]!);
      await c.unpair();
      c.close();
      expect(a.gone, [b.node.self.id]);
      await expectLater(b.sync(a), fails(SyncErrorKind.unpaired));
    });

    test('nobody there, and somebody else there', () async {
      final (a, b) = await twoDevices(root);
      final port = a.server.port;
      await a.server.close();
      await expectLater(b.sync(a), fails(SyncErrorKind.unreachable));
      final c = await TestDevice.start(root, 2, 'Other');
      await c.server.close();
      await c.listen(port: port);
      expect(c.server.port, port);
      await expectLater(b.sync(a), fails(SyncErrorKind.stranger));
    });

    test('the certificate is made anew and stays readable', () {
      final i = SyncIdentity.generate();
      expect(isDeviceId(i.id), isTrue);
      expect(isFingerprint(i.fingerprint), isTrue);
      final back = SyncIdentity.fromJson(jsonDecode(jsonEncode(i.toJson())))!;
      expect(back.fingerprint, i.fingerprint);
      back.context;
    });
  });

  group('files here', () {
    test('only what changed is read again; young files wait', () async {
      final a = await TestDevice.start(root, 0, 'Desk', settle: const Duration(seconds: 2));
      a
        ..write('Projects/Song.mm6', 'one')
        ..write('Projects/New.mm6', 'new', at: DateTime.now());
      var read = 0;
      Future<SyncIndex> scan() {
        read = 0;
        return a.node.store.scan(onProgress: (_, total) => read = total);
      }

      final first = await scan();
      expect(first.files.keys, [syncKey('Projects/Song.mm6')]);
      expect(first.unsure, {syncKey('Projects/New.mm6')});
      expect(read, 3);
      await scan();
      expect(read, 0);
      a.write('Projects/Song.mm6', 'other', at: ago(2));
      a.delete('Projects/New.mm6');
      expect((await scan()).files.values.single.hash, isNot(first.files.values.single.hash));
      expect(read, 5);
    });

    test('what is kept goes after thirty days', () async {
      final a = await TestDevice.start(root, 0, 'Desk');
      final store = a.node.store;
      for (final day in ['2020-01-02 03.04.05', '2099-01-02 03.04.05 (2)', 'mine']) {
        File(p.join(store.older, day, 'Projects', 'x.mm6'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(day);
      }
      expect(await store.olderVersions(), hasLength(2));
      await store.tidy();
      expect((await store.olderVersions()).single.when.year, 2099);
      // Not one of ours: not touched.
      expect(Directory(p.join(store.older, 'mine')).existsSync(), isTrue);
    });
  });
}
