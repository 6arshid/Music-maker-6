import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/automation/target_name.dart';
import 'package:edner_records_6/features/browser/browser_model.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/project/bring_over.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/project_actions.dart';
import 'package:edner_records_6/features/project/project_import.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/import/draft.dart';
import 'package:edner_records_6/services/import/foreign_project.dart';
import 'package:path/path.dart' as p;

import '../helpers/foreign_files.dart';
import '../helpers/plugins.dart';
import '../helpers/test_app.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mm6_foreign'));
  tearDown(() => dir.deleteSync(recursive: true));

  String write(String name, List<int> bytes) => (File(p.join(dir.path, name))..writeAsBytesSync(bytes)).path;

  group('reading', () {
    ForeignProjectError? why(String path) {
      try {
        readForeignProjectSync(path, mediaDir: p.join(dir.path, 'media'), libraries: const []);
        return null;
      } on ForeignProjectException catch (e) {
        return e.error;
      }
    }

    test('in a worker isolate, with the lengths of sounds', () async {
      write('loop.wav', wavOf(2));
      final flp = FlpFile()
        ..channel(0, type: 4, name: 'Loop', sample: 'loop.wav')
        ..bytes(0xD7, [
          ...i32(List.filled(24, 0)),
          // The whole file lasts four beats.
          ...[0x00, 0x00, 0xC0, 0x43],
          ...i32([0, 0, 1]),
        ])
        ..playlist([(0, 384, 0, 0)]);
      final read = await readForeignProject(write('a.flp', flp.take()), mediaDir: p.join(dir.path, 'media'));
      expect(read.program, ForeignProgram.flStudio);
      expect(read.seconds.values.single, 2);
      expect(read.song.unmeasured, read.seconds.keys.toSet());
      expect(read.song.clips.single.fitSeconds, 2);
    });

    test('what goes wrong has a name', () {
      expect(why(p.join(dir.path, 'nothing.flp')), ForeignProjectError.notFound);
      for (final ext in foreignExtensions) {
        expect(why(write('bad.$ext', [1, 2, 3, 4, 5])), ForeignProjectError.unreadable, reason: ext);
      }
      final locked = FlpFile(licensed: false, tempo: 99999)..channel(0);
      expect(why(write('trial.flp', locked.take())), ForeignProjectError.locked);
    });

    test('sound folders are those that exist', () {
      final home = p.join(dir.path, 'me'), programs = p.join(dir.path, 'programs');
      for (final x in [
        p.join(home, 'Documents', 'lmms', 'samples'),
        p.join(home, 'Documents', 'Image-Line', 'FL Studio'),
        p.join(programs, 'Image-Line', 'FL Studio 21'),
        p.join(programs, 'Image-Line', 'Shared'),
      ]) {
        Directory(x).createSync(recursive: true);
      }
      final env = {'USERPROFILE': home, 'ProgramFiles': programs};
      expect(soundFolders(ForeignProgram.lmms, env), [p.join(home, 'Documents', 'lmms', 'samples')]);
      expect(soundFolders(ForeignProgram.flStudio, env), [
        p.join(programs, 'Image-Line', 'FL Studio 21'),
        p.join(home, 'Documents', 'Image-Line', 'FL Studio'),
        p.join(home, 'Documents', 'Image-Line'),
      ]);
      expect(soundFolders(ForeignProgram.ableton, env), isEmpty);
    });
  });

  test('plugins are found by id, by name and by file', () {
    const vst3 = PluginRef(format: 'vst3', path: r'C:\P\Big Synth.vst3', id: 'AAAA');
    const vst2 = PluginRef(format: 'vst2', path: r'C:\P\BigSynth_x64.dll', id: '41424344');
    final find = pluginMatcher([installed(vst3, 'Big Synth', instrument: true), installed(vst2, 'Big Synth 2')]);
    PluginRef? of(String format, String id, String name, [String path = '']) =>
        find(DraftPlugin(format: format, id: id, name: name, path: path))?.ref;
    expect(of('vst3', 'aaaa', 'Renamed'), vst3);
    expect(of('vst2', '', 'Anything', r'D:\Old\BigSynth.dll'), vst2);
    expect(of('', '', 'VST3i: Big Synth (x64)'), vst3);
    expect(of('clap', 'big.synth', 'big synth'), vst3);
    expect(of('vst3', 'BBBB', 'Other'), isNull);
    expect(of('', '', ''), isNull);
  });

  test('parameters are named like their controls', () {
    final l = lookupL10n(const Locale('en'));
    const s = AppSettings();
    final fx = EffectSlot(
      id: 9,
      kind: fxKindByName('Nave')!.code,
      params: [for (final x in fxKindByName('Nave')!.params) x.def],
    );
    final project = Project(
      channels: const [Channel(id: 1, name: 'Kick', color: 0)],
      patterns: const [Pattern(id: 2, name: 'P')],
      mixer: const Mixer().update(3, (x) => x.withSlot(0, fx)),
    );
    String name(String target) => targetName(l, s, project, target);
    expect(name(channelTarget(1, 'cutoff')), 'Kick · ${l.csCutoff}');
    expect(name(insertTarget(3, 'vol')), '${l.mixInsertN('3')} · ${l.csVolume}');
    expect(name(fxTarget(9, 0)), 'Nave · ${fx.spec.params[0].en}');
    expect(name(fxMixTarget(9)), 'Nave · ${l.mixSlotMix}');
    expect(name(tempoTarget), l.transportTempo);
    for (final wrong in ['', 'ch:5:vol', 'ch:1:no', 'ins:99:vol', 'fx:9:99', 'fx:1:0', 'chp:1:0']) {
      expect(name(wrong), '', reason: wrong);
    }
  });

  test('the browser shows them as projects', () {
    for (final ext in foreignExtensions) {
      expect(kindOfFile('Song.${ext.toUpperCase()}'), EntryKind.project);
    }
  });

  group('opening', () {
    late L10n l;
    late ProviderContainer c;
    late FakeEngineApi engine;
    FileKind? asked;

    Future<ProjectActions> start(WidgetTester tester, {String? picked, String lang = 'en'}) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await prepareAssets(tester);
      engine = FakeEngineApi();
      asked = null;
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang),
          engine: engine,
          extraOverrides: [
            foreignReaderProvider.overrideWithValue(
              (path, {required mediaDir}) async =>
                  readForeignProjectSync(path, mediaDir: p.join(dir.path, 'media'), libraries: const []),
            ),
            presetReaderProvider.overrideWithValue((path) async => readForeignPresetSync(path, libraries: const [])),
            openFileDialogProvider.overrideWithValue((kind, {initialDirectory}) async {
              asked = kind;
              return picked;
            }),
          ],
        ),
      );
      await settleAll(tester);
      final ctx = tester.element(find.byType(HintBar));
      l = L10n.of(ctx);
      c = ProviderScope.containerOf(ctx);
      return ProjectActions(ctx, ctx as WidgetRef);
    }

    testWidgets('a song becomes a new project, and what changed is told', (tester) async {
      final path = write('My Tune.mmp', lmmsFile());
      final actions = await start(tester, picked: path);
      final done = actions.open();
      await tester.pumpAndSettle();
      expect(asked!.extensions, containsAll(['mm6', ...foreignExtensions]));

      expect(find.text(l.importTitle('LMMS').toUpperCase()), findsOneWidget);
      expect(find.text(l.importReplaced), findsOneWidget);
      expect(find.text(l.importSound), findsOneWidget);
      expect(find.text(l.importDropped), findsNothing);
      final doc = c.read(documentProvider);
      expect((doc.path, doc.name, doc.dirty), (null, 'My Tune', true));
      expect(c.read(recentProjectsProvider), isEmpty, reason: 'only our own projects open again by themselves');
      expect([for (final x in c.read(projectProvider).channels) x.name], containsAll(['Kick', 'Bass']));
      expect(c.read(transportProvider).tempo, 100);
      expect(c.read(transportProvider).songMode, isTrue);
      expect(c.read(appNoticeProvider)?.text, l.importDone('My Tune', 'LMMS'));
      final bass = c.read(projectProvider).arrangement.clips.firstWhere((x) => x.kind == ClipKind.automation);
      expect(bass.name, 'Bass · ${l.csVolume}');

      await tester.tap(find.text(l.dialogOk));
      await tester.pumpAndSettle();
      // Then the sound that is not here.
      expect(find.text(l.missingTitle.toUpperCase()), findsOneWidget);
      expect(find.textContaining('voice.wav'), findsOneWidget);
      await tester.tap(find.text(l.dialogOk));
      await tester.pumpAndSettle();
      await done;
    });

    testWidgets('a locked or damaged file leaves the project alone', (tester) async {
      final actions = await start(tester);
      final before = c.read(projectProvider);
      final locked = FlpFile(licensed: false, tempo: 99999)..channel(0);
      for (final (path, text) in [
        (write('trial.flp', locked.take()), l.importErrLocked('trial.flp', 'FL Studio')),
        (write('bad.als', [1, 2, 3]), l.importErrUnreadable('bad.als', 'Ableton Live')),
        (p.join(dir.path, 'gone.rpp'), l.docErrNotFound(p.join(dir.path, 'gone.rpp'))),
      ]) {
        final done = actions.open(path);
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        await tester.tap(find.text(l.dialogOk));
        await tester.pumpAndSettle();
        await done;
      }
      expect(c.read(projectProvider), same(before));
      expect(c.read(documentProvider), const DocumentState());
    });

    testWidgets('the engine measures sounds that do not say how long they are', (tester) async {
      write('loop.mp3', [1, 2, 3]);
      final flp = FlpFile()
        ..channel(0, type: 4, name: 'Loop', sample: 'loop.mp3')
        ..bytes(0xD7, [
          ...i32(List.filled(24, 0)),
          ...[0x00, 0x00, 0xC0, 0x43],
          ...i32([0, 0, 1]),
        ])
        ..playlist([(0, 384, 0, 0)]);
      final actions = await start(tester);
      engine.loadedSeconds = 4;
      final done = actions.open(write('a.flp', flp.take()));
      await tester.pumpAndSettle();
      await done;
      final clip = c.read(projectProvider).arrangement.clips.single;
      expect((clip.mode, clip.timeRatio), (StretchMode.stretch, 0.5));
      expect(find.text(l.importTitle('FL Studio').toUpperCase()), findsNothing, reason: 'nothing to tell');
    });

    testWidgets('a project in a ZIP file, and a song of FL Studio Mobile', (tester) async {
      final actions = await start(tester);
      final flp = FlpFile()
        ..channel(0, name: 'Hit', sample: 'hit.wav')
        ..pattern(1, 'Beat', [(0, 0, 60, 0)])
        ..playlist([(0, 384, 20481, 0)]);
      final zip = write('Night Drive.zip', zipOf({'p/x.flp': flp.take(), 'p/hit.wav': wavOf(1)}));
      var done = actions.open(zip);
      await tester.pumpAndSettle();
      await done;
      expect(c.read(documentProvider).name, 'Night Drive');
      final hit = c.read(projectProvider).channels.single;
      expect(hit.name, 'Hit');
      expect(File(hit.filePath!).existsSync(), isTrue, reason: 'unpacked with the project');
      expect(p.isWithin(p.join(dir.path, 'media'), hit.filePath!), isTrue);
      expect(c.read(appNoticeProvider)?.text, l.importDone('Night Drive', 'FL Studio'));

      write('voice.wav', wavOf(3));
      done = actions.open(write('Pocket.flm', mobileFile()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.docDontSave));
      await tester.pumpAndSettle();
      expect(find.text(l.importTitle('FL Studio Mobile').toUpperCase()), findsOneWidget);
      await tester.tap(find.text(l.dialogOk));
      await tester.pumpAndSettle();
      await done;
      expect(c.read(transportProvider).tempo, 90);
    });

    testWidgets('a ZIP file with nothing to open says so', (tester) async {
      final actions = await start(tester);
      for (final (path, text) in [
        (
          write(
            'pics.zip',
            zipOf({
              'a.png': const [1],
            }),
          ),
          l.importErrEmptyZip('pics.zip'),
        ),
        (p.join(dir.path, 'gone.zip'), l.docErrNotFound(p.join(dir.path, 'gone.zip'))),
      ]) {
        final done = actions.open(path);
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        await tester.tap(find.text(l.dialogOk));
        await tester.pumpAndSettle();
        await done;
      }
    });

    testWidgets('presets are added to the open project', (tester) async {
      final actions = await start(tester);
      final pn = c.read(projectProvider.notifier);
      final before = c.read(projectProvider);
      final first = before.channels.first.id;
      c.read(rackViewProvider.notifier).select(first);
      final synth = FlpFile()..preset('3x Osc', 'Warm Pad', instrument: true);
      Future<void> open(String path) async {
        final done = actions.open(path);
        await tester.pumpAndSettle();
        await done;
        await tester.pumpAndSettle();
      }

      await open(write('Warm Pad.fst', synth.take()));
      var now = c.read(projectProvider);
      expect(now.channels, hasLength(before.channels.length + 1));
      expect(now.channels[1].name, 'Warm Pad');
      expect(c.read(rackViewProvider).selected, {now.channels[1].id});
      expect(c.read(appNoticeProvider)?.text, '${l.presetChannel('Warm Pad')} ${l.presetNear}');
      expect(c.read(documentProvider).dirty, isTrue);
      pn.undo();
      expect(c.read(projectProvider).channels, hasLength(before.channels.length), reason: 'one undo step');

      // An insert nobody touched takes the levels of the preset too.
      c.read(mixerSelectionProvider.notifier).select(2);
      final rack = FlpFile()
        ..mixer(
          [
            (
              name: 'Vocals',
              to: const {},
              slots: [
                ('Fruity Soft Clipper', i32([100, 160])),
                ('Fruity Reeverb 2', const <int>[]),
              ],
            ),
          ],
          [(192, 0x2000, 6400)],
        );
      final file = write('Vocals.fst', rack.take());
      await open(file);
      now = c.read(projectProvider);
      expect(now.mixer[2].name, 'Vocals');
      expect([for (final x in now.mixer[2].slots.nonNulls) x.spec.name], ['Ceiling', 'Nave']);
      expect(now.mixer[2].volume, lessThan(unityVolume));
      expect(c.read(appNoticeProvider)?.text, startsWith(l.presetEffects('2', 'Vocals')));

      // The second time there is something: levels stay, slots fill up.
      for (var i = 0; i < 4; i++) {
        pn.setInsertVolume(2, 0.5);
        await open(file);
      }
      expect(c.read(projectProvider).mixer[2].volume, 0.5);
      expect(c.read(projectProvider).mixer[2].effectCount, fxSlotCount);
      unawaited(actions.open(file));
      await tester.pumpAndSettle();
      expect(find.textContaining(l.presetNoRoom('2', 'Vocals')), findsOneWidget);
      await tester.tap(find.text(l.dialogOk));
      await tester.pumpAndSettle();
      final ids = [for (final x in c.read(projectProvider).mixer[2].slots.nonNulls) x.id];
      expect(ids.toSet(), hasLength(ids.length));
      expect(c.read(projectProvider).nextId, greaterThan(ids.reduce((a, b) => a > b ? a : b)));
    });

    testWidgets('a preset that cannot be read or used', (tester) async {
      final actions = await start(tester);
      final before = c.read(projectProvider);
      for (final (path, text) in [
        (write('bad.fst', const [1, 2, 3]), l.presetErrUnreadable('bad.fst')),
        (write('empty.fst', FlpFile().take()), l.presetNothing('empty.fst')),
        (p.join(dir.path, 'gone.fst'), l.docErrNotFound(p.join(dir.path, 'gone.fst'))),
      ]) {
        final done = actions.open(path);
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        await tester.tap(find.text(l.dialogOk));
        await tester.pumpAndSettle();
        await done;
      }
      expect(c.read(projectProvider), same(before));
    });

    testWidgets('a score comes in like a MIDI file', (tester) async {
      final actions = await start(tester);
      final before = c.read(projectProvider);
      final score = FlpFile()..pattern(1, 'x', [(0, 96, 60, 0), (96, 96, 64, 0)]);
      final done = actions.open(write('Chords.fsc', score.take()));
      await settleAll(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pumpAndSettle();
      expect(find.text(l.scoreImportTitle.toUpperCase()), findsOneWidget);
      await tester.tap(find.text(l.midiImport));
      await tester.pumpAndSettle();
      await done;
      final now = c.read(projectProvider);
      expect(now.channels, hasLength(before.channels.length + 1));
      expect(now.patterns.last.name, 'Chords');
      expect(now.patterns.last.notes.values.single, hasLength(2));
      expect(c.read(projectProvider.notifier).history.undoLabel, l.histImportScore);
    });

    testWidgets('what only its own program can read: the way over is shown', (tester) async {
      final actions = await start(tester, picked: null);
      for (final program in ClosedProgram.values) {
        final ext = closedExtensions.firstWhere((x) => ClosedProgram.of('a.$x') == program);
        final done = actions.open(p.join(dir.path, 'Song.$ext'));
        await tester.pumpAndSettle();
        expect(find.text(l.closedTitle(program.title).toUpperCase()), findsOneWidget);
        expect(find.text('Song.$ext'), findsOneWidget);
        for (final step in bringOverSteps(l, program)) {
          expect(find.text(step), findsOneWidget);
        }
        asked = null;
        await tester.tap(find.text(l.closedChoose));
        await tester.pumpAndSettle();
        await done;
        expect(asked!.extensions, containsAll(['dawproject', 'mid']), reason: 'asks for what it exported');
      }
    });

    testWidgets('every remark has its text, in Persian too', (tester) async {
      await start(tester, lang: 'fa');
      final ctx = tester.element(find.byType(HintBar));
      unawaited(
        showImportReport(ctx, 'x', (
          program: ForeignProgram.flStudio,
          remarks: [
            for (final kind in RemarkKind.values) (kind: kind, name: '12', by: kind == RemarkKind.sound ? 'kick' : ''),
          ],
          missing: const [],
        )),
      );
      await tester.pumpAndSettle();
      for (final text in [
        l.importMissingPlugin, l.importFreshPlugin, l.importReplaced, l.importSound, l.importDropped, //
        l.importAutomation, l.importSignature, l.importSession, l.importMerged, l.importMergedText('۱۲', '۳۲'),
      ]) {
        expect(find.text(text), text == l.importSession ? findsNWidgets(2) : findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
