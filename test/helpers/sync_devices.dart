import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/sync/sync_client.dart';
import 'package:edner_records_6/services/sync/sync_files.dart';
import 'package:edner_records_6/services/sync/sync_identity.dart';
import 'package:edner_records_6/services/sync/sync_node.dart';
import 'package:edner_records_6/services/sync/sync_pairing.dart';
import 'package:edner_records_6/services/sync/sync_run.dart';
import 'package:edner_records_6/services/sync/sync_server.dart';
import 'package:edner_records_6/services/sync/sync_store.dart';
import 'package:path/path.dart' as p;

/// Keys take a moment to make, so the tests share a few.
final testIdentities = [for (var i = 0; i < 3; i++) SyncIdentity.generate()]..sort((a, b) => a.id.compareTo(b.id));

/// A device with folders of its own and a real server on this computer.
class TestDevice {
  TestDevice._(this.root, this.node);

  static Future<TestDevice> start(
    Directory root,
    int number,
    String name, {
    SyncDeviceKind kind = SyncDeviceKind.computer,
    Set<SyncFolder> folders = SyncFolder.defaults,
    Duration settle = Duration.zero,
  }) async {
    final base = Directory(p.join(root.path, 'device$number'))..createSync(recursive: true);
    late final TestDevice d;
    final store = SyncStore(
      roots: {for (final f in SyncFolder.values) f: p.join(base.path, 'Music', f.wire)},
      cache: p.join(base.path, 'cache'),
      older: p.join(base.path, 'Older'),
      memory: p.join(base.path, 'state', 'files.json'),
      settle: settle,
      isHeld: (file) => d.open.contains(p.canonicalize(file)),
    );
    d = TestDevice._(
      base,
      SyncNode(
        identity: testIdentities[number],
        store: store,
        memory: SyncMemory(p.join(base.path, 'state')),
        name: name,
        kind: kind,
        folders: folders,
      ),
    );
    await d.listen();
    addTearDown(() => d.server.close());
    return d;
  }

  final Directory root;
  final SyncNode node;
  late SyncServer server;

  /// Files open in the app.
  final open = <String>{};
  final arrived = <String>[];
  final gone = <String>[];
  bool takesStrangers = true;

  /// What its user says to a number, and the numbers it was shown.
  Future<bool> Function(String number) answer = (_) async => true;
  final numbers = <String>[];

  Future<void> listen({int port = 0}) async => server = await SyncServer.start(
    node: node,
    port: port,
    address: InternetAddress.loopbackIPv4,
    onPaired: (_) {},
    onAsked: (device, number, withdrawn) {
      numbers.add(number);
      return answer(number);
    },
    isOpen: () => takesStrangers,
    onChange: (_, path) => arrived.add(path),
    onGone: (peer) => gone.add(peer.id),
  );

  SyncLink link() =>
      SyncLink(device: node.self, hosts: const ['127.0.0.1'], port: server.port, token: server.newToken());

  File file(String path) => File(p.joinAll([root.path, 'Music', ...path.split('/')]));

  void write(String path, String text, {DateTime? at}) {
    file(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text)
      ..setLastModifiedSync(at ?? DateTime.now().subtract(const Duration(minutes: 5)));
  }

  String? read(String path) => file(path).existsSync() ? file(path).readAsStringSync() : null;

  void delete(String path) => file(path).deleteSync();

  /// All files with their content.
  Map<String, String> get everything {
    final music = Directory(p.join(root.path, 'Music'));
    if (!music.existsSync()) return const {};
    return {
      for (final f in music.listSync(recursive: true))
        if (f is File) p.split(p.relative(f.path, from: music.path)).join('/'): f.readAsStringSync(),
    };
  }

  Future<List<String>> olderTexts() async => [
    for (final v in await node.store.olderVersions()) File(v.file).readAsStringSync(),
  ];

  Future<SyncResult> sync(
    TestDevice other, {
    SyncCancel? cancel,
    void Function(SyncProgress)? onProgress,
    void Function(String path)? onHere,
  }) => runSync(
    node,
    node.peers[other.node.self.id]!,
    cancel: cancel ?? SyncCancel(),
    onProgress: onProgress,
    onHere: onHere,
  );
}

/// Two devices that know each other.
Future<(TestDevice, TestDevice)> twoDevices(Directory root) async {
  final a = await TestDevice.start(root, 0, 'Desk');
  final b = await TestDevice.start(root, 1, 'Phone', kind: SyncDeviceKind.phone);
  await pairByLink(b.node, a.link(), port: b.server.port);
  return (a, b);
}
