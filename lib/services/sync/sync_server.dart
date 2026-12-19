import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;
import 'dart:typed_data';

import '../../core/fs.dart';
import 'sync_files.dart';
import 'sync_identity.dart';
import 'sync_node.dart';
import 'sync_pairing.dart';
import 'sync_store.dart';

/// The version of what the devices say to each other. A higher one does not
/// understand this one any more.
const int syncProtocol = 1;

/// Answers the other devices: HTTPS with the certificate of this device, on
/// the local network.
///
/// Whoever was not paired only learns the name of the device, and can ask to
/// be paired while [isOpen]. Paths are checked before anything is done with
/// them, and only files in the folders that take part can be reached.
class SyncServer {
  SyncServer._(
    this._http,
    this.node,
    this.onPaired,
    this.onAsked,
    this.isOpen,
    this.onChange,
    this.onGone,
    this.onSeen,
  );

  final HttpServer _http;
  final SyncNode node;

  /// A device was paired; it is in [SyncNode.peers] when this is called.
  final void Function(SyncPeer peer) onPaired;

  /// A device wants to be paired: shows [number], and completes with what
  /// the user says. [withdrawn] completes when the other side gives up.
  final Future<bool> Function(SyncDevice device, String number, Future<void> withdrawn) onAsked;

  /// Whether strangers may ask to be paired now.
  final bool Function() isOpen;

  /// Another device has put a file here, or taken one away.
  final void Function(SyncPeer peer, String path) onChange;

  /// The other device does not want to be paired any more.
  final void Function(SyncPeer peer) onGone;

  /// A paired device has called from this address.
  final void Function(SyncPeer peer, String host) onSeen;

  static const maxJson = 16 * 1024 * 1024;

  /// Without a sign of life, a device has gone in the middle of its work.
  static const patience = Duration(seconds: 60);

  final _visits = <String, DateTime>{};
  final _scans = <String, _Scan>{};
  final _offers = <(String peer, String hash), int>{};
  String? _token;
  _Asking? _asking;

  /// Starts on [port], or on any free one when that is taken.
  static Future<SyncServer> start({
    required SyncNode node,
    required int port,
    Object? address,
    required void Function(SyncPeer peer) onPaired,
    required Future<bool> Function(SyncDevice device, String number, Future<void> withdrawn) onAsked,
    required bool Function() isOpen,
    void Function(SyncPeer peer, String path)? onChange,
    void Function(SyncPeer peer)? onGone,
    void Function(SyncPeer peer, String host)? onSeen,
  }) async {
    final where = address ?? InternetAddress.anyIPv4;
    final context = node.identity.context;
    HttpServer http;
    try {
      http = await HttpServer.bindSecure(where, port, context);
    } on SocketException {
      if (port == 0) rethrow;
      http = await HttpServer.bindSecure(where, 0, context);
    }
    http
      ..serverHeader = null
      ..idleTimeout = const Duration(seconds: 30);
    final server = SyncServer._(
      http,
      node,
      onPaired,
      onAsked,
      isOpen,
      onChange ?? (_, _) {},
      onGone ?? (_) {},
      onSeen ?? (_, _) {},
    );
    http.listen((r) => unawaited(server._serve(r)), onError: (Object _) {});
    return server;
  }

  int get port => _http.port;

  /// Whether [peer] is at work here.
  bool isVisiting(String peer) {
    final last = _visits[peer];
    return last != null && DateTime.now().difference(last) < patience;
  }

  bool get hasVisitor => _visits.keys.any(isVisiting);

  /// A secret for the QR code. It is good for one device, and the one
  /// before it is not good any more.
  String newToken() => _token = randomToken(16);

  void dropToken() => _token = null;

  Future<void> close() {
    _asking?.withdraw();
    return _http.close(force: true);
  }

  // ---- HTTP -------------------------------------------------------------------

  Future<void> _serve(HttpRequest r) async {
    try {
      await _route(r);
    } on _Refusal catch (e) {
      await _quietly(() => _json(r.response, {'error': e.why}, e.status));
    } on SyncStoreException catch (e) {
      final status = switch (e.error) {
        SyncStoreError.held => HttpStatus.locked,
        SyncStoreError.changed => HttpStatus.conflict,
        SyncStoreError.damaged => HttpStatus.unprocessableEntity,
        SyncStoreError.failed => HttpStatus.insufficientStorage,
      };
      await _quietly(() => _json(r.response, {'error': e.error.name, 'detail': e.detail}, status));
    } on Object catch (e) {
      // It went away in the middle, or sent what is no request. Should it
      // still be there, it must not take silence for a yes.
      await _quietly(() => _json(r.response, {'error': 'failed', 'detail': '${e.runtimeType}'}, 500));
    }
  }

  Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } on Object {
      // Nobody is there to hear it.
    }
  }

  Future<void> _json(HttpResponse out, Object body, [int status = HttpStatus.ok]) async {
    final bytes = utf8.encode(jsonEncode(body));
    out
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..contentLength = bytes.length
      ..add(bytes);
    // What the other side still sends will not be read.
    if (status == HttpStatus.requestEntityTooLarge) out.persistentConnection = false;
    await out.close();
  }

  Future<Map<String, Object?>> _body(HttpRequest r, [int limit = maxJson]) async {
    if (r.contentLength > limit) throw const _Refusal(HttpStatus.requestEntityTooLarge, 'large');
    final all = BytesBuilder(copy: false);
    await for (final piece in r.timeout(const Duration(seconds: 30))) {
      all.add(piece);
      if (all.length > limit) throw const _Refusal(HttpStatus.requestEntityTooLarge, 'large');
    }
    try {
      return (jsonDecode(utf8.decode(all.takeBytes())) as Map).cast<String, Object?>();
    } on Object {
      throw const _Refusal(HttpStatus.badRequest, 'json');
    }
  }

  Future<void> _route(HttpRequest r) async {
    final out = r.response;
    // Web pages have no business here.
    if (r.headers.value('origin') != null) throw const _Refusal(HttpStatus.forbidden, 'origin');
    switch ((r.method, r.uri.path)) {
      case ('GET', '/v1/hello'):
        return _json(out, {'app': 'music-maker-6', 'protocol': syncProtocol, 'device': node.self.toJson()});
      case ('POST', '/v1/pair/link'):
        return _pairByLink(r);
      case ('POST', '/v1/pair/ask'):
        return _pairAsk(r);
      case ('POST', '/v1/pair/confirm'):
        return _pairConfirm(r);
      case ('POST', '/v1/pair/cancel'):
        final j = await _body(r, 4096);
        if (_asking case final a? when a.id == j['request']) a.withdraw();
        return _json(out, const {});
    }

    final peer = _peerOf(r);
    if (peer == null) throw const _Refusal(HttpStatus.unauthorized, 'unknown');
    if (r.connectionInfo?.remoteAddress.address case final host?) onSeen(peer, host);
    if (_visits.containsKey(peer.id)) _visits[peer.id] = DateTime.now();

    switch ((r.method, r.uri.path)) {
      case ('POST', '/v1/begin'):
        await _begin(peer);
        return _json(out, const {});
      case ('POST', '/v1/end'):
        _visits.remove(peer.id);
        await node.store.flush();
        return _json(out, const {});
      case ('GET', '/v1/index'):
        return _index(r, peer);
      case ('GET', '/v1/file'):
        return _send(r);
      case ('POST', '/v1/offer'):
        final j = await _body(r);
        final (file, replaces) = _fileOf(j);
        await node.store.check(file, replaces: replaces);
        if (await node.store.acceptFromOwn(file, replaces: replaces, by: peer.id)) {
          await _done(peer, file);
          return _json(out, const {'done': true});
        }
        final part = node.store.staged(file.hash, peer.id);
        var have = await part.exists() ? await part.length() : 0;
        if (have > file.size) {
          await part.delete();
          have = 0;
        }
        _offers[(peer.id, file.hash)] = file.size;
        return _json(out, {'have': have});
      case ('PUT', '/v1/content'):
        return _receive(r, peer);
      case ('POST', '/v1/accept'):
        final (file, replaces) = _fileOf(await _body(r));
        // The disk is at work while the other side waits: for long files,
        // longer than it would wait for an answer.
        _offers.remove((peer.id, file.hash));
        await node.store.accept(file, replaces: replaces, by: peer.id);
        await _done(peer, file);
        return _json(out, const {});
      case ('POST', '/v1/move'):
        final j = await _body(r);
        final path = _path(j['path']);
        final to = _path(j['to']);
        final hash = _hash(j['hash']);
        await node.store.move(path, to, hash);
        await node.memory.agree(peer.id, {syncKey(path): null, syncKey(to): hash});
        onChange(peer, to);
        return _json(out, const {});
      case ('POST', '/v1/remove'):
        final j = await _body(r);
        if (!node.removes) throw const _Refusal(HttpStatus.forbidden, 'keeps');
        final path = _path(j['path']);
        await node.store.remove(path, _hash(j['hash']));
        await node.memory.agree(peer.id, {syncKey(path): null});
        onChange(peer, path);
        return _json(out, const {});
      case ('POST', '/v1/agreed'):
        final j = await _body(r);
        await node.memory.agree(peer.id, {
          for (final MapEntry(:key, :value) in j.entries)
            if (value == null || value is String && isHash(value)) key: value as String?,
        });
        return _json(out, const {});
      case ('POST', '/v1/unpair'):
        node.peers.remove(peer.id);
        onGone(peer);
        return _json(out, const {});
    }
    throw const _Refusal(HttpStatus.notFound, 'route');
  }

  SyncPeer? _peerOf(HttpRequest r) {
    final m = RegExp(r'^Mm6 (\S+) (\S+)$').firstMatch(r.headers.value(HttpHeaders.authorizationHeader) ?? '');
    final peer = m == null ? null : node.peers[m[1]];
    return peer != null && sameSecret(peer.secret, m![2]!) ? peer : null;
  }

  Future<void> _begin(SyncPeer peer) async {
    // Both may have had the idea at the same moment: the one with the lower
    // id does it, unless the other has started.
    final mine = node.workingWith == peer.id && (node.workStarted || node.self.id.compareTo(peer.id) < 0);
    if (mine) throw const _Refusal(HttpStatus.conflict, 'busy');
    _visits[peer.id] = DateTime.now();
    _scans.remove(peer.id);
  }

  // ---- Files ------------------------------------------------------------------

  String _path(Object? p) {
    if (p is String && isSafeSyncPath(p) && node.folders.contains(SyncFolder.of(p))) return p;
    throw const _Refusal(HttpStatus.forbidden, 'path');
  }

  String _hash(Object? h) => h is String && isHash(h) ? h : throw const _Refusal(HttpStatus.badRequest, 'hash');

  (SyncFile, String?) _fileOf(Map<String, Object?> j) {
    final file = SyncFile.fromJson(j['file']);
    if (file == null) throw const _Refusal(HttpStatus.badRequest, 'file');
    _path(file.path);
    final replaces = j['replaces'];
    return (file, replaces == null ? null : _hash(replaces));
  }

  Future<void> _done(SyncPeer peer, SyncFile file) async {
    await node.memory.agree(peer.id, {file.key: file.hash});
    onChange(peer, file.path);
  }

  /// All files here. The first time they have to be read, which can take
  /// minutes: until then the answer is how far that is.
  Future<void> _index(HttpRequest r, SyncPeer peer) async {
    final scan = _scans[peer.id] ??= _Scan(node.store);
    final index = await Future.any<SyncIndex?>([
      scan.result,
      Future<SyncIndex?>.delayed(const Duration(milliseconds: 700), () => null),
    ]);
    if (index == null) {
      return _json(r.response, {'done': scan.done, 'total': scan.total}, HttpStatus.accepted);
    }
    _scans.remove(peer.id);
    await _json(r.response, {
      'index': index.only(node.folders).toJson(),
      'folders': [for (final f in node.folders) f.wire],
      'removes': node.removes,
    });
  }

  Future<void> _send(HttpRequest r) async {
    final q = r.uri.queryParameters;
    final path = _path(q['path']);
    final hash = _hash(q['hash']);
    final from = int.tryParse(q['from'] ?? '') ?? 0;
    final file = fs.file(node.store.fileOf(path) ?? '');
    final length = await file.exists() ? await file.length() : -1;
    if (length < 0 || !node.store.knows(path, hash, length) || from < 0 || from > length) {
      throw const _Refusal(HttpStatus.conflict, 'changed');
    }
    r.response
      ..headers.contentType = ContentType.binary
      ..contentLength = length - from;
    // The other side checks the content, should it change on the way.
    await r.response.addStream(file.openRead(from, length));
    await r.response.close();
  }

  Future<void> _receive(HttpRequest r, SyncPeer peer) async {
    final q = r.uri.queryParameters;
    final hash = _hash(q['hash']);
    final size = _offers[(peer.id, hash)];
    final from = int.tryParse(q['from'] ?? '') ?? -1;
    final part = node.store.staged(hash, peer.id);
    final have = await part.exists() ? await part.length() : 0;
    if (size == null || from != have || r.contentLength < 0 || have + r.contentLength > size) {
      throw const _Refusal(HttpStatus.conflict, 'changed');
    }
    final PieceWriter f;
    try {
      await part.parent.create(recursive: true);
      f = PieceWriter(await part.open(mode: FileMode.append));
    } on FileSystemException catch (e) {
      throw SyncStoreException(SyncStoreError.failed, e.osError?.message ?? e.message);
    }
    try {
      try {
        await for (final piece in r.timeout(patience)) {
          _visits[peer.id] = DateTime.now();
          await f.add(piece);
        }
      } finally {
        await f.close();
      }
    } on FileSystemException catch (e) {
      throw SyncStoreException(SyncStoreError.failed, e.osError?.message ?? e.message);
    }
    await _json(r.response, const {});
  }

  // ---- Pairing ----------------------------------------------------------------

  SyncPeer _admit(HttpRequest r, SyncDevice device, Object? secret, Object? port) {
    if (secret is! String || secret.length < 40 || secret.length > 100 || secret.contains(' ')) {
      throw const _Refusal(HttpStatus.badRequest, 'secret');
    }
    final peer = SyncPeer(
      device: device,
      secret: secret,
      hosts: [?r.connectionInfo?.remoteAddress.address],
      port: port is int && port > 0 && port < 65536 ? port : 0,
    );
    node.peers[device.id] = peer;
    onPaired(peer);
    return peer;
  }

  SyncDevice _stranger(Object? j) {
    final device = SyncDevice.fromJson(j);
    if (device == null || device.id == node.self.id) throw const _Refusal(HttpStatus.badRequest, 'device');
    return device;
  }

  /// With the secret from the QR code: whoever has it was shown it.
  Future<void> _pairByLink(HttpRequest r) async {
    final j = await _body(r, 4096);
    final device = _stranger(j['device']);
    final token = _token;
    final given = j['token'];
    if (token == null || given is! String || !sameSecret(token, given)) {
      throw const _Refusal(HttpStatus.forbidden, 'token');
    }
    _token = null;
    _admit(r, device, j['secret'], j['port']);
    await _json(r.response, {'device': node.self.toJson()});
  }

  /// Without one: see [pairingNumber]. One device at a time may ask.
  Future<void> _pairAsk(HttpRequest r) async {
    final j = await _body(r, 4096);
    if (!isOpen()) throw const _Refusal(HttpStatus.forbidden, 'closed');
    if (_asking case final a? when !a.over) throw const _Refusal(HttpStatus.conflict, 'busy');
    final commitment = j['commitment'];
    if (commitment is! String || !isHash(commitment)) throw const _Refusal(HttpStatus.badRequest, 'commitment');
    final a = _asking = _Asking(_stranger(j['device']), commitment);
    await _json(r.response, {'request': a.id, 'nonce': a.nonce});
  }

  /// The other side shows its nonce. Both screens show the number now; the
  /// answer waits for the user here. The secret comes in a second call, when
  /// the user there has agreed too.
  Future<void> _pairConfirm(HttpRequest r) async {
    final j = await _body(r, 4096);
    final a = _asking;
    if (a == null || a.over || a.id != j['request']) throw const _Refusal(HttpStatus.gone, 'over');
    if (j['nonce'] case final String nonce when a.answer == null) {
      if (pairingCommitment(a.device, nonce) != a.commitment) {
        a.withdraw();
        throw const _Refusal(HttpStatus.forbidden, 'commitment');
      }
      final number = pairingNumber(asking: a.device, asked: node.self, nonceA: nonce, nonceB: a.nonce);
      a.answer = onAsked(a.device, number, a.withdrawn).then((yes) {
        if (!yes) a.withdraw();
        return yes;
      });
      return _json(r.response, const {});
    }
    final answer = a.answer;
    if (answer == null || j['secret'] == null) throw const _Refusal(HttpStatus.badRequest, 'order');
    final yes = await Future.any([answer, a.withdrawn.then((_) => false)]);
    if (!yes || a.over) {
      a.withdraw();
      throw const _Refusal(HttpStatus.forbidden, 'refused');
    }
    a.finish();
    _admit(r, a.device, j['secret'], j['port']);
    await _json(r.response, {'device': node.self.toJson()});
  }
}

class _Refusal implements Exception {
  const _Refusal(this.status, this.why);
  final int status;
  final String why;
}

class _Asking {
  _Asking(this.device, this.commitment) {
    _limit;
  }
  final SyncDevice device;
  final String commitment;
  final String id = randomToken(12);
  final String nonce = randomToken(16);
  Future<bool>? answer;
  bool over = false;
  final _withdrawn = Completer<void>();
  late final Timer _limit = Timer(const Duration(minutes: 2), withdraw);
  Future<void> get withdrawn => _withdrawn.future;

  void finish() {
    over = true;
    _limit.cancel();
  }

  void withdraw() {
    if (over) return;
    finish();
    _withdrawn.complete();
  }
}

class _Scan {
  _Scan(SyncStore store) {
    result = store.scan(
      onProgress: (d, t) {
        done = d;
        total = t;
      },
    );
  }

  late final Future<SyncIndex> result;
  int done = 0;
  int total = 0;
}
