// Devices that find each other, on this computer only.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/sync/sync_beacon.dart';
import 'package:edner_records_6/services/sync/sync_pairing.dart';

import '../../helpers/sync_devices.dart';

void main() {
  final here = InternetAddress.loopbackIPv4;
  final devices = [
    for (final (i, name) in ['Desk', 'Phone'].indexed)
      SyncDevice(
        id: testIdentities[i].id,
        name: name,
        kind: SyncDeviceKind.values[i],
        fingerprint: testIdentities[i].fingerprint,
      ),
  ];

  /// A free port to say hello to.
  Future<int> freePort() async {
    final s = await RawDatagramSocket.bind(here, 0);
    final port = s.port;
    s.close();
    return port;
  }

  Future<SyncRadio> beacon(int n, int port, List<int> to, {bool open = false}) async {
    final b = await SyncBeacon.start(
      self: () => devices[n],
      port: 5000 + n,
      open: () => open,
      address: here,
      listenOn: port,
      targets: () async => [for (final t in to) (here, t)],
    );
    addTearDown(b.close);
    return b;
  }

  test('one that turns up is heard, and hears the one that was there', () async {
    final (a, b) = (await freePort(), await freePort());
    final first = await beacon(0, a, [b]);
    final heardByFirst = first.heard.first;
    // Says hello once it is there; the first one only answers.
    final second = await beacon(1, b, [a, b], open: true);
    final heardBySecond = second.heard.first;
    expect(await heardByFirst, SyncSighting(device: devices[1], host: '127.0.0.1', port: 5001, open: true));
    expect(await heardBySecond, SyncSighting(device: devices[0], host: '127.0.0.1', port: 5000));
  });

  test('what is no message of ours is passed over, and itself it does not hear', () async {
    final port = await freePort();
    final b = await beacon(0, port, [port]);
    final heard = <SyncSighting>[];
    b.heard.listen(heard.add);
    final s = await RawDatagramSocket.bind(here, 0);
    void say(Object data) => s.send(data is List<int> ? data : utf8.encode(data as String), here, port);
    final good = {'mm6': 1, ...devices[1].toJson(), 'port': 5001};
    say([0xff, 0xfe, 0x00]);
    say('[]');
    say('{"mm6":2}');
    say(jsonEncode({...good, 'port': 0}));
    say(jsonEncode({...good, 'print': 'short'}));
    say(jsonEncode({...good, 'name': 'x' * 3000}));
    say(jsonEncode({...good, 'name': 'A\nB\u202e'}));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    s.close();
    expect([for (final h in heard) h.device.name], ['A B']);
  });
}
