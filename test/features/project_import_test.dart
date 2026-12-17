import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/notice.dart';
import 'package:music_maker_6/core/settings/app_settings.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/features/automation/target_name.dart';
import 'package:music_maker_6/features/browser/browser_model.dart';
import 'package:music_maker_6/features/project/document.dart';
import 'package:music_maker_6/features/project/project_actions.dart';
import 'package:music_maker_6/features/project/project_import.dart';
import 'package:music_maker_6/features/transport/transport_state.dart';
import 'package:music_maker_6/features/workspace/hint_bar.dart';
import 'package:music_maker_6/l10n/app_localizations.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/project_notifier.dart';
import 'package:music_maker_6/services/file_dialogs.dart';
import 'package:music_maker_6/services/import/draft.dart';
import 'package:music_maker_6/services/import/foreign_project.dart';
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
        readForeignProjectSync(path, libraries: const []);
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
      final read = await readForeignProject(write('a.flp', flp.take()));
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
            foreignReaderProvider.overrideWithValue((path) async => readForeignProjectSync(path, libraries: const [])),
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
