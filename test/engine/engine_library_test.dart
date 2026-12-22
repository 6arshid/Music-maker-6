import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/engine/engine_api.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mm6_engine_lib'));
  tearDown(() => dir.deleteSync(recursive: true));

  final sep = Platform.pathSeparator;
  String path(String name) => '${dir.path}$sep$name';

  test('the engine beside the app is the one that loads, wherever the app was started from', () {
    File(path('mm6_engine.dll')).writeAsStringSync('');
    final old = Directory.current;
    addTearDown(() => Directory.current = old);
    Directory.current = Directory.systemTemp;
    expect(bundledEngine(executable: path('edner_records_6.exe'), windows: true), path('mm6_engine.dll'));
  });

  test('without one, the bridge looks in its usual places', () {
    expect(bundledEngine(executable: path('flutter_tester.exe'), windows: true), isNull);
    expect(bundledEngine(executable: path('flutter_tester'), windows: false, linux: true), isNull);
  });

  test('a Linux bundle keeps it in lib', () {
    Directory(path('lib')).createSync();
    File(path('lib${sep}libmm6_engine.so')).writeAsStringSync('');
    expect(
      bundledEngine(executable: path('edner_records_6'), windows: false, linux: true),
      path('lib${sep}libmm6_engine.so'),
    );
  });

  test('macOS has its own place for frameworks', () {
    expect(bundledEngine(executable: path('edner_records_6'), windows: false, linux: false), isNull);
  });
}
