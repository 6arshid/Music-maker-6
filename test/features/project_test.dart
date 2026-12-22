import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/about/about_dialog.dart';
import 'package:edner_records_6/features/project/autosave.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/project_actions.dart';
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/media.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/project_file.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_app.dart';

L10n get en => lookupL10n(const Locale('en'));

/// Every id a project hands out, in one list.
List<int> allIds(Project p) => [
  for (final c in p.channels) c.id,
  for (final pat in p.patterns) pat.id,
  for (final t in p.arrangement.tracks) t.id,
  for (final c in p.arrangement.clips) c.id,
  for (final x in p.mixer.inserts)
    for (final s in x.slots)
      if (s != null) s.id,
];

void main() {
  late Directory tmp;
  late ProviderContainer c;

  setUp(() => tmp = Directory.systemTemp.createTempSync('mm6_project_'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // A file still open on Windows; the OS cleans up the temp folder.
    }
  });

  AppDirs dirs() => AppDirs(
    support: p.join(tmp.path, 'support'),
    cache: p.join(tmp.path, 'cache'),
    documents: p.join(tmp.path, 'docs'),
  );

  Future<void> setUpContainer({List<Object> overrides = const []}) async {
    final prefs = await testPrefs();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(FakeEngineApi()),
        appDirsProvider.overrideWithValue(dirs()),
        packageInfoProvider.overrideWith(
          (ref) async => PackageInfo(appName: 'MM6', packageName: 'mm6', version: '1.2.3', buildNumber: '1'),
        ),
        ...overrides.cast(),
      ],
    );
    addTearDown(c.dispose);
    c.listen(documentProvider, (_, _) {});
    await c.read(packageInfoProvider.future);
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  DocumentState doc() => c.read(documentProvider);
  DocumentNotifier dn() => c.read(documentProvider.notifier);
  TransportNotifier tn() => c.read(transportProvider.notifier);

  group('templates', () {
    test('every built-in template is a sound project with unique ids', () {
      for (final t in BuiltinTemplate.values) {
        final start = builtinTemplate(t, en);
        final ids = allIds(start.project);
        expect(ids.toSet().length, ids.length, reason: '$t ids are unique');
        expect(ids.every((id) => id < start.project.nextId), isTrue, reason: '$t nextId is past every id');
        final back = Project.fromJson(jsonDecode(jsonEncode(start.project.toJson())) as Map<String, Object?>);
        expect(back.toJson(), start.project.toJson(), reason: '$t survives saving');
      }
    });

    test('the basic template is what a new project starts as', () async {
      await setUpContainer();
      expect(builtinTemplate(BuiltinTemplate.basic, en).project.toJson(), c.read(projectProvider).toJson());
    });

    test('the beat template has a groove and the vocal template records', () {
      final beat = builtinTemplate(BuiltinTemplate.beat, en);
      final kick = beat.project.channels.first;
      expect(beat.project.pattern.notesOf(kick.id).map((n) => n.start ~/ stepTicks), [0, 4, 8, 12]);
      expect(beat.song.tempo, 124);

      final vocal = builtinTemplate(BuiltinTemplate.vocal, en);
      final insert = vocal.project.mixer[1];
      expect(insert.name, en.tplVocalName);
      expect(insert.hasInput && insert.arm, isTrue, reason: 'input 1, armed');
      expect(insert.effectCount, 2);
      expect(insert.route(2)?.level, closeTo(0.2, 1e-9), reason: 'reverb send');
      expect(vocal.project.arrangement.tracks.first.insert, 1);
      expect(vocal.song.songMode, isTrue);
    });

    test('synth template channels each have their own named insert', () {
      final p0 = builtinTemplate(BuiltinTemplate.synths, en).project;
      final inserts = [for (final ch in p0.channels) ch.params.insert];
      expect(inserts.toSet().length, p0.channels.length);
      for (final ch in p0.channels) {
        expect(p0.mixer[ch.params.insert].name, ch.name);
      }
      expect(p0.channels.where((ch) => !ch.isSampler).length, 4);
    });

    test('user templates are listed by name', () {
      final d = Directory(p.join(tmp.path, 'tpl'))..createSync();
      for (final n in ['b.mm6', 'A.mm6', 'notes.txt']) {
        File(p.join(d.path, n)).writeAsStringSync('x');
      }
      expect(userTemplates(d.path).map(p.basename), ['A.mm6', 'b.mm6']);
      expect(userTemplates(p.join(tmp.path, 'none')), isEmpty);
    });
  });

  group('unsaved changes', () {
    test('edits, undo and the tempo decide whether there are unsaved changes', () async {
      await setUpContainer();
      expect(doc().dirty, isFalse);
      pn().addPattern();
      expect(doc().dirty, isTrue);
      pn().undo();
      expect(doc().dirty, isFalse, reason: 'back at the saved state');
      pn().redo();
      expect(doc().dirty, isTrue);
      pn().undo();
      tn().setTempo(140);
      expect(doc().dirty, isTrue);
      tn().setTempo(130);
      expect(doc().dirty, isFalse);
      tn().setSongMode(true);
      expect(doc().dirty, isFalse, reason: 'the mode is a view');
      pn().selectPattern(0);
      expect(doc().dirty, isFalse);
    });

    test('save, edit, save as and open', () async {
      await setUpContainer();
      pn().addPattern();
      tn().setTempo(97.5);
      final path = p.join(tmp.path, 'Song.mm6');
      final saved = await dn().saveTo(path);
      expect(saved.missing, isEmpty);
      expect(doc().path, path);
      expect(doc().name, 'Song');
      expect(doc().dirty, isFalse);
      expect(c.read(recentProjectsProvider), [path]);

      pn().addPattern();
      expect(doc().dirty, isTrue);
      pn().undo();
      expect(doc().dirty, isFalse, reason: 'undo returns to the saved state');

      // Another project, then open the saved one again.
      dn().load(builtinTemplate(BuiltinTemplate.empty, en).project, const SongSettings());
      expect(doc().path, isNull);
      expect(c.read(projectProvider).channels, isEmpty);
      final opened = await dn().open(path);
      expect(opened.missing, isEmpty);
      expect(opened.app, '1.2.3');
      expect(c.read(projectProvider).patterns.length, 2);
      expect(c.read(transportProvider).tempo, 97.5);
      expect(doc(), DocumentState(path: path));
      expect(pn().history.canUndo, isFalse, reason: 'a fresh history');
    });

    test('edits made while saving stay unsaved', () async {
      final gate = Completer<SavedProject>();
      await setUpContainer(
        overrides: [projectSaverProvider.overrideWithValue((path, project, song, {app = ''}) => gate.future)],
      );
      pn().addPattern();
      final saving = dn().saveTo(p.join(tmp.path, 'x.mm6'));
      expect(doc().busy, isTrue);
      expect(() => dn().saveTo(p.join(tmp.path, 'y.mm6')), throwsStateError, reason: 'one task at a time');
      pn().renamePattern('Edited while saving');
      gate.complete(const SavedProject(embedded: 0, missing: []));
      await saving;
      expect(doc().busy, isFalse);
      expect(doc().dirty, isTrue);
      pn().undo();
      expect(doc().dirty, isFalse, reason: 'the saved state is the one before the rename');
    });

    test('a failed save keeps the document as it was', () async {
      await setUpContainer(
        overrides: [
          projectSaverProvider.overrideWithValue(
            (path, project, song, {app = ''}) async => throw const ProjectFileException(ProjectFileError.writeFailed),
          ),
        ],
      );
      pn().addPattern();
      await expectLater(dn().saveTo(p.join(tmp.path, 'x.mm6')), throwsA(isA<ProjectFileException>()));
      expect(doc(), const DocumentState(dirty: true));
      expect(c.read(recentProjectsProvider), isEmpty);
    });

    test('recovered work is unsaved until saved', () async {
      await setUpContainer();
      final start = builtinTemplate(BuiltinTemplate.beat, en);
      dn().load(start.project, start.song, path: p.join(tmp.path, 'old.mm6'), unsaved: true);
      expect(doc().dirty, isTrue);
      expect(c.read(transportProvider).tempo, 124);
      pn().addPattern();
      pn().undo();
      expect(doc().dirty, isTrue, reason: 'no state of it was ever saved');
    });

    test('replacing the project elsewhere counts as a change', () async {
      await setUpContainer();
      pn().newProject();
      expect(doc().dirty, isTrue);
    });
  });

  group('recent projects', () {
    test('newest first, no duplicates, at most ten, remembered', () async {
      await setUpContainer();
      final r = c.read(recentProjectsProvider.notifier);
      for (var i = 0; i < 12; i++) {
        r.add(p.join(tmp.path, 'p$i.mm6'));
      }
      r.add(p.join(tmp.path, 'p5.mm6'));
      final list = c.read(recentProjectsProvider);
      expect(list.length, RecentProjects.limit);
      expect(p.basename(list.first), 'p5.mm6');
      expect(list.where((x) => p.basename(x) == 'p5.mm6').length, 1);
      if (Platform.isWindows) {
        r.add(p.join(tmp.path, 'P5.MM6'));
        expect(c.read(recentProjectsProvider).length, RecentProjects.limit, reason: 'Windows paths ignore case');
      }
      r.remove(c.read(recentProjectsProvider).first);
      expect(c.read(sharedPreferencesProvider).getStringList(RecentProjects.key), c.read(recentProjectsProvider));
      r.clear();
      expect(c.read(recentProjectsProvider), isEmpty);
    });
  });

  group('autosave', () {
    test('writes unsaved work, removes it once saved, and cleans up on exit', () async {
      await setUpContainer();
      final a = c.read(autosaveProvider);
      expect(await a.start(), isEmpty);
      final file = File(a.file!);
      await a.tick();
      expect(file.existsSync(), isFalse, reason: 'nothing unsaved');

      pn().addPattern();
      tn().setTempo(150);
      await a.tick();
      expect(file.existsSync(), isTrue);
      final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      expect(json['format'], autosaveFormat);
      expect(SongSettings.fromJson(json['song']).tempo, 150);
      expect(Project.fromJson((json['project']! as Map).cast()).patterns.length, 2);

      await dn().saveTo(p.join(tmp.path, 'saved.mm6'));
      expect(file.existsSync(), isFalse, reason: 'saved: nothing to recover');

      pn().addPattern();
      await a.tick();
      expect(file.existsSync(), isTrue);
      a.shutdown();
      expect(file.existsSync(), isFalse);
      expect(Directory(dirs().autosave).listSync(), isEmpty, reason: 'the session lock is gone too');
    });

    test('work left by a crashed session is found, read and forgotten', () async {
      await setUpContainer();
      final dir = Directory(dirs().autosave)..createSync(recursive: true);
      final project = builtinTemplate(BuiltinTemplate.beat, en).project;
      File(p.join(dir.path, 'autosave-1-2.json')).writeAsStringSync(
        jsonEncode({
          'format': autosaveFormat,
          'version': 1,
          'path': r'C:\Songs\Night.mm6',
          'saved': DateTime.utc(2026, 3, 4, 5, 6).toIso8601String(),
          'song': const SongSettings(tempo: 101).toJson(),
          'project': project.toJson(),
        }),
      );
      File(p.join(dir.path, 'session-1-2.lock')).writeAsStringSync('1');
      // Leftovers that are not work: a stale lock alone and a broken file.
      File(p.join(dir.path, 'session-3-4.lock')).writeAsStringSync('3');
      File(p.join(dir.path, 'autosave-5-6.json')).writeAsStringSync('{broken');

      final left = await c.read(autosaveProvider).start();
      expect(left, hasLength(1));
      final w = left.single;
      expect(w.projectPath, r'C:\Songs\Night.mm6');
      expect(w.savedAt, DateTime.utc(2026, 3, 4, 5, 6).toLocal());
      expect(File(p.join(dir.path, 'session-3-4.lock')).existsSync(), isFalse);
      expect(File(p.join(dir.path, 'autosave-5-6.json')).existsSync(), isFalse);

      final work = await AutosaveController.read(w);
      expect(work.project.toJson(), project.toJson());
      expect(work.song.tempo, 101);
      expect(work.path, r'C:\Songs\Night.mm6');
      AutosaveController.forget(w);
      expect(File(w.file).existsSync(), isFalse);
      expect(File(w.lockFile).existsSync(), isFalse);
    });

    test('work of a session that is still running is left alone', () async {
      // Windows locks belong to a file handle, so a second session in the
      // same process sees the first one's lock as held.
      if (!Platform.isWindows) return;
      await setUpContainer();
      final first = c.read(autosaveProvider);
      await first.start();
      pn().addPattern();
      await first.tick();
      expect(File(first.file!).existsSync(), isTrue);

      final other = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(await testPrefs()),
          engineApiProvider.overrideWithValue(FakeEngineApi()),
          appDirsProvider.overrideWithValue(dirs()),
        ],
      );
      addTearDown(other.dispose);
      final second = other.read(autosaveProvider);
      expect(await second.start(), isEmpty);
      second.shutdown();
      first.shutdown();
    });
  });

  group('files that moved', () {
    test('missing files are found by name in a folder tree', () {
      final root = Directory(p.join(tmp.path, 'library'))..createSync();
      final deep = Directory(p.join(root.path, 'a', 'b'))..createSync(recursive: true);
      File(p.join(deep.path, 'Kick.WAV')).writeAsStringSync('x');
      File(p.join(root.path, 'pad.sf2')).writeAsStringSync('x');
      final found = findMovedFilesSync([r'D:\old\kick.wav', '/home/u/pad.sf2', r'D:\old\gone.wav'], root.path);
      expect(found, {
        r'D:\old\kick.wav': p.join(deep.path, 'Kick.WAV'),
        '/home/u/pad.sf2': p.join(root.path, 'pad.sf2'),
      });
    });

    test('relinking updates every reference in one undo step', () async {
      await setUpContainer();
      pn().setChannelSample(
        c.read(projectProvider).channels.first.id,
        sampleId: r'file:D:\old\kick.wav',
        name: 'kick',
        rootKey: 60,
      );
      final moved = {r'D:\old\kick.wav': r'E:\new\kick.wav'};
      pn().relinkMedia(moved);
      expect(c.read(projectProvider).channels.first.sampleId, r'file:E:\new\kick.wav');
      expect(c.read(projectProvider).mediaFiles.keys, [r'E:\new\kick.wav']);
      pn().undo();
      expect(c.read(projectProvider).channels.first.sampleId, r'file:D:\old\kick.wav');
    });
  });

  test('file names and extensions', () {
    expect(withExtension(r'C:\a\song', projectExtensions), r'C:\a\song.mm6');
    expect(withExtension(r'C:\a\song.MM6', projectExtensions), r'C:\a\song.MM6');
    expect(withExtension('beat.mid', midiExtensions), 'beat.mid');
    expect(withExtension('beat.midi', midiExtensions), 'beat.midi');
    expect(safeFileName(' a/b:c?. '), 'a_b_c_');
    expect(safeFileName('...'), '');
  });
}
