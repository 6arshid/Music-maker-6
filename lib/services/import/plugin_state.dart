import 'dart:convert';
import 'dart:typed_data';

/// The settings of plugins in the two file forms that programs exchange
/// them in, which is also how the engine takes them.

/// A `.vstpreset` file for the VST3 plugin with the id [classId] (32 hex
/// digits).
Uint8List vst3Preset(String classId, List<int> component, [List<int> controller = const []]) {
  const header = 48;
  final list = header + component.length + controller.length;
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode('VST3'))
    ..add(_le32(1))
    ..add(ascii.encode(classId.padRight(32, '0').substring(0, 32)))
    ..add(_le64(list))
    ..add(component)
    ..add(controller)
    ..add(ascii.encode('List'))
    ..add(_le32(2));
  for (final (name, at, size) in [
    ('Comp', header, component.length),
    ('Cont', header + component.length, controller.length),
  ]) {
    out
      ..add(ascii.encode(name))
      ..add(_le64(at))
      ..add(_le64(size));
  }
  return out.takeBytes();
}

/// A `.fxb` (or, for one program, `.fxp`) file for the VST2 plugin with the
/// number [id].
Uint8List vst2Bank(int id, List<int> chunk, {bool program = false}) {
  final room = program ? 28 : 128;
  return (BytesBuilder(copy: false)
        ..add(ascii.encode('CcnK'))
        ..add(_be32(20 + room + 4 + chunk.length))
        ..add(ascii.encode(program ? 'FPCh' : 'FBCh'))
        ..add(_be32(program ? 1 : 2))
        ..add(_be32(id))
        ..add(_be32(1))
        ..add(_be32(1))
        ..add(Uint8List(room))
        ..add(_be32(chunk.length))
        ..add(chunk))
      .takeBytes();
}

/// The same for a plugin that only has parameters (0..1).
Uint8List vst2Params(int id, List<double> values) {
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode('CcnK'))
    ..add(_be32(48 + 4 * values.length))
    ..add(ascii.encode('FxCk'))
    ..add(_be32(1))
    ..add(_be32(id))
    ..add(_be32(1))
    ..add(_be32(values.length))
    ..add(Uint8List(28));
  for (final v in values) {
    out.add((ByteData(4)..setFloat32(0, v)).buffer.asUint8List());
  }
  return out.takeBytes();
}

/// The settings [bank], made without knowing whose they are, for the plugin
/// with the id [id].
Uint8List vst2StateOf(Uint8List bank, String id) {
  final number = int.tryParse(id, radix: 16);
  if (number == null || bank.length < 20) return bank;
  return Uint8List.fromList(bank)..buffer.asByteData().setUint32(16, number);
}

/// How the engine writes the number of a VST2 plugin.
String vst2Id(int id) => (id & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0');

/// The id of a VST3 plugin from its 16 bytes as they lie in memory on
/// Windows.
String vst3Id(List<int> memory) {
  const order = [3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15];
  return hex([for (final i in order) memory[i]]);
}

String hex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join().toUpperCase();

/// The bytes of a hex text with spaces and line breaks; null when it is
/// not one.
Uint8List? unhex(String text) {
  final out = BytesBuilder(copy: false);
  var high = -1;
  for (final c in text.codeUnits) {
    if (c <= 0x20) continue;
    final d = switch (c) {
      >= 0x30 && <= 0x39 => c - 0x30,
      >= 0x41 && <= 0x46 => c - 0x41 + 10,
      >= 0x61 && <= 0x66 => c - 0x61 + 10,
      _ => -1,
    };
    if (d < 0) return null;
    if (high < 0) {
      high = d;
    } else {
      out.addByte(high << 4 | d);
      high = -1;
    }
  }
  return high < 0 ? out.takeBytes() : null;
}

Uint8List _le32(int v) => (ByteData(4)..setInt32(0, v, Endian.little)).buffer.asUint8List();
Uint8List _le64(int v) => (ByteData(8)..setInt64(0, v, Endian.little)).buffer.asUint8List();
Uint8List _be32(int v) => (ByteData(4)..setInt32(0, v.toSigned(32))).buffer.asUint8List();
