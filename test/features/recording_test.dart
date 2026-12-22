import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/engine/audio_input.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/recording/recording_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

/// 120 BPM at 48 kHz: 0.04 ticks per frame.
const double sr = 48000;

RecordedRegion region(double tickStart, double tickEnd, {double frameStart = 0}) => RecordedRegion(
  frameStart: frameStart,
  tickStart: tickStart,
  frameEnd: frameStart + (tickEnd - tickStart) / 0.04,
  tickEnd: tickEnd,
);

RecordedTake take(
  List<RecordedRegion> regions, {
  List<(int, String)> files = const [(3, r'C:\Rec\Take 001 - Insert 03.wav')],
  double latency = 0.02,
  int lostFrames = 0,
  String? error,
}) => RecordedTake(
  files: [for (final (insert, path) in files) RecordedFileInfo(insert: insert, path: path, channels: 1)],
  regions: regions,
  sampleRate: sr.toInt(),
  frames: 480000,
  latency: latency,
  lostFrames: lostFrames,
  error: error,
);

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  Future<void> setUpContainer({Map<String, Object> prefs = const {}}) async {
    final p = await testPrefs();
    for (final e in prefs.entries) {
      switch (e.value) {
        case final String v:
          await p.setString(e.key, v);
        case final bool v:
          await p.setBool(e.key, v);
        case final double v:
          await p.setDouble(e.key, v);
      }
    }
    engine = FakeEngineApi();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(p),
        engineApiProvider.overrideWithValue(engine),
        appDirsProvider.overrideWithValue(testDirs),
      ],
    );
    addTearDown(c.dispose);
    // Sample loads the sync starts finish before the container goes.
    addTearDown(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    c.read(transportProvider);
    c.listen(engineSyncProvider, (_, _) {});
    c.listen(recordingProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Arrangement arr() => c.read(projectProvider).arrangement;
  L10n l() => lookupL10n(const Locale('en'));

  group('placing takes', () {
    test('a take lands on a new track of its insert, shifted by the round trip', () async {
      await setUpContainer();
      final before = arr().tracks.length;
      pn().addRecordedTakes(
        [
          take([region(1920, 5760, frameStart: 48000)]),
        ],
        offsetSecs: 0.005,
        tempo: 120,
      );
      final a = arr();
      expect(a.tracks.length, before + 1);
      final track = a.tracks.last;
      expect((track.insert, track.name), (3, l().mixInsertN('3')));
      final clip = a.clips.single;
      expect(clip.isAudio, isTrue);
      expect((clip.trackId, clip.start, clip.length), (track.id, 1920, 3840));
      expect(clip.sampleId, r'file:C:\Rec\Take 001 - Insert 03.wav');
      // 48000 frames into the file, plus 20 ms measured, plus 5 ms manual.
      expect(clip.sourceOffset, closeTo(1.025, 1e-9));
      expect(clip.name, l().recTakeName(l().mixInsertN('3'), '1'));
      expect(pn().history.undoLabel, l().histRecordAudio);
      pn().undo();
      expect(arr().clips, isEmpty);
      expect(arr().tracks.length, before);
    });

    test('a track that plays through the insert is reused', () async {
      await setUpContainer();
      final id = arr().tracks[1].id;
      pn().setTrackInsert(id, 5);
      pn().addRecordedTakes([
        take([region(0, 3840)], files: [(5, 'a.wav')], latency: -1),
      ], tempo: 120);
      final clip = arr().clips.single;
      expect(clip.trackId, id);
      expect(clip.sourceOffset, 0, reason: 'unknown latency counts as none');
    });

    test('loop passes stack up; the latest plays where it exists', () async {
      await setUpContainer();
      pn().addRecordedTakes([
        take([region(0, 3840), region(0, 3840, frameStart: 96000), region(0, 1000, frameStart: 192000)]),
      ], tempo: 120);
      final clips = arr().clips;
      String name(int n) => l().recTakeName(l().mixInsertN('3'), '$n');
      // Pass 1 under pass 2; the partial pass 3 replaces the start of pass 2.
      expect(
        [for (final c in clips) (c.name, c.start, c.end, c.muted)],
        unorderedEquals([
          (name(1), 0, 3840, true),
          (name(2), 0, 1000, true),
          (name(2), 1000, 3840, false),
          (name(3), 0, 1000, false),
        ]),
      );
      // The right part of pass 2 starts 1000 ticks (0.52 s at 120 BPM) later in its file.
      final right = clips.singleWhere((c) => c.start == 1000);
      expect(right.sourceOffset, closeTo(2.02 + 1000 / 960 * 0.5, 1e-9));
    });

    test('punching in replaces just the covered part of an earlier take', () async {
      await setUpContainer();
      pn().addRecordedTakes([
        take([region(0, 7680)], files: [(3, 'long.wav')]),
      ], tempo: 120);
      pn().addRecordedTakes([
        take([region(3840, 5760, frameStart: 96000)], files: [(3, 'punch.wav')]),
      ], tempo: 120);
      final clips = arr().clips;
      expect(
        [for (final c in clips) (c.sampleId, c.start, c.end, c.muted)],
        unorderedEquals([
          ('file:long.wav', 0, 3840, false),
          ('file:long.wav', 3840, 5760, true),
          ('file:long.wav', 5760, 7680, false),
          ('file:punch.wav', 3840, 5760, false),
        ]),
      );
    });

    test('several inserts record side by side; slivers are dropped', () async {
      await setUpContainer();
      pn().addRecordedTakes([
        take([region(960, 4800), region(4800, 4810)], files: [(3, 'x3.wav'), (4, 'x4.wav')]),
      ], tempo: 120);
      final clips = arr().clips;
      expect(clips.length, 2);
      expect({for (final c in clips) c.sampleId}, {'file:x3.wav', 'file:x4.wav'});
      final tracks = {for (final c in clips) arr().trackById(c.trackId)!.insert};
      expect(tracks, {3, 4});
    });

    test('a failed take places nothing but reports the error', () async {
      await setUpContainer();
      engine.pendingTakes.add(take([region(0, 3840)], files: const [], error: 'disk full'));
      engine.telemetryController.add(FakeEngineApi.frame(0, playing: false, takesReady: 1));
      await Future<void>.delayed(Duration.zero);
      expect(arr().clips, isEmpty);
      expect(c.read(appNoticeProvider)?.text, l().recWriteError('disk full'));
    });
  });

  group('controller', () {
    test('finished takes are collected from telemetry, with the manual offset', () async {
      await setUpContainer(prefs: {'input.offsetMs': -10.0});
      engine.pendingTakes.add(take([region(0, 3840, frameStart: 4800)], latency: 0.03));
      engine.telemetryController.add(FakeEngineApi.frame(100, takesReady: 1));
      await Future<void>.delayed(Duration.zero);
      final clip = arr().clips.single;
      expect(clip.sourceOffset, closeTo(0.1 + 0.03 - 0.01, 1e-9));
      // Nothing waiting: nothing happens.
      engine.telemetryController.add(FakeEngineApi.frame(200));
      await Future<void>.delayed(Duration.zero);
      expect(arr().clips.length, 1);
      expect(c.read(appNoticeProvider)?.text, isNull);
    });

    test('audio lost while saving is placed but reported', () async {
      await setUpContainer();
      engine.pendingTakes.add(take([region(0, 3840)], lostFrames: 2400));
      engine.telemetryController.add(FakeEngineApi.frame(100, takesReady: 1));
      await Future<void>.delayed(Duration.zero);
      expect(arr().clips, hasLength(1));
      expect(c.read(appNoticeProvider)?.text, contains('50 ms'));
    });

    test('the record filter and punch (the loop range) reach the engine', () async {
      await setUpContainer();
      expect(engine.capture, (audio: true, punchStart: null, punchEnd: null));
      expect(engine.recorderConfig?.$1, testDirs.recordings);
      final t = c.read(transportProvider.notifier);
      t.togglePunch();
      await Future<void>.delayed(Duration.zero);
      expect(engine.capture.punchStart, isNull, reason: 'no loop range yet');
      pn().setLoopRange(3840, 7680);
      await Future<void>.delayed(Duration.zero);
      expect(engine.capture, (audio: true, punchStart: 3840.0, punchEnd: 7680.0));
      t.toggleRecordAudio();
      await Future<void>.delayed(Duration.zero);
      expect(engine.capture, (audio: false, punchStart: 3840.0, punchEnd: 7680.0));
      await c.read(audioInputProvider.notifier).setFolder(r'D:\Takes');
      await Future<void>.delayed(Duration.zero);
      expect(engine.recorderConfig?.$1, r'D:\Takes');
    });

    test('the input opens while an insert has one, and follows the chosen device', () async {
      await setUpContainer();
      expect(engine.calls.where((x) => x.startsWith('input')), ['inputClose']);
      pn().setInsertInput(3, 0, 1);
      await Future<void>.delayed(Duration.zero);
      expect(engine.calls.last, 'inputOpen:');
      expect(c.read(audioInputProvider).open, isTrue);
      expect(engine.insertInputs[3], (0, 1, false, false));
      await c.read(audioInputProvider.notifier).selectDevice('fake:in');
      expect(engine.calls.last, 'inputOpen:fake:in');
      await c.read(audioInputProvider.notifier).disable();
      expect(engine.calls.last, 'inputClose');
      await c.read(audioInputProvider.notifier).selectDevice(null);
      expect(engine.calls.last, 'inputOpen:');
      pn().setInsertInput(3, -1, 1);
      await Future<void>.delayed(Duration.zero);
      expect(engine.calls.last, 'inputClose');
      expect(engine.insertInputs[3], (-1, -1, false, false));
    });

    test('arm and monitor reach the engine; removing the input disarms', () async {
      await setUpContainer();
      pn().setInsertInput(2, 1, -1);
      pn().toggleInsertArm(2);
      pn().toggleInsertMonitor(2);
      expect(engine.insertInputs[2], (1, -1, true, true));
      pn().setInsertInput(2, -1, -1);
      final ins = c.read(projectProvider).mixer[2];
      expect((ins.arm, ins.monitor), (false, false));
      expect(engine.insertInputs[2], (-1, -1, false, false));
    });

    test('recording with an input but nothing armed says so', () async {
      await setUpContainer();
      pn().setInsertInput(2, 0, -1);
      await Future<void>.delayed(Duration.zero);
      final t = c.read(transportProvider.notifier);
      t.setSongMode(true);
      t.toggleRecord();
      t.togglePlay();
      await Future<void>.delayed(Duration.zero);
      expect(c.read(appNoticeProvider)?.text, l().recNoArmed);
      t.stop();
      c.read(appNoticeProvider.notifier).clear();
      pn().toggleInsertArm(2);
      engine.inputError = 'device lost';
      await c.read(audioInputProvider.notifier).selectDevice('fake:in');
      t.toggleRecord(); // stop disarmed recording
      t.togglePlay();
      await Future<void>.delayed(Duration.zero);
      expect(c.read(appNoticeProvider)?.text, l().recInputClosed);
      t.stop();
    });
  });

  group('mixer strip', () {
    testWidgets('the input menu, arm and monitor switch the insert', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = FakeEngineApi();
      await prepareAssets(tester);
      await tester.pumpWidget(testApp(await testPrefs(), engine: fake));
      await settleAll(tester);
      final cc = ProviderScope.containerOf(tester.element(find.byType(MixerPanel)));
      final ll = L10n.of(tester.element(find.byType(MixerPanel)));
      Finder strip(int i) => find.byWidgetPredicate((w) => w is MixerStrip && w.index == i);
      Finder button(String hint) =>
          find.descendant(of: strip(4), matching: find.byWidgetPredicate((w) => w is Mm6Button && w.hint == hint));

      // No input yet: arm and monitor are off limits.
      expect(tester.widget<Mm6Button>(button(ll.mixArmHint)).onPressed, isNull);
      await tester.tap(button(ll.mixInputHint));
      await tester.pumpAndSettle();
      await tester.tap(find.text(ll.mixInputStereo('1', '2')).last);
      await tester.pumpAndSettle();
      final ins = cc.read(projectProvider).mixer[4];
      expect((ins.inputLeft, ins.inputRight), (0, 1));
      expect(find.descendant(of: strip(4), matching: find.text('1–2')), findsOneWidget);
      await tester.tap(button(ll.mixArmHint));
      await tester.tap(button(ll.mixMonitorHint));
      await tester.pump();
      expect(fake.insertInputs[4], (0, 1, true, true));
      expect(tester.widget<Mm6Button>(button(ll.mixArmHint)).selected, isTrue);
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
