import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/services/plugin_installer.dart';
import 'package:path/path.dart' as p;

import '../helpers/plugins.dart';

void main() {
  late Directory dir;
  late FakeEngineApi engine;
  late PluginInstaller installer;

  String at(String path) => p.joinAll([dir.path, ...path.split('/')]);
  File put(String path, [String text = 'x']) => File(at(path))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  String read(String path) => File(at(path)).readAsStringSync();
  bool there(String path) => FileSystemEntity.typeSync(at(path)) != FileSystemEntityType.notFound;

  String zip(String name, Map<String, String> files) {
    final archive = Archive();
    for (final MapEntry(:key, :value) in files.entries) {
      archive.add(ArchiveFile.string(key, value));
    }
    return (File(at(name))..writeAsBytesSync(ZipEncoder().encodeBytes(archive))).path;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mm6_installer_');
    engine = FakeEngineApi()
      ..pluginsOnDisk = {
        'Room.clap': [scanned(room, 'Room')],
        'Keys.vst3': [scanned(keys, 'Keys', instrument: true)],
        'Old.dll': [scanned(room, 'Old')],
        'Old32.dll': const [],
        'Broken.clap': const [],
      };
    installer = PluginInstaller(engine, PluginTargets(at('to')));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('each format goes to its own folder', () async {
    final r = await installer.install([
      put('from/Room.clap').path,
      put('from/Keys.vst3').path,
      put('from/Old.dll').path,
    ]);
    expect(r.failures, isEmpty);
    expect(r.installed, ['Room', 'Keys', 'Old']);
    expect([there('to/CLAP/Room.clap'), there('to/VST3/Keys.vst3'), there('to/VST2/Old.dll')], everyElement(isTrue));
  });

  test('a new version takes the place of the old one', () async {
    put('to/CLAP/Room.clap', 'one');
    await installer.install([put('from/Room.clap', 'two').path]);
    expect(read('to/CLAP/Room.clap'), 'two');
    expect(Directory(at('to/CLAP')).listSync(), hasLength(1));
  });

  test('a VST3 folder is copied whole, also when its program was picked', () async {
    const inside = 'Keys.vst3/Contents/x86_64-win/Program.vst3';
    put('from/$inside');
    put('from/Keys.vst3/Contents/Resources/sounds.txt', 'la');
    put('to/VST3/Keys.vst3/Contents/stale.txt');
    expect(bundleOf(at('from/$inside')), at('from/Keys.vst3'));
    for (final path in ['from/$inside', 'from/Keys.vst3']) {
      final r = await installer.install([at(path)]);
      expect(r.installed, ['Keys'], reason: '${r.failures}');
      expect(read('to/VST3/Keys.vst3/Contents/Resources/sounds.txt'), 'la');
      expect(there('to/VST3/Keys.vst3/Contents/stale.txt'), isFalse);
    }
  });

  test('a ZIP file: every plugin in it, VST2 with what lies next to it', () async {
    final path = zip('Pack.zip', {
      'readme.txt': 'hi',
      'CLAP/Room.clap': 'room',
      'VST2/Old.dll': 'old',
      'VST2/Old32.dll': 'old',
      'VST2/Data/wave.bin': 'wave',
    });
    final r = await installer.install([path]);
    expect(r.failures, isEmpty, reason: 'the 32-bit twin is passed over');
    expect(r.installed, unorderedEquals(['Room', 'Old']));
    expect(read('to/CLAP/Room.clap'), 'room');
    expect(read('to/VST2/Pack/VST2/Data/wave.bin'), 'wave');
    expect(there('to/VST2/Pack/VST2/Old32.dll'), isFalse);
  });

  test('nothing is unpacked outside the folder', () {
    final path = zip('Evil.zip', {'../out.txt': 'x', r'..\out2.txt': 'x', 'C:/out3.txt': 'x', 'in/ok.txt': 'x'});
    Directory(at('box')).createSync();
    expect(unpackZip(path, at('box')), isTrue);
    expect(there('box/in/ok.txt'), isTrue);
    expect(Directory(at('box')).listSync(recursive: true).whereType<File>(), hasLength(1));
    expect([there('out.txt'), there('out2.txt')], everyElement(isFalse));
  });

  test('what cannot be installed says why, and nothing is copied', () async {
    final r = await installer.install([
      put('from/Broken.clap').path,
      put('from/notes.dll').path,
      put('from/Bad.zip', 'this is no zip').path,
      zip('Empty.zip', {'readme.txt': 'x'}),
    ]);
    expect(r.installed, isEmpty);
    expect(r.failures.map((f) => (f.file, f.problem)), [
      ('Broken.clap', InstallProblem.plugin),
      ('notes.dll', InstallProblem.nothing),
      ('Bad.zip', InstallProblem.archive),
      ('Empty.zip', InstallProblem.nothing),
    ]);
    expect(r.failures.first.detail, isNotEmpty);
    expect(there('to'), isFalse);
  });

  test('a plugin in use stays as it is', () async {
    final old = put('to/CLAP/Room.clap', 'one').openSync();
    addTearDown(old.closeSync);
    final from = put('from/Room.clap', 'two').path;
    // Dart opens files so that others may delete them, as programs in use do not.
    if (Platform.isWindows) await Process.run('attrib', ['+R', at('to/CLAP/Room.clap')]);
    final r = await installer.install([from]);
    if (Platform.isWindows) await Process.run('attrib', ['-R', at('to/CLAP/Room.clap')]);
    if (r.failures.isEmpty) return; // Not every system refuses.
    expect(r.failures.single.problem, InstallProblem.write);
    expect(read('to/CLAP/Room.clap'), 'one');
    expect(there('to/CLAP/Room.clap.new'), isFalse);
  });
}
