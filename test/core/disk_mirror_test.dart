import 'dart:convert';
import 'dart:typed_data';

import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/disk_mirror.dart';

/// IndexedDB stand-in: a map, and a log of what was written.
class _Store implements FileStore {
  final files = <String, Uint8List>{};
  final log = <String>[];

  @override
  Future<Map<String, Uint8List>> loadAll() async => Map.of(files);

  @override
  Future<void> put(String path, Uint8List bytes) async {
    log.add('put $path');
    files[path] = Uint8List.fromList(bytes);
  }

  @override
  Future<void> delete(String path) async {
    log.add('delete $path');
    files.remove(path);
  }
}

/// Its clock starts in the past and steps on by itself.
MemoryFileSystem _memory() => MemoryFileSystem.test();

void main() {
  test('files written under the root are stored, once', () async {
    final fs = _memory();
    final store = _Store();
    final mirror = DiskMirror(fs, store);
    fs.file('/mm6/Projects/song.mm6')
      ..createSync(recursive: true)
      ..writeAsStringSync('one');
    fs.file('/elsewhere.txt').writeAsStringSync('not mine');

    expect(await mirror.sync(), 1);
    expect(store.files.keys, ['/mm6/Projects/song.mm6']);
    expect(await mirror.sync(), 0, reason: 'nothing changed');
  });

  test('a change and a deletion reach the store', () async {
    final fs = _memory();
    final store = _Store();
    final mirror = DiskMirror(fs, store);
    final song = fs.file('/mm6/a.mm6')
      ..createSync(recursive: true)
      ..writeAsStringSync('one');
    final take = fs.file('/mm6/b.wav')..writeAsStringSync('two');
    await mirror.sync();

    song.writeAsStringSync('ONE'); // same size, later time
    take.deleteSync();
    store.log.clear();
    expect(await mirror.sync(), 2);
    expect(store.log, ['put /mm6/a.mm6', 'delete /mm6/b.wav']);
    expect(utf8.decode(store.files['/mm6/a.mm6']!), 'ONE');
  });

  test('a new visit finds the files again and does not store them twice', () async {
    final store = _Store()..files['/mm6/Projects/song.mm6'] = Uint8List.fromList(utf8.encode('kept'));
    final fs = _memory();
    final mirror = DiskMirror(fs, store);

    expect(await mirror.restore(), 1);
    expect(fs.file('/mm6/Projects/song.mm6').readAsStringSync(), 'kept');
    expect(await mirror.sync(), 0);
    expect(store.log, isEmpty);
  });

  test('a file changed just now is looked at again', () async {
    final fs = MemoryFileSystem(); // the real clock
    final store = _Store();
    final mirror = DiskMirror(fs, store);
    final f = fs.file('/mm6/now')
      ..createSync(recursive: true)
      ..writeAsStringSync('a');
    await mirror.sync();
    f.writeAsStringSync('b'); // perhaps within the same tick
    await mirror.sync();
    expect(utf8.decode(store.files['/mm6/now']!), 'b');
  });

  test('calls while a sync runs share it', () async {
    final fs = _memory();
    final store = _Store();
    final mirror = DiskMirror(fs, store);
    fs.file('/mm6/x')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    final both = await Future.wait([mirror.sync(), mirror.sync()]);
    expect(both, [1, 1]);
    expect(store.log, ['put /mm6/x']);
  });
}
