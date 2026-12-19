import 'dart:async';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/error_log.dart';
import '../../core/fs.dart';
import '../../core/theme/theme.dart';
import '../../engine/audio_input.dart';
import '../../services/phone_link.dart';
import '../../services/sync/sync_beacon.dart';
import '../../services/sync/sync_client.dart';
import '../../services/sync/sync_files.dart';
import '../../services/sync/sync_identity.dart';
import '../../services/sync/sync_node.dart';
import '../../services/sync/sync_pairing.dart';
import '../../services/sync/sync_run.dart';
import '../../services/sync/sync_server.dart';
import '../../services/sync/sync_store.dart';
import '../../services/sync/web_share.dart';
import '../browser/browser_state.dart';
import '../project/document.dart';
import '../project/templates.dart';
import '../transport/transport_state.dart';
import 'sync_prefs.dart';

/// Where the servers listen; tests stay on this computer.
typedef SyncListen = ({Object address, int port, int webPort});

final syncListenProvider = Provider<SyncListen>(
  (ref) => (address: InternetAddress.anyIPv4, port: 47610, webPort: 47611),
);
final syncRadioProvider = Provider<SyncRadioStarter>((ref) => SyncBeacon.start);
final syncIdentityMakerProvider = Provider<Future<SyncIdentity> Function()>((ref) => makeIdentity);
final ownAddressesProvider = Provider<Future<List<String>> Function()>((ref) => ownAddresses);

/// The folders of this device that can take part. One that lies in another
/// is left out: its files would be there twice.
final syncRootsProvider = Provider<Map<SyncFolder, String>>((ref) {
  final dirs = ref.watch(appDirsProvider);
  final roots = {
    SyncFolder.projects: dirs.projects,
    SyncFolder.exports: dirs.exports,
    SyncFolder.shared: dirs.shared,
    SyncFolder.templates: dirs.templates,
    SyncFolder.narration: dirs.narration,
    // The only one the user can choose, so it is the one that gives way.
    SyncFolder.recordings: ref.watch(audioInputProvider.select((a) => a.folderPath)),
  };
  final out = <SyncFolder, String>{};
  for (final MapEntry(:key, :value) in roots.entries) {
    final clash = [
      ...out.values,
      dirs.olderVersions,
    ].any((o) => p.equals(o, value) || p.isWithin(o, value) || p.isWithin(value, o));
    if (!clash) out[key] = value;
  }
  return out;
});

/// Says whether a file is open in the app. The store asks it, and what keeps
/// the devices the same answers: that one needs the store itself.
class _OpenFile {
  bool Function(String file)? isHeld;
}

final _openFileProvider = Provider<_OpenFile>((ref) => _OpenFile());

/// The store of this device, as syncing and the web page use it.
final syncStoreProvider = Provider<SyncStore>((ref) {
  final dirs = ref.watch(appDirsProvider);
  final open = ref.watch(_openFileProvider);
  return SyncStore(
    roots: ref.watch(syncRootsProvider),
    // A phone empties its cache when it likes, also in the middle of a long
    // song. These parts are small in number and go away on their own.
    cache: onMobile ? p.join(dirs.support, 'Sync', 'Arriving') : p.join(dirs.cache, 'Sync'),
    older: dirs.olderVersions,
    memory: p.join(dirs.support, 'Sync', 'files.json'),
    isHeld: (file) => open.isHeld?.call(file) ?? false,
  );
});

enum SyncPower { off, starting, on, failed }

/// A paired device and how things stand with it.
@immutable
class SyncDeviceState {
  const SyncDeviceState(this.peer, {this.near = false, this.progress, this.error, this.result});

  final SyncPeer peer;

  /// It answered, or was heard, a moment ago.
  final bool near;

  /// Null when nothing goes on with it.
  final SyncProgress? progress;

  /// Why the last time did not work.
  final SyncErrorKind? error;

  /// What the last time brought.
  final SyncResult? result;

  bool get busy => progress != null;
}

@immutable
class SyncState {
  const SyncState({
    this.power = SyncPower.off,
    this.name = '',
    this.devices = const [],
    this.nearby = const [],
    this.link,
    this.port = 0,
    this.addresses = const [],
    this.newer,
    this.web = const [],
    this.changes = 0,
  });

  final SyncPower power;
  final String name;
  final List<SyncDeviceState> devices;

  /// Devices on the same network that are not paired.
  final List<SyncSighting> nearby;

  /// What the QR code says, while somebody looks at it.
  final SyncLink? link;
  final int port;
  final List<String> addresses;

  /// The open project, when another device has a newer version of it.
  final String? newer;

  /// The addresses of the page for phones without the app; empty = off.
  final List<String> web;

  /// Counts what arrived, for lists of files.
  final int changes;

  bool get on => power == SyncPower.on;
  bool get busy => devices.any((d) => d.busy);

  SyncState copyWith({
    SyncPower? power,
    String? name,
    List<SyncDeviceState>? devices,
    List<SyncSighting>? nearby,
    SyncLink? Function()? link,
    int? port,
    List<String>? addresses,
    String? Function()? newer,
    List<String>? web,
    int? changes,
  }) => SyncState(
    power: power ?? this.power,
    name: name ?? this.name,
    devices: devices ?? this.devices,
    nearby: nearby ?? this.nearby,
    link: link == null ? this.link : link(),
    port: port ?? this.port,
    addresses: addresses ?? this.addresses,
    newer: newer == null ? this.newer : newer(),
    web: web ?? this.web,
    changes: changes ?? this.changes,
  );
}

/// Another device that wants to be paired, and the number both show.
class SyncAsking {
  SyncAsking(this.device, this.number, this.withdrawn);

  final SyncDevice device;
  final String number;

  /// The other side has given up.
  final Future<void> withdrawn;
  final _answer = Completer<bool>();

  void answer(bool yes) {
    if (!_answer.isCompleted) _answer.complete(yes);
  }
}

/// Something worth a line in the hint bar.
sealed class SyncNews {
  const SyncNews();
}

class SyncDone extends SyncNews {
  const SyncDone(this.device, this.received, this.sent);
  final String device;
  final int received;
  final int sent;
}

class SyncPaired extends SyncNews {
  const SyncPaired(this.device);
  final String device;
}

/// A phone without the app has sent a file through the page.
class SyncUpload extends SyncNews {
  const SyncUpload(this.file);
  final String file;
}

final syncProvider = NotifierProvider<SyncNotifier, SyncState>(SyncNotifier.new);

/// Keeps this device and the paired ones the same for as long as the app is
/// open: when one turns up, when something changes here, and now and then.
class SyncNotifier extends Notifier<SyncState> {
  static const _tick = Duration(seconds: 30);

  /// Songs that are being written arrive whole.
  static const _afterChange = Duration(seconds: 5);

  /// How long a device counts as near after it was heard.
  static const _nearFor = Duration(seconds: 100);

  SyncNode? _node;
  SyncServer? _server;
  SyncRadio? _radio;
  WebShare? _web;
  final _watches = <StreamSubscription<void>>[];
  final _seen = <String, DateTime>{};
  final _tried = <String, DateTime>{};
  final _nearby = <String, (SyncSighting, DateTime)>{};
  Timer? _timer;
  Timer? _soon;
  SyncCancel? _cancel;
  int _viewers = 0;
  int _session = 0;
  Future<void> _before = Future.value();

  /// Files changed here since the last round.
  bool _changed = false;
  bool _running = false;
  bool _again = false;

  /// The open file, while it may be replaced because the user said so.
  String? _released;

  final _asking = StreamController<SyncAsking>.broadcast();
  final _news = StreamController<SyncNews>.broadcast();

  /// Devices that want to be paired now; the sync view answers.
  Stream<SyncAsking> get asking => _asking.stream;
  Stream<SyncNews> get news => _news.stream;

  SyncPrefsNotifier get _prefs => ref.read(syncPrefsProvider.notifier);

  @override
  SyncState build() {
    final on = ref.watch(syncPrefsProvider.select((x) => x.on));
    final store = ref.watch(syncStoreProvider);
    ref.read(_openFileProvider).isHeld = _isHeld;
    final session = ++_session;
    ref.listen(syncPrefsProvider, (_, next) => _follow(next));
    ref.listen(documentProvider.select((d) => d.path), (_, path) {
      final newer = state.newer;
      if (newer != null && (path == null || !p.equals(path, newer))) state = state.copyWith(newer: () => null);
    });
    ref.onDispose(_stop);
    final prefs = ref.read(syncPrefsProvider);
    final devices = [for (final x in prefs.peers) SyncDeviceState(x)];
    if (!on) return SyncState(name: prefs.name, devices: devices);
    unawaited(Future(() => _start(session, store)));
    return SyncState(power: SyncPower.starting, name: prefs.name, devices: devices);
  }

  bool _is(int session) => ref.mounted && session == _session;

  Future<void> _start(int session, SyncStore store) async {
    // The one before gives its port back first.
    await _before;
    if (!_is(session)) return;
    final prefs = ref.read(syncPrefsProvider);
    final phone = ref.read(phoneLinkProvider);
    try {
      var identity = _prefs.identity;
      if (identity == null) {
        identity = await ref.read(syncIdentityMakerProvider)();
        if (!_is(session)) return;
        await _prefs.setIdentity(identity);
      }
      final name = prefs.name.isEmpty ? await phone.deviceName() : prefs.name;
      if (!_is(session)) return;
      if (prefs.peers.isEmpty) _makeFolders(store);
      final node = SyncNode(
        identity: identity,
        store: store,
        memory: SyncMemory(p.join(ref.read(appDirsProvider).support, 'Sync')),
        name: name,
        kind: onMobile ? SyncDeviceKind.phone : SyncDeviceKind.computer,
        folders: prefs.folders,
        removes: prefs.removes,
      );
      for (final x in prefs.peers) {
        node.peers[x.id] = x;
      }
      final listen = ref.read(syncListenProvider);
      final server = await SyncServer.start(
        node: node,
        port: listen.port,
        address: listen.address,
        isOpen: () => _viewers > 0,
        onPaired: (peer) => _paired(session, peer),
        onAsked: _ask,
        onChange: (_, path) => _arrived(session, [path]),
        onGone: (peer) {
          if (!_is(session)) return;
          unawaited(node.memory.forget(peer.id));
          _seen.remove(peer.id);
          _savePeers();
        },
        onSeen: (peer, host) {
          if (_is(session)) _near(peer.id, host, null);
        },
      );
      if (!_is(session)) return unawaited(server.close());
      _node = node;
      _server = server;
      state = state.copyWith(power: SyncPower.on, name: node.self.name, port: server.port);
      unawaited(store.tidy());
      _watch(store);
      await phone.hear(true);
      if (!_is(session)) return;
      try {
        final radio = await ref.read(syncRadioProvider)(
          self: () => node.self,
          port: server.port,
          open: () => _viewers > 0,
        );
        if (!_is(session)) return unawaited(radio.close());
        _radio = radio;
        _watches.add(radio.heard.listen(_heard));
      } on SocketException {
        // The port is taken or forbidden: devices are still found where
        // they were the last time, and through the code.
      }
      await _refreshAddresses();
      if (!_is(session)) return;
      if (_viewers > 0) _newLink();
      _timer = Timer.periodic(_tick, (_) => _onTick());
      _wake(const Duration(milliseconds: 500));
    } on Object catch (e, stack) {
      if (!_is(session)) return;
      ref.read(errorLogProvider).write(e, stack, doing: 'sync');
      state = state.copyWith(power: SyncPower.failed);
    }
  }

  /// The places files will be put, so that they can be watched. Only before
  /// the first device: later, a folder that is gone may be on a drive that
  /// is not there, and an empty one in its place would say all was deleted.
  void _makeFolders(SyncStore store) {
    final own = ref.read(appDirsProvider);
    for (final root in store.roots.values) {
      if (!p.isWithin(own.documents, root) && !p.isWithin(own.support, root)) continue;
      try {
        fs.directory(root).createSync(recursive: true);
      } on FileSystemException {
        // It is made when the first file arrives.
      }
    }
  }

  void _stop() {
    _session++;
    _cancel?.cancel();
    _timer?.cancel();
    _soon?.cancel();
    _tell?.cancel();
    for (final w in _watches) {
      unawaited(w.cancel());
    }
    _watches.clear();
    final radio = _radio;
    final server = _server;
    final web = _web;
    _radio = null;
    _server = null;
    _web = null;
    _node = null;
    _nearby.clear();
    _seen.clear();
    _tried.clear();
    _before = Future.wait([?radio?.close(), ?server?.close(), ?web?.close()]).then((_) {}, onError: (Object _) {});
  }

  /// Names and choices take effect at once.
  void _follow(SyncPrefs prefs) {
    final node = _node;
    if (node == null) return;
    final more = !node.folders.containsAll(prefs.folders);
    node
      ..folders = prefs.folders
      ..removes = prefs.removes;
    if (more) _wake(const Duration(seconds: 1), changed: true);
    if (prefs.name.isNotEmpty && prefs.name != node.self.name) {
      node.name = prefs.name;
      _radio?.call();
      state = state.copyWith(name: node.self.name);
      if (_viewers > 0) _newLink();
    }
  }

  // ---- The view -----------------------------------------------------------------

  /// The sync view is open: strangers may ask, and others are looked for
  /// more often.
  void viewOpened() {
    if (++_viewers > 1) return;
    _radio?.call();
    if (_server == null) return;
    _newLink();
    unawaited(
      _refreshAddresses().then((_) {
        if (_viewers > 0) _newLink();
      }),
    );
  }

  void viewClosed() {
    if (--_viewers > 0) return;
    _server?.dropToken();
    if (ref.mounted && state.link != null) state = state.copyWith(link: () => null);
  }

  Future<void> _refreshAddresses() async {
    final own = await ref.read(ownAddressesProvider)();
    if (ref.mounted && '$own' != '${state.addresses}') state = state.copyWith(addresses: own);
  }

  void _newLink() {
    final node = _node;
    final server = _server;
    if (node == null || server == null) return;
    final link = state.addresses.isEmpty
        ? null
        : SyncLink(
            device: node.self,
            hosts: state.addresses.take(6).toList(),
            port: server.port,
            token: server.newToken(),
          );
    state = state.copyWith(link: () => link);
  }

  // ---- Devices ------------------------------------------------------------------

  void _heard(SyncSighting s) {
    final node = _node;
    if (node == null) return;
    if (node.peers[s.device.id] case final peer?) {
      // Anybody can say a name; only the certificate counts when it is
      // called. Another one under its id is somebody else.
      if (peer.device.fingerprint != s.device.fingerprint) return;
      if (peer.device.name != s.device.name) {
        node.peers[peer.id] = peer.copyWith(device: s.device);
        _savePeers();
      }
      _near(peer.id, s.host, s.port);
      return;
    }
    // A flood of made-up devices stays small.
    if (_nearby.length >= 30 && !_nearby.containsKey(s.device.id)) return;
    _nearby[s.device.id] = (s, DateTime.now());
    _showNearby();
  }

  void _showNearby() {
    final limit = DateTime.now().subtract(_nearFor);
    _nearby.removeWhere((id, x) => x.$2.isBefore(limit) || (_node?.peers.containsKey(id) ?? false));
    final list = [for (final x in _nearby.values) x.$1]..sort((a, b) => a.device.name.compareTo(b.device.name));
    state = state.copyWith(nearby: list);
  }

  void _near(String id, String host, int? port) {
    final peer = _node?.peers[id];
    if (peer == null) return;
    final fresh = !_isNear(id);
    _seen[id] = DateTime.now();
    final now = peer.seenAt(host, port ?? peer.port);
    if (now != peer) {
      _node!.peers[id] = now;
      _savePeers();
    }
    if (fresh) {
      _showDevices();
      _wake(Duration(milliseconds: 300 + Random().nextInt(700)));
    }
  }

  bool _isNear(String id) {
    final at = _seen[id];
    return at != null && DateTime.now().difference(at) < _nearFor;
  }

  void _savePeers() {
    final node = _node;
    if (node == null) return;
    _prefs.setPeers(node.peers.values);
    _showDevices();
  }

  SyncDeviceState? _deviceOf(String id) => state.devices.where((d) => d.peer.id == id).firstOrNull;

  void _showDevices() {
    state = state.copyWith(
      devices: [
        for (final peer in _node?.peers.values ?? const <SyncPeer>[])
          SyncDeviceState(
            peer,
            near: _isNear(peer.id),
            progress: _deviceOf(peer.id)?.progress,
            error: _deviceOf(peer.id)?.error,
            result: _deviceOf(peer.id)?.result,
          ),
      ],
    );
  }

  void _set(String id, SyncDeviceState Function(SyncDeviceState d) change) {
    if (!ref.mounted) return;
    state = state.copyWith(devices: [for (final d in state.devices) d.peer.id == id ? change(d) : d]);
  }

  void _paired(int session, SyncPeer peer) {
    if (!_is(session)) return;
    _seen[peer.id] = DateTime.now();
    _nearby.remove(peer.id);
    _savePeers();
    _showNearby();
    _news.add(SyncPaired(peer.device.name));
    // The code was good for one device.
    if (_viewers > 0) _newLink();
    _wake(const Duration(seconds: 1), changed: true);
  }

  Future<bool> _ask(SyncDevice device, String number, Future<void> withdrawn) async {
    if (!_asking.hasListener) return false;
    final ask = SyncAsking(device, number, withdrawn);
    _asking.add(ask);
    return Future.any([ask._answer.future, withdrawn.then((_) => false)]);
  }

  /// Pairs with the device whose code was read. Throws [SyncException].
  Future<void> connectByLink(SyncLink link) async {
    final (node, server, session) = await _ready();
    if (link.device.id == node.self.id) throw const SyncException(SyncErrorKind.stranger, 'self');
    _paired(session, await pairByLink(node, link, port: server.port));
  }

  /// Pairs with a device nearby, or at an address the user typed: both
  /// screens show a number, and [compare] asks whether it is the same.
  Future<void> connectByNumber({
    required String host,
    required int port,
    String? fingerprint,
    required Future<bool> Function(SyncDevice device, String number) compare,
  }) async {
    final (node, server, session) = await _ready();
    final peer = await pairByNumber(
      node,
      hosts: [host],
      port: port,
      ownPort: server.port,
      expected: fingerprint,
      compare: compare,
    );
    _paired(session, peer);
  }

  Future<(SyncNode, SyncServer, int)> _ready() async {
    for (var i = 0; i < 100 && state.power == SyncPower.starting; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final node = _node;
    final server = _server;
    if (node == null || server == null) throw const SyncException(SyncErrorKind.failed, 'off');
    return (node, server, _session);
  }

  /// Forgets a device. Its files stay here and ours stay there; it is told,
  /// when it is near.
  Future<void> forget(String id) async {
    final node = _node;
    if (node == null) {
      _prefs.setPeers(ref.read(syncPrefsProvider).peers.where((x) => x.id != id));
      state = state.copyWith(devices: [...state.devices.where((d) => d.peer.id != id)]);
      return;
    }
    final peer = node.peers.remove(id);
    if (peer == null) return;
    if (node.workingWith == id) _cancel?.cancel();
    _seen.remove(id);
    _savePeers();
    await node.memory.forget(id);
    try {
      final client = await SyncClient.toPeer(node, peer);
      try {
        await client.unpair();
      } finally {
        client.close();
      }
    } on Object {
      // It notices when it calls the next time.
    }
  }

  // ---- Rounds -------------------------------------------------------------------

  void _watch(SyncStore store) {
    for (final MapEntry(key: folder, value: root) in store.roots.entries) {
      if (!fs.directory(root).existsSync()) continue;
      try {
        _watches.add(
          fs.directory(root).watch(recursive: true).listen((e) {
            // Songs are written under another name and then renamed.
            final to = e is FileSystemMoveEvent ? e.destination : null;
            if (isIgnoredName(p.basename(e.path)) && (to == null || isIgnoredName(p.basename(to)))) return;
            if (!(_node?.folders.contains(folder) ?? false)) return;
            _wake(_afterChange, changed: true);
          }, onError: (Object _) {}),
        );
      } on FileSystemException {
        // The rounds now and then find what changes.
      }
    }
  }

  /// Runs a round [after] that time. Each further change puts it off again;
  /// one that is to come sooner stays.
  void _wake(Duration after, {bool changed = false}) {
    if (_node == null) return;
    if (changed) _changed = true;
    if ((_soon?.isActive ?? false) && _soonIn < _afterChange && after >= _afterChange) return;
    _soon?.cancel();
    _soonIn = after;
    _soon = Timer(after, () => unawaited(_round()));
  }

  Duration _soonIn = Duration.zero;

  void _onTick() {
    _showNearby();
    _showDevices();
    if (_viewers > 0) unawaited(_refreshAddresses());
    unawaited(_round());
  }

  /// The app has come back to the front on a phone: what was open may have
  /// been closed by the system.
  void resumed() {
    if (_node != null && !state.busy) ref.invalidateSelf();
  }

  /// Now, with one device or all.
  Future<void> syncNow([String? id]) => _round(only: id, asked: true);

  void stopRun() => _cancel?.cancel();

  Future<void> _round({String? only, bool asked = false}) async {
    final node = _node;
    final session = _session;
    if (node == null || node.peers.isEmpty) return;
    if (_running) {
      if (asked || _changed) _again = true;
      return;
    }
    // A take that is being recorded needs the disk for itself.
    if (!asked && ref.read(transportProvider).recording) return;
    _running = true;
    final changed = _changed;
    _changed = false;
    try {
      for (final peer in [...node.peers.values]) {
        if (!_is(session)) return;
        if (only != null && peer.id != only || !node.peers.containsKey(peer.id)) continue;
        if (!asked && !_due(peer, changed)) continue;
        await _with(session, node, peer.id, asked);
      }
    } finally {
      _running = false;
      if (_is(session) && _again) {
        _again = false;
        _wake(const Duration(seconds: 1), changed: true);
      }
    }
  }

  bool _due(SyncPeer peer, bool changed) {
    final last = _tried[peer.id];
    final error = _deviceOf(peer.id)?.error;
    // It does not know this device any more, or speaks another version:
    // trying again does not help.
    if (error == SyncErrorKind.unpaired || error == SyncErrorKind.version) return false;
    if (last == null) return true;
    final since = DateTime.now().difference(last);
    if (_isNear(peer.id)) return changed || since > const Duration(minutes: 2);
    return since > const Duration(minutes: 1);
  }

  Future<void> _with(int session, SyncNode node, String id, bool asked) async {
    final peer = node.peers[id];
    if (peer == null) return;
    _tried[id] = DateTime.now();
    final cancel = _cancel = SyncCancel();
    final before = _deviceOf(id)?.error;
    // One that is looked for in the background shows nothing until it is
    // found.
    var shown = asked;
    var awake = false;
    void show(SyncProgress x) => _set(id, (d) => SyncDeviceState(d.peer, near: d.near, progress: x, result: d.result));
    if (asked) show(const SyncProgress(SyncPhase.connecting));
    SyncResult? done;
    SyncErrorKind? error;
    final phone = ref.read(phoneLinkProvider);
    try {
      done = await runSync(
        node,
        peer,
        cancel: cancel,
        onProgress: (x) {
          if (!_is(session)) return;
          if (x.phase == SyncPhase.copying && !awake) {
            awake = true;
            unawaited(phone.stayAwake(true));
          }
          shown = shown || x.phase != SyncPhase.connecting;
          if (shown) show(x);
        },
        onHere: (path) => _arrived(session, [path]),
        onHost: (host) {
          final now = node.peers[id];
          if (!_is(session) || now == null) return;
          _seen[id] = DateTime.now();
          node.peers[id] = now.seenAt(host, now.port);
        },
      );
    } on SyncException catch (e) {
      error = e.kind;
    } on Object catch (e, stack) {
      error = SyncErrorKind.failed;
      if (_is(session)) ref.read(errorLogProvider).write(e, stack, doing: 'sync');
    }
    if (awake) unawaited(phone.stayAwake(false));
    if (!_is(session)) return;
    if (_cancel == cancel) _cancel = null;
    if (error == SyncErrorKind.stopped) error = null;
    if (error == SyncErrorKind.unreachable) {
      _seen.remove(id);
      // That it is not there is no error, unless somebody asked.
      if (!asked) error = before;
    }
    if (error == SyncErrorKind.busy) {
      // Both had the idea at once. The other one does it.
      _wake(Duration(seconds: 6 + Random().nextInt(5)), changed: true);
      if (!asked) error = null;
    }
    final now = node.peers[id];
    if (done != null && done.complete && now != null) node.peers[id] = now.copyWith(synced: DateTime.now());
    _set(
      id,
      (d) => SyncDeviceState(node.peers[id] ?? d.peer, near: _isNear(id), error: error, result: done ?? d.result),
    );
    if (done == null) return;
    _savePeers();
    _arrived(session, [...done.received, ...done.moved, ...done.removed]);
    if (done.changed) _news.add(SyncDone(peer.device.name, done.received.length, done.sent.length));
  }

  // ---- What arrives -------------------------------------------------------------

  /// The open project is not replaced under the user's hands.
  bool _isHeld(String file) {
    if (!ref.mounted) return false;
    final open = ref.read(documentProvider);
    if (open.path == null || !p.equals(open.path!, file)) return false;
    if (_released != null && p.equals(_released!, file)) return false;
    if (ref.read(libraryViewProvider) && !open.dirty && !open.busy) return false;
    if (state.newer == null) state = state.copyWith(newer: () => file);
    return true;
  }

  final _pending = <String>{};
  Timer? _tell;

  void _arrived(int session, List<String> paths) {
    if (!_is(session) || paths.isEmpty) return;
    _pending.addAll(paths);
    // Many files arrive one after the other.
    _tell?.cancel();
    _tell = Timer(const Duration(milliseconds: 400), () => unawaited(_take(session)));
  }

  Future<void> _take(int session) async {
    if (!_is(session) || _pending.isEmpty) return;
    final paths = {..._pending};
    _pending.clear();
    state = state.copyWith(changes: state.changes + 1);
    if (paths.any((x) => SyncFolder.of(x) == SyncFolder.templates)) ref.read(userTemplatesProvider.notifier).refresh();
    unawaited(ref.read(browserViewProvider.notifier).refresh());
    final open = ref.read(documentProvider);
    final file = open.path;
    final own = file == null ? null : ref.read(syncStoreProvider).pathOf(file);
    if (file == null || own == null || open.busy || !paths.any((x) => syncKey(x) == syncKey(own))) return;
    if (open.dirty && _released == null || !fs.file(file).existsSync()) return;
    try {
      await ref.read(documentProvider.notifier).open(file);
    } on Object catch (e) {
      if (ref.mounted) ref.read(errorLogProvider).write(e, null, doing: 'sync open');
    }
  }

  /// Loads the newer version of the open project. Unsaved changes are lost:
  /// ask before.
  Future<void> loadNewer() async {
    final file = state.newer;
    if (file == null) return;
    _released = file;
    try {
      for (var i = 0; i < 50 && _running; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await syncNow();
      _tell?.cancel();
      await _take(_session);
    } finally {
      _released = null;
      if (ref.mounted) state = state.copyWith(newer: () => null);
    }
  }

  // ---- The page for phones without the app ----------------------------------------

  /// Opens the page. Throws [SocketException] when nothing can listen.
  Future<void> openWeb(WebShareTexts texts) async {
    if (_web != null) return;
    final session = _session;
    final listen = ref.read(syncListenProvider);
    final web = await WebShare.start(
      store: ref.read(syncStoreProvider),
      texts: texts,
      dark: _css(Mm6Colors.dark),
      light: _css(Mm6Colors.light),
      port: listen.webPort,
      address: listen.address,
      onArrived: (path) {
        if (!_is(session)) return;
        _news.add(SyncUpload(p.url.basename(path)));
        _arrived(session, [path]);
        _wake(_afterChange, changed: true);
      },
    );
    if (!_is(session)) return unawaited(web.close());
    _web = web;
    await _refreshAddresses();
    if (_is(session)) state = state.copyWith(web: [for (final a in state.addresses) web.linkAt(a)]);
  }

  bool get webIsOpen => _web != null;

  Future<void> closeWeb() async {
    final web = _web;
    _web = null;
    state = state.copyWith(web: const []);
    await web?.close();
  }

  static WebShareColors _css(Mm6Colors c) {
    String hex(Color x) => '#${(x.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    return {
      'bg': hex(c.bg),
      'surface': hex(c.surface2),
      'line': hex(c.hairline),
      'text': hex(c.text1),
      'dim': hex(c.text2),
      'accent': hex(c.accent),
      'accent-text': hex(c.accentText),
      'on': hex(c.onAccent),
    };
  }

  // ---- Files --------------------------------------------------------------------

  /// The app itself has changed files in the folders.
  void filesChanged() {
    state = state.copyWith(changes: state.changes + 1);
    unawaited(ref.read(browserViewProvider.notifier).refresh());
    _wake(const Duration(seconds: 3), changed: true);
  }

  /// Copies [files] into the folder for anything. Returns how many.
  Future<int> addFiles(List<String> files) async => (await _copyIn(files, SyncFolder.shared)).length;

  /// Copies projects that lie elsewhere into the projects; from then on the
  /// copies are the ones in "Open recent".
  Future<int> bringProjects(List<String> files) async {
    final copies = await _copyIn(files, SyncFolder.projects);
    final recent = ref.read(recentProjectsProvider.notifier);
    for (final MapEntry(:key, :value) in copies.entries.toList().reversed) {
      recent
        ..remove(key)
        ..add(value);
    }
    return copies.length;
  }

  Future<Map<String, String>> _copyIn(List<String> files, SyncFolder folder) async {
    final store = ref.read(syncStoreProvider);
    final out = <String, String>{};
    for (final f in {...files}) {
      var path = '${folder.wire}/${p.basename(f)}';
      if (!isSafeSyncPath(path) || !fs.file(f).existsSync()) continue;
      if (store.has(path)) path = besidePath(path, '', store.has);
      final target = store.fileOf(path);
      if (target == null) continue;
      try {
        await fs.directory(p.dirname(target)).create(recursive: true);
        final part = await fs.file(f).copy('$target.mm6part');
        await part.rename(target);
        out[f] = target;
      } on FileSystemException catch (e) {
        ref.read(errorLogProvider).write(e, null, doing: 'sync add');
      }
    }
    if (out.isNotEmpty && ref.mounted) filesChanged();
    return out;
  }
}

/// Whether the phone shows its library and not the studio: then a project
/// nobody has changed may be replaced by its newer version.
final libraryViewProvider = NotifierProvider<LibraryView, bool>(LibraryView.new);

class LibraryView extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool on) => state = on;
}

/// Projects used lately that lie outside the folder that is synced.
final projectsElsewhereProvider = Provider<List<String>>((ref) {
  final root = ref.watch(syncRootsProvider)[SyncFolder.projects];
  if (root == null) return const [];
  return [
    for (final f in ref.watch(recentProjectsProvider))
      if (!p.isWithin(root, f) && fs.file(f).existsSync()) f,
  ];
});
