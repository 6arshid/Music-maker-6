// The whole way with the real app, the real engine and the real audio
// device: make a pattern, play it, export it, listen to the file.
//
//   flutter test integration_test -d windows
//
// Or as a program, which writes what came out to a file and closes:
//
//   flutter build windows --debug -t integration_test/app_test.dart
//   $env:MM6_TEST_OUT = 'C:\temp\result.json'
//   build\windows\x64\runner\Debug\edner_records_6.exe
//
// Settings and files of the user are not touched, and the master is muted
// while it plays. The test with plug-ins needs `cargo test` before it.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/audio_device.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/features/channel_rack/channel_rack.dart';
import 'package:edner_records_6/features/plugins/plugin_install.dart';
import 'package:edner_records_6/features/plugins/plugin_library.dart';
import 'package:edner_records_6/features/plugins/plugin_state.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/export_dialog.dart';
import 'package:edner_records_6/features/project/project_actions.dart';
import 'package:edner_records_6/features/project/project_lifecycle.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/plugin_installer.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers/wav.dart';
import 'explorer_drop.dart';

/// Our test plug-ins, which `cargo test` builds in native/mm6_engine;
/// `MM6_TEST_CLAP` can name another place.
final testPlugin = Platform.environment['MM6_TEST_CLAP'] ?? 'native/mm6_engine/target/debug/examples/mm6_test_clap.dll';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final resultFile = Platform.environment['MM6_TEST_OUT'];

  late Directory tmp;
  late AppDirs dirs;
  late EngineApi engine;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('mm6_integration');
    dirs = AppDirs(support: p.join(tmp.path, 's'), cache: p.join(tmp.path, 'c'), documents: p.join(tmp.path, 'd'));
    engine = await RustEngineApi.load();
  });

  tearDownAll(() async {
    await engine.audioStop();
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // Still in use: the system cleans its temporary folder.
    }
    if (resultFile == null) return;
    File(resultFile).writeAsStringSync(
      const JsonEncoder.withIndent('  ')
          .convert({for (final MapEntry(:key, :value) in binding.results.entries) key: '$value'}),
      flush: true,
    );
    Future<void>.delayed(const Duration(seconds: 1), () => exit(0));
  });

  /// Starts the app; gives its providers and texts.
  Future<(ProviderContainer, L10n)> start(WidgetTester tester) async {
    expect(engine.info, isNotNull, reason: 'the engine did not load: ${engine.loadError}');
    SharedPreferences.setMockInitialValues({'settings.language': 'en', 'settings.theme': 'dark', 'guide.seen': true});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(engine),
        startupTasksProvider.overrideWithValue(false),
        appDirsProvider.overrideWithValue(dirs),
        pluginTargetsProvider.overrideWithValue(PluginTargets(p.join(tmp.path, 'Installed'))),
      ],
    );
    addTearDown(c.dispose);
    await c.read(audioDeviceProvider.notifier).startSaved();
    // Keys work, although the window may be behind others.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const Mm6App()));
    await tester.pumpAndSettle();
    return (c, L10n.of(tester.element(find.byType(HintBar))));
  }

  /// Pumps until [done]; fails after [limit].
  Future<void> until(
    WidgetTester tester,
    String what,
    bool Function() done, {
    Duration limit = const Duration(seconds: 20),
  }) async {
    final watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > limit) fail('waited ${limit.inSeconds} s for: $what');
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Exports with the dialog, as [name]; gives the sound of the file.
  Future<WavAudio> export(WidgetTester tester, L10n l, String name) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(ExportDialog), findsAny);
    await tester.enterText(find.byType(EditableText).last, name);
    await tester.pump();
    await tester.ensureVisible(find.text(l.exportStart));
    await tester.tap(find.text(l.exportStart));
    await tester.pump();
    final file = File(p.join(dirs.exports, '$name.wav'));
    await until(
      tester,
      'the export of $name',
      () => engine.exportStatus().phase == ExportPhase.done,
      limit: const Duration(minutes: 2),
    );
    final report = engine.exportStatus();
    expect(report.silent, isFalse);
    expect(report.clipped, isFalse);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ExportDialog), findsNothing);
    return WavAudio.read(file.path);
  }

  testWidgets('a pattern is made, played and exported', (tester) async {
    final (c, l) = await start(tester);
    final pn = c.read(projectProvider.notifier);
    Project project() => c.read(projectProvider);

    // A beat, with the mouse.
    Future<void> step(int row, int step) async {
      final steps = find.byType(StepRow).at(row);
      final w = tester.widget<StepRow>(steps).cellWidth;
      await tester.tapAt(tester.getTopLeft(steps) + Offset(w * (step + 0.5), tester.getSize(steps).height / 2));
      await tester.pump();
    }

    for (final s in [0, 4, 8, 12]) {
      await step(0, s);
    }
    for (final s in [4, 12]) {
      await step(1, s);
    }
    final kick = project().channels.first;
    expect([for (final n in project().pattern.notesOf(kick.id)) n.start ~/ stepTicks], [0, 4, 8, 12]);
    expect(project().pattern.notesOf(project().channels[1].id), hasLength(2));

    // It plays: the position moves, and the kick is heard on its insert.
    // Someone may be sitting in front of this computer, so the master is
    // muted.
    pn
      ..setParams(kick.id, (x) => x.copyWith(insert: 1))
      ..setInsertVolume(masterInsert, 0);
    await tester.pump();
    await until(tester, 'the engine to know the project', () => c.read(engineSyncProvider).settled);
    expect(c.read(audioDeviceProvider).running, isTrue, reason: 'no audio output on this computer');
    var loudest = 0.0, master = 0.0, furthest = 0.0;
    final sub = c.listen(telemetryProvider, (_, next) {
      final f = next.value;
      if (f == null || !f.playing) return;
      if (f.positionTicks > furthest) furthest = f.positionTicks;
      // The fader glides down within the first moment.
      if (f.positionTicks > ppq / 2 && f.meters[0] > master) master = f.meters[0];
      if (f.meters[4] > loudest) loudest = f.meters[4];
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await until(tester, 'half a bar of playback', () => furthest > 2 * ppq && loudest > 0);
    expect(c.read(transportProvider).playing, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await until(tester, 'playback to stop', () => !c.read(transportProvider).playing);
    sub.close();
    expect(loudest, greaterThan(0.05));
    expect(master, lessThan(0.001), reason: 'muted');

    // And into a file.
    pn.setInsertVolume(masterInsert, unityVolume);
    await tester.pump();
    final wav = await export(tester, l, 'Beat');
    expect(wav.seconds, inInclusiveRange(1.8, 12), reason: 'a bar at 130 BPM and what rings on');
    expect(wav.peak, inInclusiveRange(0.1, 0.9999), reason: 'neither silent nor clipped');
    // A kick on each beat, and nearly nothing just before the second one.
    final beat = 60 / c.read(transportProvider).tempo;
    for (var k = 0; k < 4; k++) {
      expect(wav.rmsDb(k * beat, k * beat + 0.1), greaterThan(-30), reason: 'beat ${k + 1}');
    }
  });

  testWidgets('a file dragged from Explorer becomes a channel', (tester) async {
    final (c, _) = await start(tester);
    final file = p.join(dirs.exports, 'Beat.wav');
    expect(File(file).existsSync(), isTrue, reason: 'made by the test before this one');
    final before = c.read(projectProvider).channels.length;
    final rack = tester.getRect(find.byType(ChannelRack));
    final at = Offset(rack.center.dx, rack.bottom - 12) * tester.view.devicePixelRatio;
    final outside = tester.getCenter(find.byType(HintBar)) * tester.view.devicePixelRatio;

    final drag = ExplorerDrag(file);
    addTearDown(drag.dispose);
    // The app's answer comes a moment after Windows has asked.
    drag.enter(outside);
    await tester.pump(const Duration(milliseconds: 100));
    expect(drag.over(outside), 0, reason: 'nothing there takes a sound');
    drag.over(at);
    await tester.pump(const Duration(milliseconds: 100));
    expect(drag.over(at), ExplorerDrag.copy);
    expect(drag.drop(at), ExplorerDrag.copy);
    await until(tester, 'the new channel', () => c.read(projectProvider).channels.length > before);
    expect(c.read(projectProvider).channels.last.name, 'Beat');
  }, skip: !Platform.isWindows);

  testWidgets('a plug-in is found, played, saved and opened again', (tester) async {
    final (c, l) = await start(tester);
    final pn = c.read(projectProvider.notifier);
    final folder = Directory(p.join(tmp.path, 'Plug-ins'))..createSync();
    File(testPlugin).copySync(p.join(folder.path, 'Test.clap'));
    // Not a plug-in: it must only be reported.
    File(p.join(folder.path, 'Broken.clap')).writeAsStringSync('nothing');
    final library = c.read(pluginLibraryProvider.notifier)..addFolder(folder.path);
    final scan = library.scan();
    await until(tester, 'the scan', () => !c.read(pluginLibraryProvider).scanning);
    await scan;
    final lib = c.read(pluginLibraryProvider);
    expect(lib.failed.map((f) => p.basename(f.path)), contains('Broken.clap'));
    InstalledPlugin named(String id) => lib.plugins.singleWhere((x) => x.ref.id == id);

    // An instrument into an effect.
    final ch = pn.addInstrumentChannel(Instrument.plugin(named('mm6.test.tone').toUse()), 'Tone');
    final fx = pn.addPluginEffect(1, 0, named('mm6.test.gain').toUse());
    final chKey = channelPluginKey(ch), fxKey = effectPluginKey(fx);
    pn
      ..setParams(ch, (x) => x.copyWith(insert: 1))
      ..setStep(ch, 0, true);
    bool ready() => [chKey, fxKey].every(
      (k) => c.read(pluginViewsProvider)[k]?.status == PluginStatus.ready && c.read(pluginParamsProvider)[k] != null,
    );
    await until(tester, 'the plug-ins to start', ready);
    final gain = c.read(pluginParamsProvider)[fxKey]!.singleWhere((x) => x.name == 'Gain').id;

    final loud = await export(tester, l, 'Plug-in 1');
    engine.setPluginParam(fxKey, gain, 0.25);
    Future<double> value() async => (await tester.runAsync(() => engine.pluginValues(fxKey, [gain])))!.single.value;
    while (await value() != 0.25) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final quiet = await export(tester, l, 'Plug-in 2');
    expect(engine.exportStatus().skippedPlugins, isEmpty);
    expect(quiet.peak / loud.peak, closeTo(0.25, 0.01));

    // Its own window, behind the others.
    expect(c.read(pluginViewsProvider)[fxKey]!.hasWindow, isTrue);
    await tester.runAsync(() => engine.openPluginWindow(fxKey, title: 'Test', dark: true, activate: false));
    await until(tester, 'the window', () => c.read(pluginViewsProvider)[fxKey]!.windowOpen);
    engine.closePluginWindow(fxKey);
    await until(tester, 'the window to close', () => !c.read(pluginViewsProvider)[fxKey]!.windowOpen);

    // The settings travel with the project.
    final file = p.join(tmp.path, 'Plug-in.mm6');
    await tester.runAsync(() => c.read(documentProvider.notifier).saveTo(file));
    pn.newProject();
    await until(tester, 'the plug-ins to go', () => engine.pluginViews().isEmpty);
    await tester.runAsync(() => c.read(documentProvider.notifier).open(file));
    await tester.pump();
    await until(tester, 'the plug-ins to start again', ready);
    expect(await value(), 0.25);
    final again = await export(tester, l, 'Plug-in 3');
    expect(again.peak, closeTo(quiet.peak, 1e-4));
    pn.newProject();
    await until(tester, 'the plug-ins to go', () => engine.pluginViews().isEmpty);
  }, skip: !Platform.isWindows || !File(testPlugin).existsSync());

  testWidgets('VST plug-ins are installed, and a song of another program plays through them', (tester) async {
    final (c, l) = await start(tester);
    final context = tester.element(find.byType(HintBar));
    final ref = context as WidgetRef;
    final made = p.dirname(testPlugin);
    // Plug-ins the way they are downloaded.
    final zip = File(p.join(tmp.path, 'Download.zip'))
      ..writeAsBytesSync(
        ZipEncoder().encode(
          Archive()
            ..addFile(ArchiveFile.bytes('Test/Test.vst3', File(p.join(made, 'mm6_test_vst3.dll')).readAsBytesSync()))
            ..addFile(ArchiveFile.bytes('Test/Test64.dll', File(p.join(made, 'mm6_test_vst2.dll')).readAsBytesSync()))
            ..addFile(ArchiveFile.string('Test/Read me.txt', 'Hello')),
        ),
      );
    c.read(pluginLibraryProvider.notifier).addFolder(c.read(pluginTargetsProvider).root);
    var installed = false;
    unawaited(installPlugins(context, ref, [zip.path]).whenComplete(() => installed = true));
    await until(tester, 'the installation', () => installed, limit: const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect({for (final x in c.read(pluginLibraryProvider).plugins) x.ref.format}, containsAll(['vst3', 'vst2']));

    // A track with the VST3 instrument and the VST2 effect.
    final song = File(p.join(tmp.path, 'Other.rpp'))
      ..writeAsStringSync('''
<REAPER_PROJECT 0.1 "7.0/win64" 1700000000
  TEMPO 120 4 4
  <TRACK {1}
    NAME Tone
    VOLPAN 1 0 -1 -1 1
    <FXCHAIN
      BYPASS 0 0 0
      <VST "VST3i: Whatever (Maker)" Elsewhere.vst3 0 "" 1{4D6D36546F6E65000000000000000002} ""
      >
      BYPASS 0 0 0
      <VST "VST: Something (Maker)" Elsewhere.dll 0 "" ${0x4D364761}<> ""
      >
    >
    <ITEM
      POSITION 1
      LENGTH 1
      <SOURCE MIDI
        HASDATA 1 960 QN
        E 0 90 3c 64
        E 960 80 3c 00
        E 960 b0 7b 00
      >
    >
  >
>
''');
    var opened = false;
    unawaited(ProjectActions(context, ref).open(song.path).whenComplete(() => opened = true));
    await until(tester, 'the song', () => opened);
    await tester.pumpAndSettle();
    final project = c.read(projectProvider);
    expect([for (final x in project.plugins.values) x.ref.format], unorderedEquals(['vst3', 'vst2']));
    await until(
      tester,
      'the plug-ins to start',
      () => project.plugins.keys.every((k) => c.read(pluginViewsProvider)[k]?.status == PluginStatus.ready),
    );
    final wav = await export(tester, l, 'Imported');
    expect(engine.exportStatus().skippedPlugins, isEmpty);
    expect(wav.rmsDb(0, 0.95), lessThan(-80), reason: 'nothing was placed there');
    expect(wav.rmsDb(1.05, 1.45), greaterThan(-40));
    c.read(projectProvider.notifier).newProject();
    await until(tester, 'the plug-ins to go', () => engine.pluginViews().isEmpty);
  }, skip: !Platform.isWindows || !File(testPlugin).existsSync());

  testWidgets('the sample song opens and exports', (tester) async {
    final (c, l) = await start(tester);
    await tester.tap(find.text(l.menuHelp));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.menuSampleSong));
    await tester.pumpAndSettle();
    expect(c.read(documentProvider).dirty, isFalse);
    final wav = await export(tester, l, 'Song');
    expect(wav.seconds, inInclusiveRange(80, 90));
    expect(wav.peak, inInclusiveRange(0.3, 0.9999));
    expect(wav.rmsDb(), inInclusiveRange(-22, -11));
  });
}
