import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/error_log.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mm6_errors'));
  tearDown(() => dir.deleteSync(recursive: true));

  String text(String name) => File(p.join(dir.path, 'Logs', name)).readAsStringSync();

  ErrorLog log({int maxBytes = 1 << 20}) =>
      ErrorLog(p.join(dir.path, 'Logs'), maxBytes: maxBytes, now: () => DateTime(2026, 1, 2, 3, 4, 5));

  test('an error is written with its time, and where it happened', () {
    final l = log();
    expect(l.file.existsSync(), isFalse, reason: 'no file before the first error');
    l.write(StateError('boom'), StackTrace.fromString('#0 here'), doing: 'while painting');
    expect(text('errors.log'), '2026-01-02T03:04:05.000  Bad state: boom\n(while painting)\n#0 here\n\n');
  });

  test('the same error again and again is written once', () {
    final l = log();
    for (var i = 0; i < 100; i++) {
      l.write('same', null);
    }
    l.write('other', null);
    expect('same'.allMatches(text('errors.log')), hasLength(1));
    expect(text('errors.log'), contains('other'));
  });

  test('a run has an end, and a full file makes room', () {
    final l = log(maxBytes: 400);
    for (var i = 0; i < 1000; i++) {
      l.write('error $i', null);
    }
    expect(text('errors.log'), contains('error ${ErrorLog.maxPerRun - 1}\n'));
    expect(text('errors.old.log'), isNotEmpty);
    expect(l.file.lengthSync(), lessThan(500));
    expect(Directory(p.join(dir.path, 'Logs')).listSync(), hasLength(2));
  });

  test('a place that cannot be written to is no new error', () {
    File(p.join(dir.path, 'file')).writeAsStringSync('');
    ErrorLog(p.join(dir.path, 'file', 'Logs')).write('x', null);
  });
}
