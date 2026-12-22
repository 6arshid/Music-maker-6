import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'sync_identity.dart';

/// What kind of device it is, for its picture in the list.
enum SyncDeviceKind { computer, phone }

/// What devices tell about themselves.
@immutable
class SyncDevice {
  const SyncDevice({required this.id, required this.name, required this.kind, required this.fingerprint});

  final String id;
  final String name;
  final SyncDeviceKind kind;

  /// Of its certificate.
  final String fingerprint;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'kind': kind.name, 'print': fingerprint};

  static SyncDevice? fromJson(Object? j) => switch (j) {
    {'id': final String id, 'name': final String name, 'print': final String print}
        when isDeviceId(id) && isFingerprint(print) =>
      SyncDevice(id: id, name: cleanDeviceName(name), kind: _kind(j['kind']), fingerprint: print),
    _ => null,
  };

  static SyncDeviceKind _kind(Object? name) =>
      SyncDeviceKind.values.firstWhere((k) => k.name == name, orElse: () => SyncDeviceKind.computer);

  @override
  bool operator ==(Object other) =>
      other is SyncDevice &&
      other.id == id &&
      other.name == name &&
      other.kind == kind &&
      other.fingerprint == fingerprint;

  @override
  int get hashCode => Object.hash(id, name, kind, fingerprint);
}

/// A name another device sent, short and on one line.
String cleanDeviceName(String name) {
  final s = name.replaceAll(RegExp(r'[\x00-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069]+'), ' ').trim();
  final r = s.runes.take(40).toList();
  return r.isEmpty ? 'Edner records 6' : String.fromCharCodes(r).trim();
}

/// What the QR code of a device says: who it is, where it listens, and a
/// [token] that lets whoever has seen the code pair with it, once.
@immutable
class SyncLink {
  const SyncLink({required this.device, required this.hosts, required this.port, required this.token});

  final SyncDevice device;

  /// Its addresses; a computer often has several.
  final List<String> hosts;
  final int port;
  final String token;

  static const scheme = 'mm6';

  @override
  String toString() => Uri(
    scheme: scheme,
    host: 'pair',
    queryParameters: {
      'v': '1',
      'i': device.id,
      'n': device.name,
      'k': device.kind.name,
      'f': device.fingerprint,
      'a': hosts.join(','),
      'p': '$port',
      't': token,
    },
  ).toString();

  /// Null when [text] is anything else.
  static SyncLink? parse(String text) {
    final Map<String, String> q;
    try {
      final uri = Uri.parse(text.trim());
      if (uri.scheme != scheme || uri.host != 'pair') return null;
      q = uri.queryParameters;
    } on FormatException {
      return null;
    }
    final device = SyncDevice.fromJson({'id': q['i'], 'name': q['n'], 'kind': q['k'], 'print': q['f']});
    final port = int.tryParse(q['p'] ?? '');
    final hosts = [
      for (final h in (q['a'] ?? '').split(','))
        if (isPlainHost(h)) h,
    ];
    final token = q['t'] ?? '';
    if (q['v'] != '1' || device == null || port == null || port < 1 || port > 65535) return null;
    if (hosts.isEmpty || token.isEmpty) return null;
    return SyncLink(device: device, hosts: hosts.take(8).toList(), port: port, token: token);
  }
}

final _host = RegExp(r'^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$');

/// An IPv4 address or a name, without anything around it.
bool isPlainHost(String s) => _host.hasMatch(s);

/// The number both screens show when two devices are paired without a code
/// to scan. It depends on both certificates, so somebody in between (who
/// would have to show one of their own to each side) makes the numbers
/// differ. The asking side is bound to its [nonceA] before it sees [nonceB]:
/// nobody can try until the numbers happen to match.
String pairingNumber({
  required SyncDevice asking,
  required SyncDevice asked,
  required String nonceA,
  required String nonceB,
}) {
  final text = [
    'mm6-pair-1',
    for (final d in [asking, asked]) ...[d.id, d.fingerprint],
    nonceA,
    nonceB,
  ].join('\n');
  final h = sha256.convert(utf8.encode(text)).bytes;
  final n = ((h[0] << 24 | h[1] << 16 | h[2] << 8 | h[3]) & 0xffffffff) % 1000000;
  return '$n'.padLeft(6, '0');
}

/// What binds the asking side to its [nonce].
String pairingCommitment(SyncDevice asking, String nonce) =>
    sha256.convert(utf8.encode('mm6-commit-1\n${asking.id}\n${asking.fingerprint}\n$nonce')).toString();
