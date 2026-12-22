import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/media.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/services/project_file.dart';
import 'package:edner_records_6/services/storage.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late String media, narration, autosave, projects;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mm6_storage');
    String dir(String name) => (Directory(p.join(tmp.path, name))..createSync()).path;
    (media, narration, autosave, projects) = (dir('Media'), dir('Narration'), dir('Autosave'), dir('Projects'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String file(String path, [int size = 100]) {
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(size, 7))
      // Not just written.
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 1)));
    return path;
  }

  String sound(String name) => file(p.join(media, '0a1b2c3d-100', name));
  String take(int n) => file(p.join(narration, 'take-20260101-12000$n-$n.wav'));

  Project playing(String path) => Project(
    channels: [Channel(id: 1, name: 'x', sampleId: '$fileScheme$path')],
  );
  Project speaking(String path) => Project(
    narration: NarrationScript(
      lines: [
        NarrationLine(
          id: 1,
          text: '',
          takes: [NarrationTake(id: 5, sampleId: '$fileScheme$path', seconds: 1, text: '')],
        ),
      ],
    ),
  );

  StorageReport measure({
    Set<String> used = const {},
    List<String> keep = const [],
    List<String> known = const [],
    String? session,
  }) => measureStorageSync(
    StorageQuery(
      media: media,
      narration: narration,
      autosave: autosave,
      ownSession: session,
      used: used,
      keepWithin: keep,
      projects: known,
      projectFolders: [projects],
    ),
  );

  List<String> names(List<StoredFile> files) => [for (final f in files) p.basename(f.path)]..sort();

  test('nothing stored, no folders', () {
    Directory(media).deleteSync();
    Directory(narration).deleteSync();
    final r = measure();
    expect((r.mediaSize, r.narrationSize, r.unusedMedia.length, r.unusedTakes.length), (0, 0, 0, 0));
  });

  test('what the open project and the favourites use is kept', () {
    final a = sound('a.wav'), b = file(p.join(media, 'ffffffff-100', 'b.wav')), c = sound('c.wav');
    // The same file, written another way.
    final r = measure(used: {a.toUpperCase().replaceAll(r'\', '/')}, keep: [p.dirname(b)]);
    expect(r.mediaSize, 300);
    expect(names(r.unusedMedia), ['c.wav']);
    expect(r.unusedMedia.single.size, 100);
    expect(r.unusedMedia.single.path, c);
  }, skip: !Platform.isWindows);

  test('work left in an autosave is kept, and an unreadable one stops everything', () {
    final a = sound('a.wav');
    sound('b.wav');
    final left = File(p.join(autosave, 'autosave-1-2.json'))
      ..writeAsStringSync(jsonEncode({'project': playing(a).toJson()}));
    expect(names(measure().unusedMedia), ['b.wav']);
    left.writeAsStringSync('{');
    final r = measure();
    expect(r.unusedMedia, isEmpty);
    expect(r.unreadable, [left.path]);
  });

  test('while another copy of the app runs nothing counts as unused', () {
    sound('a.wav');
    take(1);
    final lock = File(p.join(autosave, 'session-77.lock')).openSync(mode: FileMode.write)
      ..writeStringSync('77')
      ..lockSync(FileLock.exclusive, 0, 1);
    addTearDown(lock.closeSync);
    var r = measure();
    expect(r.otherSession, isTrue);
    expect([...r.unusedMedia, ...r.unusedTakes], isEmpty);
    expect(r.mediaSize, 100);
    // Its own lock is no obstacle.
    r = measure(session: '77');
    expect(r.otherSession, isFalse);
    expect(r.unusedMedia, hasLength(1));
  });

  test('takes of saved projects are kept, wherever they are known from', () {
    final a = take(1), b = take(2);
    take(3);
    saveProjectFileSync(p.join(projects, 'deep', 'one.mm6'), speaking(a), const SongSettings());
    final elsewhere = p.join(tmp.path, 'two.mm6');
    saveProjectFileSync(elsewhere, speaking(b), const SongSettings());
    expect(names(measure(known: [elsewhere]).unusedTakes), ['take-20260101-120003-3.wav']);
    expect(names(measure(known: [p.join(tmp.path, 'gone.mm6')]).unusedTakes), hasLength(2));
  });

  test('a project that cannot be read keeps every take, not the sounds', () {
    take(1);
    sound('a.wav');
    final broken = file(p.join(projects, 'broken.mm6'));
    final r = measure();
    expect(r.unusedTakes, isEmpty);
    expect(r.unreadable, [broken]);
    expect(r.unusedMedia, hasLength(1));
  });

  test('only takes the app made are offered, and none that is brand new', () {
    file(p.join(narration, 'my voice.wav'));
    File(take(1)).setLastModifiedSync(DateTime.now());
    final r = measure();
    expect(r.narrationSize, 200);
    expect(r.unusedTakes, isEmpty);
  });

  test('deleting frees the room, removes empty folders and stays in its folder', () async {
    final a = sound('a.wav');
    final outside = file(p.join(tmp.path, 'outside.wav'));
    final kept = file(p.join(media, 'ffffffff-100', 'kept.wav'));
    final freed = await deleteStored([StoredFile(a, 100), StoredFile(outside, 100)], media);
    expect(freed, 100);
    expect(File(a).existsSync(), isFalse);
    expect(Directory(p.dirname(a)).existsSync(), isFalse);
    expect(Directory(media).existsSync(), isTrue);
    expect([outside, kept].every((f) => File(f).existsSync()), isTrue);
  });

  test('the sounds of a project come back when it is opened again', () async {
    final file0 = p.join(projects, 'song.mm6');
    final original = file(p.join(tmp.path, 'kick.wav'));
    saveProjectFileSync(file0, playing(original), const SongSettings());
    File(original).deleteSync();
    String open() => openProjectFileSync(file0, mediaDir: media).project.mediaFiles.keys.single;
    final copy = open();
    expect(p.isWithin(media, copy), isTrue);
    await deleteStored(measure().unusedMedia, media);
    expect(File(copy).existsSync(), isFalse);
    expect(open(), copy);
    expect(File(copy).existsSync(), isTrue);
  });
}
