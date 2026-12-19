import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;

import '../../core/fs.dart';
import 'sync_files.dart';
import 'sync_identity.dart';
import 'sync_node.dart';
import 'sync_pairing.dart';
import 'sync_server.dart' show syncProtocol;
import 'sync_store.dart' show PieceWriter;

enum SyncErrorKind {
  /// Nobody answers: another network, switched off, or a firewall.
  unreachable,

  /// It answers, but it is another device than the one that was paired.
  stranger,

  /// It does not know this device (any more).
  unpaired,

  /// It is at work with this device already.
  busy,

  /// One of the two apps is too old.
  version,

  /// The other user said no, or the code had been used.
  refused,

  /// The other device takes no questions now: its page is not open.
  closed,
  stopped,
  failed,
}

class SyncException implements Exception {
  const SyncException(this.kind, [this.detail = '']);
  final SyncErrorKind kind;
  final String detail;

  @override
  String toString() => 'SyncException(${kind.name}${detail.isEmpty ? '' : ': $detail'})';
}

/// The other side could not do one thing with one file; the rest goes on.
class SyncStepException implements Exception {
  const SyncStepException(this.why, [this.detail = '']);

  /// `held`, `changed`, `damaged`, `failed`, `keeps` or `path`.
  final String why;
  final String detail;

  @override
  String toString() => 'SyncStepException($why${detail.isEmpty ? '' : ': $detail'})';
}

/// Ends what is being done. One for each run.
class SyncCancel {
  final _done = Completer<void>();
  bool get cancelled => _done.isCompleted;
  Future<void> get whenCancelled => _done.future;
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }

  void check() {
    if (cancelled) throw const SyncException(SyncErrorKind.stopped);
  }
}

/// Talks to the [SyncServer] of one other device. It only accepts the
/// certificate with the [fingerprint] it was told.
class SyncClient {
  SyncClient._(this._http, this._base, this.device, this.host, this._auth);

  final HttpClient _http;
  final Uri _base;

  /// What the other device says about itself.
  final SyncDevice device;

  /// The address that worked.
  final String host;
  final String? _auth;

  static const _quick = Duration(seconds: 4);

  /// Finds [device] at one of [hosts] (all are tried at once) and connects.
  /// Without a [fingerprint] whoever answers is taken, for pairing only.
  static Future<SyncClient> connect({
    required List<String> hosts,
    required int port,
    String? fingerprint,
    String? auth,
    Duration patience = _quick,
  }) async {
    if (hosts.isEmpty || port <= 0) throw const SyncException(SyncErrorKind.unreachable);
    final found = Completer<SyncClient>();
    final errors = <SyncException>[];
    for (final host in hosts) {
      unawaited(
        _try(host, port, fingerprint, auth, patience).then(
          (c) => found.isCompleted ? c.close() : found.complete(c),
          onError: (Object e) {
            errors.add(e is SyncException ? e : SyncException(SyncErrorKind.unreachable, '$e'));
            if (errors.length == hosts.length && !found.isCompleted) {
              // Somebody who answers says more than silence.
              found.completeError(
                errors.firstWhere((e) => e.kind != SyncErrorKind.unreachable, orElse: () => errors.first),
              );
            }
          },
        ),
      );
    }
    return found.future;
  }

  static Future<SyncClient> _try(String host, int port, String? print, String? auth, Duration patience) async {
    var expected = print;
    var stranger = false;
    final http = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = patience
      ..idleTimeout = const Duration(seconds: 20)
      ..findProxy = ((_) => 'DIRECT')
      // No root is trusted, so every certificate comes here. The first one
      // of a device that is not known yet has to stay the same.
      ..badCertificateCallback = (cert, _, _) {
        final seen = fingerprintOf(cert.der);
        expected ??= seen;
        if (!sameSecret(seen, expected!)) {
          stranger = true;
          return false;
        }
        return true;
      };
    try {
      final base = Uri(scheme: 'https', host: host, port: port);
      final r = await http.getUrl(base.resolve('/v1/hello')).timeout(patience);
      final answer = await r.close().timeout(patience);
      final text = await utf8.decodeStream(answer).timeout(patience);
      final j = jsonDecode(text);
      final device = j is Map && j['app'] == 'music-maker-6' ? SyncDevice.fromJson(j['device']) : null;
      if (device == null || device.fingerprint != expected) throw const SyncException(SyncErrorKind.stranger);
      if ((j as Map)['protocol'] != syncProtocol) throw const SyncException(SyncErrorKind.version);
      return SyncClient._(http, base, device, host, auth);
    } on SyncException {
      http.close(force: true);
      rethrow;
    } on Object catch (e) {
      http.close(force: true);
      throw SyncException(stranger ? SyncErrorKind.stranger : SyncErrorKind.unreachable, '$e');
    }
  }

  /// Connects to a paired device.
  static Future<SyncClient> toPeer(SyncNode node, SyncPeer peer, {Duration patience = _quick}) => connect(
    hosts: peer.hosts,
    port: peer.port,
    fingerprint: peer.device.fingerprint,
    auth: 'Mm6 ${node.self.id} ${peer.secret}',
    patience: patience,
  );

  void close() => _http.close(force: true);

  Future<Map<String, Object?>> _call(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    Duration patience = const Duration(seconds: 30),
    SyncCancel? cancel,
  }) async {
    final uri = _base.replace(path: path, queryParameters: query);
    final j = await _guard(cancel, patience, () async {
      final r = await _http.openUrl(method, uri);
      _sign(r);
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        r
          ..headers.contentType = ContentType.json
          ..contentLength = bytes.length
          ..add(bytes);
      }
      final answer = await r.close();
      return _read(answer);
    });
    return j;
  }

  void _sign(HttpClientRequest r) {
    if (_auth case final auth?) r.headers.set(HttpHeaders.authorizationHeader, auth);
  }

  static Future<Map<String, Object?>> _read(HttpClientResponse answer) async {
    final text = await utf8.decodeStream(answer);
    Map<String, Object?> j;
    try {
      j = (jsonDecode(text) as Map).cast();
    } on Object {
      // Silence is not a yes.
      if (answer.statusCode == HttpStatus.ok) throw const SyncException(SyncErrorKind.failed, 'no answer');
      j = const {};
    }
    if (answer.statusCode == HttpStatus.ok) return j;
    if (answer.statusCode == HttpStatus.accepted) return {...j, 'wait': true};
    _refused(answer.statusCode, '${j['error'] ?? ''}', '${j['detail'] ?? ''}');
  }

  static Never _refused(int status, String why, String detail) => throw switch (why) {
    'unknown' => const SyncException(SyncErrorKind.unpaired),
    'busy' => const SyncException(SyncErrorKind.busy),
    'closed' => const SyncException(SyncErrorKind.closed),
    'token' || 'refused' || 'over' || 'commitment' => const SyncException(SyncErrorKind.refused),
    'held' || 'changed' || 'damaged' || 'failed' || 'keeps' || 'path' => SyncStepException(why, detail),
    _ => SyncException(SyncErrorKind.failed, '$status $why'),
  };

  /// Runs [work], for as long as [patience], until [cancel].
  static Future<T> _guard<T>(SyncCancel? cancel, Duration patience, Future<T> Function() work) async {
    cancel?.check();
    final running = work();
    // It may still fail when nobody waits for it any more.
    running.ignore();
    try {
      return await Future.any([
        running.timeout(patience),
        if (cancel != null) cancel.whenCancelled.then((_) => throw const SyncException(SyncErrorKind.stopped)),
      ]);
    } on SyncException {
      rethrow;
    } on SyncStepException {
      rethrow;
    } on Object catch (e) {
      throw SyncException(SyncErrorKind.unreachable, '$e');
    }
  }

  // ---- A run ------------------------------------------------------------------

  Future<void> begin(SyncCancel cancel) => _call('POST', '/v1/begin', body: const {}, cancel: cancel);

  Future<void> end() => _call('POST', '/v1/end', body: const {}, patience: _quick);

  /// Everything the other device has. The first time it has to read all of
  /// it: [onProgress] tells how far it is.
  Future<({SyncIndex index, Set<SyncFolder> folders, bool removes})> index(
    SyncCancel cancel, {
    void Function(int done, int total)? onProgress,
  }) async {
    while (true) {
      final j = await _call('GET', '/v1/index', cancel: cancel);
      if (j['wait'] != true) {
        return (
          index: SyncIndex.fromJson((j['index'] as Map? ?? const {}).cast()),
          folders: SyncFolder.parse(j['folders']),
          removes: j['removes'] == true,
        );
      }
      if (j case {'done': final int done, 'total': final int total}) onProgress?.call(done, total);
    }
  }

  /// Gets the content of [file] into [into], going on where an earlier try
  /// was interrupted.
  Future<void> fetch(SyncFile file, File into, SyncCancel cancel, void Function(int bytes) onBytes) async {
    await into.parent.create(recursive: true);
    var have = await into.exists() ? await into.length() : 0;
    if (have > file.size) {
      await into.delete();
      have = 0;
    }
    if (have > 0) onBytes(have);
    if (have == file.size && have > 0) return;
    final uri = _base.replace(
      path: '/v1/file',
      queryParameters: {'path': file.path, 'hash': file.hash, 'from': '$have'},
    );
    final answer = await _guard(cancel, const Duration(seconds: 30), () async {
      final r = await _http.getUrl(uri);
      _sign(r);
      return r.close();
    });
    if (answer.statusCode != HttpStatus.ok) await _guard(cancel, _quick, () => _read(answer));
    final out = PieceWriter(await into.open(mode: FileMode.append));
    try {
      try {
        await for (final piece in answer.timeout(const Duration(seconds: 30))) {
          cancel.check();
          if ((have += piece.length) > file.size) throw const SyncStepException('damaged');
          await out.add(piece);
          onBytes(piece.length);
        }
      } finally {
        await out.close();
      }
    } on SyncException {
      rethrow;
    } on SyncStepException {
      rethrow;
    } on FileSystemException catch (e) {
      throw SyncStepException('failed', e.osError?.message ?? e.message);
    } on Object catch (e) {
      throw SyncException(SyncErrorKind.unreachable, '$e');
    }
    if (have < file.size) throw const SyncException(SyncErrorKind.unreachable, 'incomplete');
  }

  /// Puts [from] on the other device as [file].
  Future<void> put(
    SyncFile file,
    File from, {
    String? replaces,
    required SyncCancel cancel,
    required void Function(int bytes) onBytes,
  }) async {
    final what = {'file': file.toJson(), 'replaces': ?replaces};
    const long = Duration(minutes: 10);
    final offer = await _call('POST', '/v1/offer', body: what, patience: long, cancel: cancel);
    if (offer['done'] == true) return onBytes(file.size);
    final have = offer['have'] is int ? offer['have']! as int : 0;
    if (have > 0) onBytes(have);
    if (have < file.size) {
      final uri = _base.replace(path: '/v1/content', queryParameters: {'hash': file.hash, 'from': '$have'});
      HttpClientRequest? request;
      try {
        final r = await _guard(cancel, const Duration(seconds: 30), () => _http.putUrl(uri));
        request = r;
        _sign(r);
        r
          ..headers.contentType = ContentType.binary
          ..contentLength = file.size - have;
        await _guard(cancel, const Duration(hours: 6), () async {
          await r.addStream(
            from.openRead(have, file.size).map((piece) {
              cancel.check();
              onBytes(piece.length);
              return piece;
            }),
          );
          return _read(await r.close().timeout(const Duration(seconds: 60)));
        });
      } on SyncException {
        request?.abort();
        // The file here became shorter while it was sent.
        if (await from.length() != file.size) throw const SyncStepException('changed');
        rethrow;
      }
    }
    await _call('POST', '/v1/accept', body: what, patience: long, cancel: cancel);
  }

  Future<void> move(String path, String to, String hash) =>
      _call('POST', '/v1/move', body: {'path': path, 'to': to, 'hash': hash}, patience: const Duration(minutes: 2));

  Future<void> remove(String path, String hash) =>
      _call('POST', '/v1/remove', body: {'path': path, 'hash': hash}, patience: const Duration(minutes: 2));

  Future<void> agree(Map<String, String?> agreed) => _call('POST', '/v1/agreed', body: agreed);

  Future<void> unpair() => _call('POST', '/v1/unpair', body: const {}, patience: _quick);
}

// ---- Pairing ------------------------------------------------------------------

/// Pairs [node] with the device whose QR code said [link]. [port] is where
/// this one listens.
Future<SyncPeer> pairByLink(SyncNode node, SyncLink link, {required int port}) async {
  final client = await SyncClient.connect(
    hosts: link.hosts,
    port: link.port,
    fingerprint: link.device.fingerprint,
    patience: const Duration(seconds: 8),
  );
  try {
    final secret = randomToken(32);
    await client._call(
      'POST',
      '/v1/pair/link',
      body: {'device': node.self.toJson(), 'token': link.token, 'secret': secret, 'port': port},
    );
    final hosts = [client.host, ...link.hosts.where((h) => h != client.host)];
    return node.peers[client.device.id] = SyncPeer(
      device: client.device,
      secret: secret,
      hosts: hosts,
      port: link.port,
    );
  } finally {
    client.close();
  }
}

/// Pairs [node] with whoever listens at one of [hosts], without a code:
/// [compare] shows a number that the other screen has to show too, and
/// completes with what the user says. [expected] is the certificate the
/// device has announced, if any.
Future<SyncPeer> pairByNumber(
  SyncNode node, {
  required List<String> hosts,
  required int port,
  required int ownPort,
  String? expected,
  required Future<bool> Function(SyncDevice device, String number) compare,
}) async {
  final client = await SyncClient.connect(
    hosts: hosts,
    port: port,
    fingerprint: expected,
    patience: const Duration(seconds: 8),
  );
  Object? request;
  var paired = false;
  try {
    if (client.device.id == node.self.id) throw const SyncException(SyncErrorKind.stranger);
    final nonce = randomToken(16);
    final asked = await client._call(
      'POST',
      '/v1/pair/ask',
      body: {'device': node.self.toJson(), 'commitment': pairingCommitment(node.self, nonce)},
    );
    request = asked['request'];
    final theirs = asked['nonce'];
    if (request is! String || theirs is! String) throw const SyncException(SyncErrorKind.failed, 'ask');
    await client._call('POST', '/v1/pair/confirm', body: {'request': request, 'nonce': nonce});
    final number = pairingNumber(asking: node.self, asked: client.device, nonceA: nonce, nonceB: theirs);
    if (!await compare(client.device, number)) throw const SyncException(SyncErrorKind.stopped);
    final secret = randomToken(32);
    // Waits for the user on the other side.
    await client._call(
      'POST',
      '/v1/pair/confirm',
      body: {'request': request, 'secret': secret, 'port': ownPort},
      patience: const Duration(minutes: 3),
    );
    paired = true;
    return node.peers[client.device.id] = SyncPeer(
      device: client.device,
      secret: secret,
      hosts: [client.host],
      port: port,
    );
  } finally {
    if (!paired && request != null) {
      try {
        await client._call('POST', '/v1/pair/cancel', body: {'request': request}, patience: SyncClient._quick);
      } on Object {
        // It gives up by itself after two minutes.
      }
    }
    client.close();
  }
}
