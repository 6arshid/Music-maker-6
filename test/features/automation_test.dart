import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/core/monotonic.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/knob.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/features/automation/auto_control.dart';
import 'package:edner_records_6/features/automation/automation_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  Future<void> setUpContainer(WidgetTester tester) async {
    final prefs = await testPrefs();
    engine = FakeEngineApi();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(engine),
        monotonicProvider.overrideWithValue(testClock()),
      ],
    );
    addTearDown(c.dispose);
    c.read(transportProvider);
    // Kept listened like the shell does.
    c.listen(engineSyncProvider, (_, _) {});
    c.listen(automationProvider, (_, _) {});
  }

  Future<void> frame(WidgetTester tester, double ticks, {bool playing = true}) async {
    engine.telemetryController.add(FakeEngineApi.frame(ticks, playing: playing));
    await tester.pump(const Duration(milliseconds: 16));
  }

  /// A ramp 0 → 1 over two bars on [target].
  int ramp(String target, {double from = 0, double to = 1}) {
    final pn = c.read(projectProvider.notifier);
    final id = pn.addAutomationClip(target, 'Ramp', from, 0, 2 * 4 * ppq);
    pn.setAutomationPoints(id, [AutoPoint(0, from), AutoPoint(2 * 4 * ppq, to)]);
    return id;
  }

  testWidgets('a new automation clip holds the current value on a free track', (tester) async {
    await setUpContainer(tester);
    final pn = c.read(projectProvider.notifier);
    final id = pn.addAutomationClip('ch:1:vol', 'Kick · Volume', 0.7, 0, 3840);
    final clip = c.read(projectProvider).arrangement.clipById(id)!;
    expect(clip.isAutomation, isTrue);
    expect(clip.points, const [AutoPoint(0, 0.7), AutoPoint(3840, 0.7)]);
    expect(pn.history.undoLabel, 'Create automation clip');
    await tester.pump(const Duration(seconds: 2));
    expect(engine.lastSync!.arrangement.automation.single.target, 'ch:1:vol');
  });

  testWidgets('stopping keeps what the lanes set, without an undo step', (tester) async {
    await setUpContainer(tester);
    ramp('ch:1:vol');
    ramp(tempoTarget, from: 0.5, to: 0.5);
    final pn = c.read(projectProvider.notifier);
    final steps = pn.history.entries.length;
    final tn = c.read(transportProvider.notifier);
    tn.setSongMode(true);
    tn.togglePlay();
    await frame(tester, 3840);
    expect(c.read(liveAutomationProvider('ch:1:vol')), closeTo(0.5, 1e-9));
    engine.calls.clear();
    tn.stop();
    // The lane went on for the 16 ms since the last report, at its own tempo.
    const at = (3840 + 0.016 * 210 / 60 * ppq) / (8 * ppq);
    expect(c.read(projectProvider).channelById(1)!.params.volume, closeTo(at, 1e-9));
    expect(pn.history.entries.length, steps, reason: 'no undo step');
    expect(c.read(transportProvider).tempo, 210, reason: 'tempo lanes set the transport');
    // The engine hears the committed values before it stops.
    expect(engine.calls.indexOf('params:1'), lessThan(engine.calls.indexOf('stop')));
    expect(engine.paramUpdates[1]!.volume, closeTo(at, 1e-6));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('recording turns control moves into a clip that replaces the range', (tester) async {
    await setUpContainer(tester);
    ramp('ch:1:pan', from: 0.5, to: 0.5); // [0, 7680)
    final tn = c.read(transportProvider.notifier);
    tn.setSongMode(true);
    tn.toggleRecord();
    tn.togglePlay();
    final auto = c.read(automationProvider);
    await frame(tester, 960);
    auto.moved('ch:1:pan', 'Kick · Pan', 0.2);
    await frame(tester, 1440);
    auto.moved('ch:1:pan', 'Kick · Pan', 0.6);
    await frame(tester, 1920);
    auto.moved('ch:1:pan', 'Kick · Pan', 1.0);
    expect(auto.takeCount, 1);
    tn.stop();
    final clips = c.read(projectProvider).arrangement.clips.where((x) => x.isAutomation).toList();
    final rec = clips.singleWhere((x) => x.name == 'Kick · Pan');
    expect(rec.target, 'ch:1:pan');
    // Each move came 16 ms after the last report of the engine.
    const later = 0.016 * 130 / 60 * ppq;
    expect(rec.start, closeTo(960 + later, 1));
    expect(rec.end, closeTo(1920 + later, 1));
    expect(rec.points.first.value, closeTo(0.2, 1e-9));
    expect(rec.points.last.value, 1.0);
    // The old clip was cut around the recorded range.
    final old = clips.where((x) => x.name == 'Ramp').toList();
    expect(old.length, 2);
    expect(old.first.end, rec.start);
    expect(old.last.start, rec.end);
    expect(c.read(projectProvider.notifier).history.undoLabel, 'Record automation');
    // The project holds what the lanes, recording included, set at the
    // stop position (the end of the recorded pass: pan right).
    expect(c.read(projectProvider).channelById(1)!.params.pan, closeTo(1, 0.02));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('nothing is recorded in pattern mode or with automation filtered out', (tester) async {
    await setUpContainer(tester);
    final tn = c.read(transportProvider.notifier);
    tn.toggleRecord();
    tn.togglePlay();
    final auto = c.read(automationProvider);
    await frame(tester, 960);
    auto.moved('ch:1:pan', 'Kick · Pan', 0.2);
    expect(auto.takeCount, 0, reason: 'pattern mode');
    tn.stop();
    tn.setSongMode(true);
    tn.toggleRecordAutomation();
    tn.toggleRecord();
    tn.togglePlay();
    await frame(tester, 960);
    auto.moved('ch:1:pan', 'Kick · Pan', 0.2);
    expect(auto.takeCount, 0, reason: 'filtered out');
    tn.stop();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('MIDI learn links a controller that then drives the parameter', (tester) async {
    await setUpContainer(tester);
    c.read(midiLearnProvider.notifier).start('ch:2:vol', 'Clap · Volume');
    engine.midiController.add(const MidiEvent(kind: 2, data: 64, value: 1));
    await tester.pump();
    expect(c.read(midiLearnProvider), isNotNull, reason: 'the sustain pedal is reserved');
    engine.midiController.add(const MidiEvent(kind: 2, data: 21, value: 0.5));
    await tester.pump();
    expect(c.read(projectProvider).midiLinks, const [MidiLink(source: 21, target: 'ch:2:vol', name: 'Clap · Volume')]);
    expect(c.read(midiLearnProvider), isNull);
    engine.midiController.add(const MidiEvent(kind: 2, data: 21, value: 0.25));
    await tester.pump();
    expect(c.read(projectProvider).channelById(2)!.params.volume, 0.25);
    expect(c.read(projectProvider.notifier).history.undoLabel, 'MIDI control');

    // Pitch bend maps −1..1 onto the knob.
    c.read(midiLearnProvider.notifier).start('ch:2:pan', 'Clap · Pan');
    engine.midiController.add(const MidiEvent(kind: 3, data: 0, value: 0));
    await tester.pump();
    engine.midiController.add(const MidiEvent(kind: 3, data: 0, value: -1));
    await tester.pump();
    expect(c.read(projectProvider).channelById(2)!.params.pan, -1);

    // Learning the same controller for another parameter moves it.
    c.read(midiLearnProvider.notifier).start('swing', 'Swing');
    engine.midiController.add(const MidiEvent(kind: 2, data: 21, value: 0.1));
    await tester.pump();
    expect(c.read(projectProvider).midiLinks.map((m) => (m.source, m.target)), [(128, 'ch:2:pan'), (21, 'swing')]);
    c.read(projectProvider.notifier).removeMidiLinks('swing');
    expect(c.read(projectProvider).midiLinks.length, 1);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('MIDI moves of an automated parameter touch its lane', (tester) async {
    await setUpContainer(tester);
    ramp('ch:2:vol');
    c.read(projectProvider.notifier).setMidiLink(7, 'ch:2:vol', 'Clap · Volume');
    engine.midiController.add(const MidiEvent(kind: 2, data: 7, value: 0.3));
    await tester.pump();
    expect(engine.touchedLanes, {'ch:2:vol'});
    await tester.pump(AutomationController.releaseDelay + const Duration(milliseconds: 50));
    expect(engine.touchedLanes, isEmpty, reason: 'released after a pause');
    await tester.pump(const Duration(seconds: 2));
  });

  Widget testWrap(Widget child) => UncontrolledProviderScope(
    container: c,
    child: Mm6App(home: child),
  );

  Widget knobApp() => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: Consumer(
        builder: (context, ref, _) {
          final v = ref.watch(projectProvider.select((p) => p.channelById(1)!.params.volume));
          return AutoControl(
            target: 'ch:1:vol',
            name: 'Kick · Volume',
            value: v,
            onChanged: (x) => ref.read(projectProvider.notifier).setParams(1, (p) => p.copyWith(volume: x)),
            onChangeEnd: (_) => ref.read(projectProvider.notifier).seal(),
            builder: (context, b) => Mm6Knob(
              value: b.value,
              automated: b.automated,
              onChanged: b.onChanged,
              onChangeEnd: b.onChangeEnd,
              size: 40,
            ),
          );
        },
      ),
    ),
  );

  testWidgets('an automated knob follows its lane and a drag holds it', (tester) async {
    await setUpContainer(tester);
    await tester.pumpWidget(testWrap(knobApp()));
    ramp('ch:1:vol');
    final tn = c.read(transportProvider.notifier);
    tn.setSongMode(true);
    tn.togglePlay();
    await frame(tester, 1920);
    Mm6Knob knob() => tester.widget<Mm6Knob>(find.byType(Mm6Knob));
    expect(knob().automated, isTrue);
    expect(knob().value, closeTo(0.25, 1e-9), reason: 'shows the lane while the song plays');

    final g = await tester.startGesture(tester.getCenter(find.byType(Mm6Knob)));
    await g.moveBy(const Offset(0, -20));
    await g.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(engine.calls.where((x) => x.startsWith('touch:')), ['touch:ch:1:vol:true']);
    await frame(tester, 3840);
    expect(knob().value, isNot(closeTo(0.5, 1e-3)), reason: 'a held knob shows the hand, not the lane');
    await g.up();
    await tester.pump();
    expect(engine.calls.where((x) => x.startsWith('touch:')).last, 'touch:ch:1:vol:false');
    await frame(tester, 3840);
    expect(knob().value, closeTo(0.5, 1e-9));
    tn.stop();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the right-click menu creates a clip and opens its editor', (tester) async {
    await setUpContainer(tester);
    await tester.pumpWidget(testWrap(knobApp()));
    await tester.tap(find.byType(Mm6Knob), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Create automation clip'), findsOneWidget);
    expect(find.text('MIDI learn'), findsOneWidget);
    await tester.tap(find.text('Create automation clip'));
    await tester.pumpAndSettle();
    final clip = c.read(projectProvider).arrangement.clips.singleWhere((x) => x.isAutomation);
    expect(clip.target, 'ch:1:vol');
    expect(clip.name, 'Kick · Volume');
    expect(clip.length, 4 * 4 * ppq, reason: 'four bars without a loop range');
    expect(c.read(windowsProvider).map((w) => (w.kind, w.id)), [(WindowKind.automation, clip.id)]);
    expect(tester.widget<Mm6Knob>(find.byType(Mm6Knob)).automated, isTrue);

    await tester.tap(find.byType(Mm6Knob), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('MIDI learn'));
    await tester.pumpAndSettle();
    expect(c.read(midiLearnProvider)?.target, 'ch:1:vol');
    await tester.pump(const Duration(seconds: 2));
  });
}
