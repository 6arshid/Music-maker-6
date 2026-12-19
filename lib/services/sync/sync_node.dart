import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import 'sync_files.dart';
import 'sync_identity.dart';
import 'sync_pairing.dart';
import 'sync_store.dart';

/// A device this one was paired with.
@immutable
class SyncPeer {
  const SyncPeer({required this.device, required this.secret, this.hosts = const [], this.port = 0, this.synced});

  final SyncDevice device;

  /// Known to these two devices only; every request carries it.
  final String secret;

  /// Where it was last seen.
  final List<String> hosts;
  final int port;

  /// When everything was the same on both for the last time.
  final DateTime? synced;

  String get id => device.id;

  SyncPeer copyWith({SyncDevice? device, List<String>? hosts, int? port, DateTime? synced}) => SyncPeer(
    device: device ?? this.device,
    secret: secret,
    hosts: hosts ?? this.hosts,
    port: port ?? this.port,
    synced: synced ?? this.synced,
  );

  /// Seen at [host] just now: that one is tried first from now on.
  SyncPeer seenAt(String host, int port) =>
      copyWith(hosts: [host, ...hosts.where((h) => h != host)].take(6).toList(), port: port);

  Map<String, Object?> toJson() => {
    ...device.toJson(),
    'secret': secret,
    'hosts': hosts,
    'port': port,
    if (synced != null) 'synced': synced!.toUtc().toIso8601String(),
  };

  static SyncPeer? fromJson(Object? j) {
    final device = SyncDevice.fromJson(j);
    if (device == null || j is! Map || j['secret'] is! String) return null;
    return SyncPeer(
      device: device,
      secret: j['secret'] as String,
      hosts: [...(j['hosts'] as List? ?? const []).whereType<String>().where(isPlainHost)],
      port: j['port'] is int ? j['port'] as int : 0,
      synced: DateTime.tryParse('${j['synced']}')?.toLocal(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SyncPeer &&
      other.device == device &&
      other.secret == secret &&
      listEquals(other.hosts, hosts) &&
      other.port == port &&
      other.synced == synced;

  @override
  int get hashCode => Object.hash(device, secret, Object.hashAll(hosts), port, synced);
}

/// What two devices both had after the last time, for each other device.
/// See [planSync] for what it is good for.
class SyncMemory {
  SyncMemory(this.folder);

  final String folder;
  final _bases = <String, Map<String, String>>{};

  String _file(String peer) => p.join(folder, 'peer-$peer.json');

  Future<Map<String, String>> of(String peer) async {
    if (_bases[peer] case final known?) return known;
    Map<String, String> read;
    try {
      final j = jsonDecode(await fs.file(_file(peer)).readAsString()) as Map;
      read = {
        for (final MapEntry(:key, :value) in j.entries)
          if (key is String && value is String && isHash(value)) key: value,
      };
    } on Object {
      read = {}; // Files that differ are both kept then.
    }
    return _bases[peer] ??= read;
  }

  /// Takes in [agreed]: key → hash, null for what is gone on both sides.
  Future<void> agree(String peer, Map<String, String?> agreed) async {
    if (agreed.isEmpty) return;
    final base = await of(peer);
    for (final MapEntry(:key, :value) in agreed.entries) {
      value == null ? base.remove(key) : base[key] = value;
    }
    await writeSafely(_file(peer), jsonEncode(base));
  }

  Future<void> forget(String peer) async {
    _bases.remove(peer);
    try {
      await fs.file(_file(peer)).delete();
    } on FileSystemException {
      // There was none.
    }
  }
}

/// This device in the network: what the server answers with and what a run
/// works on.
class SyncNode {
  SyncNode({
    required this.identity,
    required this.store,
    required this.memory,
    required String name,
    required this.kind,
    this.folders = SyncFolder.defaults,
    this.removes = false,
  }) : self = SyncDevice(id: identity.id, name: cleanDeviceName(name), kind: kind, fingerprint: identity.fingerprint);

  final SyncIdentity identity;
  final SyncDeviceKind kind;
  SyncDevice self;
  SyncStore store;
  final SyncMemory memory;

  /// The folders that take part.
  Set<SyncFolder> folders;

  /// Whether what is deleted elsewhere goes here too.
  bool removes;

  final peers = <String, SyncPeer>{};

  /// The device this one is at work with, and whether that one has agreed
  /// to it yet.
  String? workingWith;
  bool workStarted = false;

  set name(String name) =>
      self = SyncDevice(id: self.id, name: cleanDeviceName(name), kind: self.kind, fingerprint: self.fingerprint);
}
