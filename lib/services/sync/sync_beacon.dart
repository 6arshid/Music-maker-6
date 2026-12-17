import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'sync_pairing.dart';

/// A device that was heard on the local network.
@immutable
class SyncSighting {
  const SyncSighting({required this.device, required this.host, required this.port, this.open = false});

  final SyncDevice device;
  final String host;

  /// Where its [SyncServer] listens.
  final int port;

  /// Its page for pairing is open: it can be asked.
  final bool open;

  @override
  bool operator ==(Object other) =>
      other is SyncSighting && other.device == device && other.host == host && other.port == port && other.open == open;

  @override
  int get hashCode => Object.hash(device, host, port, open);
}

/// Finds other devices and lets them find this one. A faked one stands in
/// for it in tests.
abstract interface class SyncRadio {
  Stream<SyncSighting> get heard;

  /// Says now that this device is here, and asks the others to do the same.
  void call();
  Future<void> close();
}

typedef SyncRadioStarter = Future<SyncRadio> Function({
  required SyncDevice Function() self,
  required int port,
  required bool Function() open,
});

/// Says every now and then, to everybody on the local network, that this
/// device is here: its name and where it listens, never a file or a secret.
/// Anybody could say the same, so nothing is believed but the certificate
/// the device shows when it is called.
class SyncBeacon implements SyncRadio {
  SyncBeacon._(this._socket, this._self, this._port, this._open, this._targets);

  static const udpPort = 47612;
  static const _openPause = Duration(seconds: 5);
  static const _quietPause = Duration(seconds: 30);

  final RawDatagramSocket _socket;
  final SyncDevice Function() _self;
  final int _port;
  final bool Function() _open;

  /// Where to say it. Networks come and go, so it is asked every time.
  final Future<List<(InternetAddress, int)>> Function() _targets;

  final _heard = StreamController<SyncSighting>.broadcast();
  final _answered = <String, DateTime>{};
  Timer? _timer;
  bool _closed = false;

  @override
  Stream<SyncSighting> get heard => _heard.stream;

  static Future<SyncRadio> start({
    required SyncDevice Function() self,
    required int port,
    required bool Function() open,
    Object? address,
    int listenOn = udpPort,
    Future<List<(InternetAddress, int)>> Function()? targets,
  }) async {
    // Two copies of the app on one computer share the port.
    final socket = await RawDatagramSocket.bind(address ?? InternetAddress.anyIPv4, listenOn, reuseAddress: true);
    socket.broadcastEnabled = true;
    final b = SyncBeacon._(socket, self, port, open, targets ?? _everybody);
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var d = socket.receive(); d != null; d = socket.receive()) {
        b._hear(d);
      }
    }, onError: (Object _) {});
    b.call();
    return b;
  }

  static Future<List<(InternetAddress, int)>> _everybody() async => [
    for (final a in await _addresses()) (InternetAddress('${a.substring(0, a.lastIndexOf('.'))}.255'), udpPort),
    (InternetAddress('255.255.255.255'), udpPort),
  ];

  @override
  void call() {
    if (_closed) return;
    _timer?.cancel();
    _timer = Timer(_open() ? _openPause : _quietPause, call);
    unawaited(_say());
  }

  Future<void> _say() async {
    final message = _message(asking: true);
    try {
      for (final (address, port) in await _targets()) {
        if (_closed) return;
        _send(message, address, port);
      }
    } on Object {
      // No network right now.
    }
  }

  void _send(List<int> message, InternetAddress to, int port) {
    try {
      _socket.send(message, to, port);
    } on SocketException {
      // This network does not take it.
    }
  }

  List<int> _message({required bool asking}) =>
      utf8.encode(jsonEncode({'mm6': 1, ..._self().toJson(), 'port': _port, 'open': _open(), if (asking) 'ask': true}));

  void _hear(Datagram d) {
    if (_closed || d.data.length > 2048) return;
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(d.data));
    } on FormatException {
      return;
    }
    if (j is! Map || j['mm6'] != 1) return;
    final device = SyncDevice.fromJson(j);
    final port = j['port'];
    if (device == null || device.id == _self().id || port is! int || port < 1 || port > 65535) return;
    final host = d.address.address;
    _heard.add(SyncSighting(device: device, host: host, port: port, open: j['open'] == true));
    if (j['ask'] != true) return;
    // Answer the one who asks, but nobody more than once a second.
    final now = DateTime.now();
    final last = _answered[host];
    if (last != null && now.difference(last) < const Duration(seconds: 1)) return;
    if (_answered.length > 200) _answered.clear();
    _answered[host] = now;
    _send(_message(asking: false), d.address, d.port);
  }

  @override
  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    _socket.close();
    await _heard.close();
  }
}

/// Adapters of virtual machines and tunnels: other devices cannot reach
/// them, so their addresses come last.
final _virtual = RegExp(
  r'virtual|vethernet|vmware|vbox|docker|wsl|hyper-v|tap-|^tun|^tap|^utun|^veth|^br-|rmnet|loopback|bluetooth',
  caseSensitive: false,
);

Future<List<String>> _addresses() async {
  final List<NetworkInterface> all;
  try {
    all = await NetworkInterface.list(type: InternetAddressType.IPv4);
  } on OSError {
    return const [];
  } on SocketException {
    return const [];
  }
  final found = [
    for (final i in all)
      for (final a in i.addresses)
        // 169.254.x.x: an adapter without a network.
        if (!a.isLoopback && !a.address.startsWith('169.254.')) (a.address, _virtual.hasMatch(i.name)),
  ];
  return [
    for (final v in [false, true])
      for (final (address, virtual) in found)
        if (virtual == v) address,
  ];
}

/// The addresses of this device on its networks, the likeliest first.
Future<List<String>> ownAddresses() => _addresses();
