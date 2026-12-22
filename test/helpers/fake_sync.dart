import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:edner_records_6/features/phone/phone_library.dart';
import 'package:edner_records_6/features/sync/sync_state.dart';
import 'package:edner_records_6/services/sync/sync_beacon.dart';
import 'package:edner_records_6/services/sync/sync_client.dart';
import 'package:edner_records_6/services/sync/sync_node.dart';
import 'package:edner_records_6/services/sync/sync_pairing.dart';
import 'package:edner_records_6/services/sync/sync_run.dart';

/// A device that is only a name. [n] is a single digit.
SyncDevice fakeDevice(int n, String name, [SyncDeviceKind kind = SyncDeviceKind.computer]) =>
    SyncDevice(id: '$n' * 16, name: name, kind: kind, fingerprint: '$n' * 43);

SyncPeer fakePeer(int n, String name, {SyncDeviceKind kind = SyncDeviceKind.computer, DateTime? synced}) =>
    SyncPeer(device: fakeDevice(n, name, kind), secret: 'x' * 43, synced: synced);

/// Shows a state without any network, and writes down what it is asked.
class FakeSync extends SyncNotifier {
  FakeSync(this.start);

  final SyncState start;
  final asked = <String>[];

  /// What the number dialog gets, and whether it is thrown after.
  String number = '402715';
  SyncErrorKind? fails;
  bool? same;

  @override
  SyncState build() => start;

  @override
  bool get webIsOpen => state.web.isNotEmpty;
  @override
  void viewOpened() => asked.add('opened');
  @override
  void viewClosed() => asked.add('closed');
  @override
  Future<void> syncNow([String? id]) async => asked.add('now $id');
  @override
  void stopRun() => asked.add('stop');
  @override
  Future<void> forget(String id) async => asked.add('forget $id');
  @override
  Future<void> connectByLink(SyncLink link) async {
    asked.add('link ${link.device.name}');
    if (fails case final f?) throw SyncException(f);
  }

  @override
  Future<void> connectByNumber({
    required String host,
    required int port,
    String? fingerprint,
    required Future<bool> Function(SyncDevice device, String number) compare,
  }) async {
    asked.add('number $host:$port');
    same = await compare(fakeDevice(8, 'Studio PC'), number);
    if (fails case final f?) throw SyncException(f);
  }

  @override
  Future<void> closeWeb() async => state = state.copyWith(web: const []);
  @override
  void filesChanged() => asked.add('changed');
}

/// What a desk looks like that keeps two devices the same.
SyncState busySync() => SyncState(
  power: SyncPower.on,
  name: 'Studio PC',
  port: 47610,
  addresses: const ['192.168.1.20'],
  devices: [
    SyncDeviceState(
      fakePeer(1, 'Pixel 9', kind: SyncDeviceKind.phone),
      near: true,
      progress: const SyncProgress(SyncPhase.copying, done: 37, total: 100, file: 'Exports/Night Drive.wav'),
    ),
    SyncDeviceState(
      fakePeer(2, 'Laptop'),
      near: true,
      result: SyncResult()..conflicts.add('Projects/Rain (Laptop).mm6'),
      error: SyncErrorKind.failed,
    ),
    SyncDeviceState(fakePeer(3, 'Old laptop')),
  ],
  nearby: [SyncSighting(device: fakeDevice(4, 'Living room', SyncDeviceKind.phone), host: '192.168.1.31', port: 47610)],
  link: SyncLink(
    device: fakeDevice(9, 'Studio PC'),
    hosts: const ['192.168.1.20'],
    port: 47610,
    token: 'abcdefghijklmnopqrstuv',
  ),
  web: const ['http://192.168.1.20:47611/abcdefghijklmnopqrstuv/'],
);

final _day = DateTime(2026, 3, 14, 18, 30);

PhoneFile fakeFile(String path, {int size = 4200000, int days = 0}) => PhoneFile(
  file: 'C:/none/$path',
  path: path,
  size: size,
  modified: _day.subtract(Duration(days: days)),
);

List<PhoneFile> fakeFiles() => [
  fakeFile('Projects/Night Drive.mm6', size: 86000),
  fakeFile('Projects/باران شب.mm6', size: 132000, days: 2),
  fakeFile('Exports/Night Drive.wav', size: 38400000),
  fakeFile('Recordings/Take 4.wav', size: 9100000, days: 1),
  fakeFile('Shared/lyrics.pdf', size: 61000, days: 5),
];

List<Override> syncOverrides(FakeSync sync, {List<PhoneFile> files = const []}) => [
  syncProvider.overrideWith(() => sync),
  phoneFilesProvider.overrideWith((ref) async => files),
];
