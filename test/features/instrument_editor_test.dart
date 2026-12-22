import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/knob.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/engine/live_input.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/instruments/instrument_editor.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  /// Shows the editor for a new channel playing [instrument]; returns its id.
  Future<int> pumpEditor(WidgetTester tester, Instrument instrument, {String lang = 'en'}) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    // The first id after the default project (channels, pattern, tracks).
    final id = Project.initial().nextId;
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang),
        engine: engine,
        home: SingleChildScrollView(child: InstrumentEditor(channelId: id)),
      ),
    );
    c = ProviderScope.containerOf(tester.element(find.byType(InstrumentEditor)));
    // The shell keeps these alive in the app.
    c.read(engineSyncProvider);
    c.read(transportProvider);
    c.listen(liveInputProvider, (_, _) {});
    expect(c.read(projectProvider.notifier).addInstrumentChannel(instrument, 'Test'), id);
    c.read(rackViewProvider.notifier).select(id);
    await settleAll(tester);
    engine.calls.clear();
    return id;
  }

  Instrument inst(int id) => c.read(projectProvider).channelById(id)!.instrument;

  testWidgets('choosing a factory preset loads it through the fast path', (tester) async {
    final id = await pumpEditor(tester, Instrument.trio());
    await tester.tap(find.text('Edited'));
    await tester.pumpAndSettle();
    // The factory library is in families; Acid Line is a bass.
    await tester.tap(find.textContaining('Bass  ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acid Line').last);
    await tester.pumpAndSettle();
    expect(inst(id).patchName, 'Acid Line');
    expect(inst(id).values, trioPresets.firstWhere((p) => p.name == 'Acid Line').values);
    expect(engine.calls, ['trio:$id']);
    expect(find.text('Acid Line'), findsOneWidget, reason: 'the menu shows the loaded preset');
  });

  testWidgets('dragging a synth knob changes the parameter and marks the patch edited', (tester) async {
    final id = await pumpEditor(tester, Instrument.trio(const {}, 'Init'));
    final knob = find.descendant(
      of: find.byWidgetPredicate((w) => w is ParamKnob && w.param == 'cutoff'),
      matching: find.byType(Mm6Knob),
    );
    final before = inst(id).v('cutoff');
    await tester.drag(knob, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(inst(id).v('cutoff'), greaterThan(before));
    expect(inst(id).patchName, '');
    expect(engine.calls.toSet(), {'trio:$id'});
    c.read(projectProvider.notifier).undo();
    expect(inst(id).v('cutoff'), before, reason: 'one drag = one undo step');
  });

  testWidgets('the Orbit editor shows the algorithm and edits operators', (tester) async {
    final id = await pumpEditor(tester, Instrument.orbit());
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is AlgorithmPainter), findsWidgets);
    final knob = find.descendant(
      of: find.byWidgetPredicate((w) => w is ParamKnob && w.param == 'fb'),
      matching: find.byType(Mm6Knob),
    );
    await tester.drag(knob, const Offset(0, -40));
    await tester.pumpAndSettle();
    expect(inst(id).v('fb'), greaterThan(0));
    expect(engine.calls.toSet(), {'orbit:$id'});
  });

  testWidgets('Kitbox pads play their key and select the pad for editing', (tester) async {
    final id = await pumpEditor(tester, Instrument.kit());
    final g = await tester.startGesture(tester.getCenter(find.text('Kick').first));
    await tester.pump();
    expect(engine.calls, ['noteOn:$id:36']);
    await g.up();
    await tester.pump();
    expect(engine.calls.last, 'noteOff:$id:36');

    // Pad 4 (Rim) → change its tune with the knob: fast path to the engine.
    await tester.tapAt(tester.getCenter(find.text('Rim').first));
    await tester.pumpAndSettle();
    expect(engine.calls, contains('noteOn:$id:39'));
    engine.calls.clear();
    final tune = find.byWidgetPredicate((w) => w is Mm6Knob && w.label == 'Tune');
    await tester.drag(tune, const Offset(0, -40));
    await tester.pumpAndSettle();
    expect(inst(id).pads[3].tune, greaterThan(0));
    expect(engine.calls.toSet(), {'pad:$id:3'});
  });

  testWidgets('SoundFont presets are listed and selectable', (tester) async {
    final id = await pumpEditor(tester, Instrument.soundFont('C:/fonts/gm.sf2'));
    expect(find.text('Grand Piano'), findsOneWidget);
    expect(find.text('128:000'), findsOneWidget);
    await tester.tap(find.text('Finger Bass'));
    await tester.pumpAndSettle();
    expect((inst(id).bank, inst(id).preset, inst(id).presetName), (0, 33, 'Finger Bass'));
    expect(engine.calls, ['program:$id:0:33']);
  });

  for (final lang in ['en', 'fa']) {
    for (final instrument in [Instrument.trio(), Instrument.orbit(), Instrument.kit(), Instrument.soundFont('a.sf2')]) {
      testWidgets('${instrument.kind.name} editor lays out in $lang', (tester) async {
        await pumpEditor(tester, instrument, lang: lang);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
