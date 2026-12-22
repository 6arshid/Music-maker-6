import 'dart:convert';

import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/fs.dart';
import 'package:edner_records_6/features/project/former_name.dart';
import 'package:edner_records_6/features/project/versions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory temp;
  setUp(() => temp = fs.systemTempDirectory.createTempSync('former_name_'));
  tearDown(() => temp.deleteSync(recursive: true));

  String at(String relative) => p.join(temp.path, relative);
  void write(String relative, String text) => fs.file(at(relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  String read(String relative) => fs.file(at(relative)).readAsStringSync();

  group('the folders of the earlier name', () {
    test('on Windows: the app folders and the settings folder', () {
      final env = {
        'USERPROFILE': p.join('home', 'u'),
        'APPDATA': p.join('home', 'u', 'AppData', 'Roaming'),
        'LOCALAPPDATA': p.join('home', 'u', 'AppData', 'Local'),
      };
      final now = AppDirs.fromEnvironment(env);
      final former = AppDirs.fromEnvironment(env, formerName, formerSlug);
      final settings = p.join(env['APPDATA']!, '6arshid', 'Edner records 6');
      final moves = foldersBetween(now, former, windowsSettings: settings);
      expect(moves.map((m) => p.basename(m.from)).toSet(), {'Music Maker 6'});
      expect(moves.map((m) => p.basename(m.to)).toSet(), {'Edner records 6'});
      expect(moves.map((m) => p.dirname(m.from)), [
        env['APPDATA'],
        env['LOCALAPPDATA'],
        p.join(env['USERPROFILE']!, 'Music'),
        p.join(env['APPDATA']!, '6arshid'),
      ]);
    });

    test('places the system gives (phones) are not moved', () {
      const same = AppDirs(support: '/s', cache: '/c', documents: '/m/Edner records 6');
      const former = AppDirs(support: '/s', cache: '/c', documents: '/m/Music Maker 6');
      expect(foldersBetween(same, former), [(from: '/m/Music Maker 6', to: '/m/Edner records 6')]);
    });
  });

  group('copying', () {
    test('copies everything, leaves the old folder as it was', () {
      write('old/Projects/song.mm6', 'song');
      write('old/Recordings/take 1.wav', 'wav');
      fs.directory(at('old/Empty')).createSync();
      final moves = [(from: at('old'), to: at('new'))];

      expect(copyFormerFolders(moves), moves);
      expect(read('new/Projects/song.mm6'), 'song');
      expect(read('new/Recordings/take 1.wav'), 'wav');
      expect(fs.directory(at('new/Empty')).existsSync(), isTrue);
      expect(read('old/Projects/song.mm6'), 'song', reason: 'the old folder is kept');
      expect(fs.directory(at('new.partial')).existsSync(), isFalse);
    });

    test('an empty new folder (made by a plugin before) is filled', () {
      write('old/shared_preferences.json', '{}');
      fs.directory(at('new')).createSync();
      final moves = [(from: at('old'), to: at('new'))];
      expect(copyFormerFolders(moves), moves);
      expect(read('new/shared_preferences.json'), '{}');
    });

    test('only once: a new folder that exists is never overwritten', () {
      write('old/a.txt', 'old');
      write('new/a.txt', 'new');
      final moves = [(from: at('old'), to: at('new'))];
      expect(copyFormerFolders(moves), isEmpty);
      expect(read('new/a.txt'), 'new');
    });

    test('nothing to copy when there was no earlier version', () {
      expect(copyFormerFolders([(from: at('old'), to: at('new'))]), isEmpty);
      expect(fs.directory(at('new')).existsSync(), isFalse);
    });

    test('an interrupted copy is made again', () {
      write('old/a.txt', 'a');
      write('old/b.txt', 'b');
      write('new.partial/a.txt', 'half');
      final moves = [(from: at('old'), to: at('new'))];
      expect(copyFormerFolders(moves), moves);
      expect(read('new/a.txt'), 'a');
      expect(read('new/b.txt'), 'b');
    });
  });

  group('paths', () {
    final moves = [(from: p.join('m', 'Music Maker 6'), to: p.join('m', 'Edner records 6'))];

    test('inside an old folder: the same place in the new one', () {
      expect(movedPath(p.join('m', 'Music Maker 6', 'Projects', 'a.mm6'), moves), p.join('m', 'Edner records 6', 'Projects', 'a.mm6'));
      expect(movedPath(p.join('m', 'Music Maker 6'), moves), p.join('m', 'Edner records 6'));
      expect(movedPath(p.join('m', 'Music Maker 66', 'a.mm6'), moves), isNull);
      expect(movedPath(p.join('elsewhere', 'a.mm6'), moves), isNull);
    });

    test('settings that are paths, alone or in lists', () async {
      final old = p.join('m', 'Music Maker 6', 'Projects', 'a.mm6');
      final other = p.join('d', 'b.mm6');
      SharedPreferences.setMockInitialValues({
        'project.recent': [old, other],
        'narration.app': p.join('m', 'Music Maker 6', 'x'),
        'theme': 'dark',
        'scale': 1.0,
      });
      final prefs = await SharedPreferences.getInstance();
      await moveSettingPaths(prefs, moves);
      expect(prefs.getStringList('project.recent'), [p.join('m', 'Edner records 6', 'Projects', 'a.mm6'), other]);
      expect(prefs.getString('narration.app'), p.join('m', 'Edner records 6', 'x'));
      expect(prefs.getString('theme'), 'dark');
      expect(prefs.getDouble('scale'), 1.0);
    });

    test('setlists point at the copied projects', () {
      final moves = [(from: at('Music Maker 6'), to: at('Edner records 6'))];
      final song = at(p.join('Music Maker 6', 'Projects', 'a.mm6'));
      write('Edner records 6/Setlists/live.mm6set', jsonEncode({
        'format': 'music-maker-6-setlist',
        'items': [
          {'path': song, 'pause': 2},
          {'path': at('elsewhere.mm6'), 'pause': 2},
        ],
      }));
      moveSetlistPaths(at('Edner records 6/Setlists'), moves);
      final items = (jsonDecode(read('Edner records 6/Setlists/live.mm6set')) as Map)['items'] as List;
      expect(items.map((i) => (i as Map)['path']), [at(p.join('Edner records 6', 'Projects', 'a.mm6')), at('elsewhere.mm6')]);
    });

    test('a project takes its history along', () {
      final moves = [(from: at('Music Maker 6'), to: at('Edner records 6'))];
      final song = at(p.join('Music Maker 6', 'Projects', 'a.mm6'));
      final oldKey = VersionStore.keyOf(song, '');
      write('Versions/$oldKey/1-saved.json', jsonEncode({'format': 'music-maker-6-version', 'path': song}));
      write('Versions/untitled-x/1-auto.json', jsonEncode({'format': 'music-maker-6-version'}));
      moveVersionFolders(at('Versions'), moves);
      final newKey = VersionStore.keyOf(at(p.join('Edner records 6', 'Projects', 'a.mm6')), '');
      expect(fs.file(at('Versions/$newKey/1-saved.json')).existsSync(), isTrue);
      expect(fs.directory(at('Versions/$oldKey')).existsSync(), isFalse);
      expect(fs.directory(at('Versions/untitled-x')).existsSync(), isTrue);
    });
  });

  test('the whole move at a first start', () async {
    AppDirs dirs(String name) =>
        AppDirs(support: at(p.join('Roaming', name)), cache: at(p.join('Local', name)), documents: at(p.join('Music', name)));
    final now = dirs('Edner records 6');
    final former = dirs('Music Maker 6');
    final song = at(p.join('Music', 'Music Maker 6', 'Projects', 'a.mm6'));
    write('Music/Music Maker 6/Projects/a.mm6', 'song');
    write('Roaming/Music Maker 6/Logs/errors.log', 'log');

    final moved = carryOverFolders(foldersBetween(now, former));
    SharedPreferences.setMockInitialValues({'project.recent': [song]});
    final prefs = await SharedPreferences.getInstance();
    await finishFormerMove(prefs, now, moved);

    expect(moved, hasLength(2), reason: 'there was no cache folder');
    expect(read('Music/Edner records 6/Projects/a.mm6'), 'song');
    expect(read('Roaming/Edner records 6/Logs/errors.log'), 'log');
    expect(prefs.getStringList('project.recent'), [at(p.join('Music', 'Edner records 6', 'Projects', 'a.mm6'))]);
    expect(read('Music/Music Maker 6/Projects/a.mm6'), 'song');

    // The second start finds the new folders and changes nothing.
    write('Music/Edner records 6/Projects/a.mm6', 'edited');
    expect(carryOverFolders(foldersBetween(now, former)), isEmpty);
    expect(read('Music/Edner records 6/Projects/a.mm6'), 'edited');
  });
}
