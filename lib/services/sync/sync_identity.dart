import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/export.dart';

/// Who this device is for the others: an id, and a certificate it made
/// itself. Devices that were paired know each other's certificate by its
/// [fingerprint], and talk to nobody else.
@immutable
class SyncIdentity {
  const SyncIdentity({required this.id, required this.certificate, required this.privateKey});

  final String id;

  /// PEM.
  final String certificate;
  final String privateKey;

  String get fingerprint => fingerprintOf(derOfPem(certificate));

  SecurityContext get context => SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(ascii.encode(certificate))
    ..usePrivateKeyBytes(ascii.encode(privateKey));

  /// A new one. It takes a moment, so it runs in an isolate (see
  /// [makeIdentity]).
  static SyncIdentity generate() {
    final random = FortunaRandom()..seed(KeyParameter(_bytes(32)));
    final curve = ECCurve_secp256r1();
    final pair = (ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(curve), random)))
        .generateKeyPair();
    final id = randomToken(12);
    final point = pair.publicKey.Q!.getEncoded(false);
    final secret = _fixed(pair.privateKey.d!, 32);
    return SyncIdentity(
      id: id,
      certificate: _pem('CERTIFICATE', _certificate(id, point, pair.privateKey, random)),
      // SEC 1, named curve.
      privateKey: _pem(
        'EC PRIVATE KEY',
        _seq([
          _int(BigInt.one),
          _tlv(0x04, secret),
          _tlv(0xA0, _p256),
          _tlv(0xA1, _tlv(0x03, [0, ...point])),
        ]),
      ),
    );
  }

  Map<String, String> toJson() => {'id': id, 'certificate': certificate, 'key': privateKey};

  static SyncIdentity? fromJson(Object? j) => switch (j) {
    {'id': final String id, 'certificate': final String cert, 'key': final String key} when isDeviceId(id) =>
      SyncIdentity(id: id, certificate: cert, privateKey: key),
    _ => null,
  };
}

Future<SyncIdentity> makeIdentity() => compute((_) => SyncIdentity.generate(), null);

/// SHA-256 of a certificate (DER), in base64url without padding.
String fingerprintOf(List<int> der) => _url(sha256.convert(der).bytes);

Uint8List derOfPem(String pem) =>
    base64Decode(pem.split('\n').where((l) => !l.startsWith('-----')).map((l) => l.trim()).join());

final _random = Random.secure();

Uint8List _bytes(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) _random.nextInt(256)]);

/// [bytes] random bytes as text that fits in an address.
String randomToken(int bytes) => _url(_bytes(bytes));

String _url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

final _idForm = RegExp(r'^[A-Za-z0-9_-]{16}$');
bool isDeviceId(String s) => _idForm.hasMatch(s);

final _printForm = RegExp(r'^[A-Za-z0-9_-]{43}$');
bool isFingerprint(String s) => _printForm.hasMatch(s);

/// Compares all of it whatever comes, so the time it takes tells nothing.
bool sameSecret(String a, String b) {
  final x = utf8.encode(a);
  final y = utf8.encode(b);
  var wrong = x.length ^ y.length;
  for (var i = 0; i < x.length; i++) {
    wrong |= x[i] ^ (i < y.length ? y[i] : 0);
  }
  return wrong == 0;
}

// ---- X.509 ----------------------------------------------------------------
//
// The smallest certificate TLS takes: version 3, one name, P-256, signed by
// itself. Nobody reads it but us, and we only look at its fingerprint.

Uint8List _certificate(String name, List<int> point, ECPrivateKey key, SecureRandom random) {
  final who = _seq([
    _tlv(
      0x31,
      _seq([
        _oid(const [0x55, 0x04, 0x03]),
        _tlv(0x0C, utf8.encode('mm6-$name')),
      ]),
    ),
  ]);
  final algorithm = _seq([
    _oid(const [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02]),
  ]); // ecdsa-with-SHA256
  final body = _seq([
    _tlv(0xA0, _int(BigInt.two)),
    _int(BigInt.parse(sha256.convert(point).toString().substring(0, 30), radix: 16)),
    algorithm,
    who,
    // No end: the fingerprint is what counts, and a device may lie in a
    // drawer for years.
    _seq([_tlv(0x18, ascii.encode('20200101000000Z')), _tlv(0x18, ascii.encode('99991231235959Z'))]),
    who,
    _seq([
      _seq([
        _oid(const [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]),
        _p256,
      ]),
      _tlv(0x03, [0, ...point]),
    ]),
  ]);
  final signer = ECDSASigner(SHA256Digest())
    ..init(true, ParametersWithRandom(PrivateKeyParameter<ECPrivateKey>(key), random));
  final s = signer.generateSignature(Uint8List.fromList(body)) as ECSignature;
  return _seq([
    body,
    algorithm,
    _tlv(0x03, [
      0,
      ..._seq([_int(s.r), _int(s.s)]),
    ]),
  ]);
}

/// prime256v1
final _p256 = _oid(const [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]);

Uint8List _oid(List<int> body) => _tlv(0x06, body);
Uint8List _seq(List<List<int>> parts) => _tlv(0x30, [for (final p in parts) ...p]);

Uint8List _tlv(int tag, List<int> body) {
  final n = body.length;
  return Uint8List.fromList([
    tag,
    if (n < 0x80) n else if (n < 0x100) ...[0x81, n] else ...[0x82, n >> 8, n & 0xff],
    ...body,
  ]);
}

Uint8List _int(BigInt v) {
  final bytes = _fixed(v, (v.bitLength + 7) ~/ 8);
  return _tlv(0x02, bytes.isEmpty || bytes.first >= 0x80 ? [0, ...bytes] : bytes);
}

Uint8List _fixed(BigInt v, int length) {
  final out = Uint8List(length);
  var rest = v;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (rest & BigInt.from(0xff)).toInt();
    rest >>= 8;
  }
  return out;
}

String _pem(String label, Uint8List der) {
  final text = base64Encode(der);
  final lines = [for (var i = 0; i < text.length; i += 64) text.substring(i, min(i + 64, text.length))];
  return '-----BEGIN $label-----\n${lines.join('\n')}\n-----END $label-----\n';
}
