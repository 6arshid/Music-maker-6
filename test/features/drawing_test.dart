// What it takes to draw the panels with a project far larger than songs are
// (tool/perf/stress_project.dart). The times themselves are measured by the
// app in tool/perf; these tests keep the work from growing unnoticed. See
// "Drawing" in docs/ARCHITECTURE.md.

import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/knob.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll_state.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../../tool/perf/stress_project.dart';
import '../helpers/test_app.dart';

/// Counts what is drawn on it.
class _CountingCanvas implements Canvas {
  int operations = 0;
  int _saves = 1;

  @override
  int getSaveCount() => _saves;
  @override
  void save() => _saves++;
  @override
  void saveLayer(Rect? bounds, Paint paint) {
    _saves++;
    // A layer of its own costs far more than a shape.
    operations += 50;
  }

  @override
  void restore() => _saves--;
  @override
  void restoreToCount(int count) => _saves = count;
  @override
  void translate(double dx, double dy) {}
  @override
  void scale(double sx, [double? sy]) {}
  @override
  void rotate(double radians) {}
  @override
  void transform(Float64List matrix4) {}

  @override
  dynamic noSuchMethod(Invocation i) => operations++;
}

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    engine = FakeEngineApi();
    await tester.pumpWidget(testApp(await testPrefs(), engine: engine));
    await settleAll(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
  }

  testWidgets('every painter has room, in every panel and window', (tester) async {
    await pumpShell(tester);
    final pn = c.read(projectProvider.notifier)
      ..replace(stressProject(channels: 12, patterns: 6, tracks: 12, clips: 60));
    final ws = c.read(workspaceProvider.notifier);
    final wn = c.read(windowsProvider.notifier);
    // Some effects move all the time, so nothing here waits for rest.
    Future<void> look(String where) async {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull, reason: where);
      void visit(RenderObject o) {
        if (o is RenderCustomPaint && o.size.isEmpty) {
          fail('$where: ${(o.painter ?? o.foregroundPainter).runtimeType} gets ${o.size}');
        }
        o.visitChildren(visit);
      }

      tester.binding.renderViews.single.visitChildren(visit);
    }

    void open(WindowKind kind, int id) => wn
      ..closeAll()
      ..open(kind, id, size: const Size(900, 700), min: const Size(200, 200));

    c.read(rackViewProvider.notifier)
      ..select(c.read(projectProvider).channels[stressLead].id)
      ..showGraph(StepLane.velocity);
    for (final panel in PanelId.values.where((p) => p != PanelId.narration)) {
      ws.show(panel);
      await look(panel.name);
    }
    for (final spec in fxKindSpecs) {
      open(WindowKind.effect, pn.addEffect(1, 0, spec.code));
      await look(spec.name);
      pn.removeEffect(1, 0);
      await look('${spec.name}, just removed');
    }
    for (final i in [
      const Instrument.sampler(),
      Instrument.trio(),
      Instrument.orbit(),
      Instrument.kit(),
      Instrument.soundFont('C:/x.sf2'),
    ]) {
      final id = pn.addInstrumentChannel(i, 'Sound');
      open(WindowKind.channel, id);
      await look(i.kind.name);
      pn.deleteChannels({id});
      await look('${i.kind.name}, just deleted');
      expect(c.read(windowsProvider), isEmpty);
    }
    for (final (kind, window) in [(ClipKind.audio, WindowKind.audio), (ClipKind.automation, WindowKind.automation)]) {
      final id = c.read(projectProvider).arrangement.clips.firstWhere((x) => x.kind == kind).id;
      open(window, id);
      await look(kind.name);
      pn.deleteClips([id]);
      await look('${kind.name}, just deleted');
      expect(c.read(windowsProvider), isEmpty);
    }
  });

  testWidgets('thousands of notes and clips take few drawing operations', (tester) async {
    await pumpShell(tester);
    final p = stressProject();
    c.read(projectProvider.notifier).replace(p);
    final ws = c.read(workspaceProvider.notifier);
    Future<void> expectAtMost(int most, String scene) async {
      await settleAll(tester);
      final canvas = _CountingCanvas();
      tester.binding.renderViews.single.child!.paint(TestRecordingPaintingContext(canvas), Offset.zero);
      expect(canvas.operations, inInclusiveRange(50, most), reason: scene);
    }

    await expectAtMost(3000, 'all panels');

    ws.toggleMaximize(PanelId.playlist);
    await expectAtMost(1000, 'playlist');
    c.read(playlistProvider.notifier).fit(p.arrangement.end, p.arrangement.tracks.length);
    await expectAtMost(4500, '${p.arrangement.clips.length} clips in view');
    ws.toggleMaximize(PanelId.playlist);

    c.read(rackViewProvider.notifier).select(p.channels[stressLead].id);
    ws
      ..show(PanelId.pianoRoll)
      ..toggleMaximize(PanelId.pianoRoll);
    await expectAtMost(1200, 'piano roll');
    c.read(pianoRollProvider.notifier).fit(p.pattern.lengthTicks, low: 30, high: 90);
    await expectAtMost(400, '${p.pattern.notesOf(p.channels[stressLead].id).length} notes in view');
    ws
      ..toggleMaximize(PanelId.pianoRoll)
      ..toggleMaximize(PanelId.channelRack);
    await expectAtMost(2800, 'rack');
    ws
      ..toggleMaximize(PanelId.channelRack)
      ..toggleMaximize(PanelId.mixer);
    await expectAtMost(1300, 'mixer');
  });

  testWidgets('while the song plays only what moves is drawn again', (tester) async {
    await pumpShell(tester);
    final pn = c.read(projectProvider.notifier)..replace(stressProject());
    // Automation moves knobs in the rack; now also a fader and the tempo.
    const bar = 4 * ppq;
    for (final target in [insertTarget(1, 'vol'), tempoTarget, swingTarget]) {
      final id = pn.addAutomationClip(target, 'Moving', 0.2, 0, bar);
      pn.setAutomationPoints(id, const [AutoPoint(0, 0.2), AutoPoint(bar, 0.8)]);
    }
    c.read(transportProvider.notifier)
      ..setSongMode(true)
      ..togglePlay();
    await tester.pump();

    Future<void> frame(int i) async {
      final meters = Float32List.fromList([for (var k = 0; k < mixerInsertCount * 4; k++) 0.1 + (i + k) % 7 * 0.1]);
      engine.telemetryController.add(FakeEngineApi.frame(i * 40.0, meters: meters));
      await tester.pump(const Duration(milliseconds: 16));
    }

    // The play button changes its color first.
    for (var i = 0; i < 60; i++) {
      await frame(i);
    }
    const frames = 12;
    final painted = <String, int>{};
    final rebuilt = <String>{};
    debugOnProfilePaint = (o) {
      if (o is! RenderCustomPaint) return;
      painted.update('${(o.painter ?? o.foregroundPainter).runtimeType}', (n) => n + 1, ifAbsent: () => 1);
    };
    debugOnRebuildDirtyWidget = (e, _) => rebuilt.add('${e.widget.runtimeType}');
    try {
      for (var i = 60; i < 60 + frames; i++) {
        await frame(i);
      }
    } finally {
      debugOnProfilePaint = null;
      debugOnRebuildDirtyWidget = null;
    }
    expect(painted.keys.toSet(), {
      'PlayheadPainter',
      '_LiveSegmentPainter', // the position
      'SegmentPainter', // the tempo
      '_LiveLedPainter',
      'KnobPainter',
      '_FaderPainter',
    });
    final moving = tester.widgetList<Mm6Knob>(find.byType(Mm6Knob)).where((k) => k.automated).length;
    expect(moving, inInclusiveRange(2, 10));
    expect(painted['KnobPainter'], moving * frames, reason: 'the knobs that stand still are not drawn again');
    expect(painted['_FaderPainter'], frames);
    expect(painted['SegmentPainter'], frames);
    for (final big in [
      'ChannelRack',
      'ChannelRow',
      'PlaylistBody',
      'MixerPanel',
      'MixerStrip',
      'TransportBar',
      'Shell',
    ]) {
      expect(rebuilt, isNot(contains(big)));
    }
    c.read(transportProvider.notifier).stop();
    engine.telemetryController.add(FakeEngineApi.frame(0, playing: false));
    await tester.pump(const Duration(seconds: 2));
  });
}
