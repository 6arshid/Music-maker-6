import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Rust crate licences are collected and all permissive', () {
    final entries = (jsonDecode(File('assets/licenses/rust_crates.json').readAsStringSync()) as List)
        .cast<Map<String, Object?>>();
    final crates = [for (final e in entries) ...(e['crates']! as List).cast<String>()];
    for (final name in ['cpal', 'symphonia', 'rtrb', 'hound', 'flutter_rust_bridge']) {
      expect(crates.any((c) => c.startsWith('$name ')), isTrue, reason: name);
    }
    for (final e in entries) {
      final expr = e['license']! as String;
      expect(expr.contains('GPL') && !expr.contains(' OR '), isFalse, reason: '${e['crates']}: $expr');
      expect((e['text']! as String).isNotEmpty, isTrue);
    }
  });
}
