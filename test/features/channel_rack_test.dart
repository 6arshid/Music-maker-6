import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/channel_rack/channel_rack.dart';
import 'package:edner_records_6/features/channel_rack/step_graph.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;

  Future<ProviderContainer> pumpRack(WidgetTester tester, {String? pickedFile}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(),
        engine: engine,
        extraOverrides: [openFileDialogProvider.overrideWithValue((kind, {initialDirectory}) async => pickedFile)],
      ),
    );
    await settleAll(tester);
    return ProviderScope.containerOf(tester.element(find.byType(ChannelRack)));
  }

  Offset stepCenter(WidgetTester tester, int row, int step) {
    final rowFinder = find.byType(StepRow).at(row);
    final w = tester.widget<StepRow>(rowFinder);
    return tester.getTopLeft(rowFinder) + Offset(w.cellWidth * step + w.cellWidth / 2, RackGeometry.rowHeight / 2);
  }

  List<int> steps(ProviderContainer c, int channelId) => [
    for (final n in c.read(projectProvider).pattern.notesOf(channelId)) n.start ~/ stepTicks,
  ];

  testWidgets('shows one row per channel with 16 steps', (tester) async {
    await pumpRack(tester);
    expect(find.byType(ChannelRow), findsNWidgets(4));
    expect(find.text('Kick'), findsOneWidget);
    expect(tester.widget<StepRow>(find.byType(StepRow).first).steps, 16);
  });

  testWidgets('clicking a step toggles it and the engine is resynced', (tester) async {
    final c = await pumpRack(tester);
    engine.calls.clear();
    await tester.tapAt(stepCenter(tester, 0, 4));
    await tester.pump();
    expect(steps(c, 1), [4]);
    expect(engine.calls, contains('sync'));
    await tester.tapAt(stepCenter(tester, 0, 4));
    await tester.pump();
    expect(steps(c, 1), isEmpty);
  });

  testWidgets('dragging paints steps as one undo step; Ctrl+Z undoes it', (tester) async {
    final c = await pumpRack(tester);
    final g = await tester.startGesture(stepCenter(tester, 2, 0), kind: PointerDeviceKind.mouse);
    for (var s = 1; s <= 7; s++) {
      await g.moveTo(stepCenter(tester, 2, s));
    }
    await g.up();
    await tester.pump();
    expect(steps(c, 3), [0, 1, 2, 3, 4, 5, 6, 7]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(steps(c, 3), isEmpty);
  });

  testWidgets('right-drag erases', (tester) async {
    final c = await pumpRack(tester);
    c.read(projectProvider.notifier).fillEvery(1, 1);
    await tester.pump();
    final g = await tester.startGesture(
      stepCenter(tester, 0, 2),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await g.moveTo(stepCenter(tester, 0, 5));
    await g.up();
    await tester.pumpAndSettle();
    expect(steps(c, 1), [0, 1, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]);
  });

  testWidgets('pressing a channel name previews the sound and selects it', (tester) async {
    await pumpRack(tester);
    final g = await tester.startGesture(tester.getCenter(find.text('Clap')), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(engine.calls, contains('noteOn:2:60'));
    // Selecting the channel also points MIDI input at it.
    expect(engine.calls, contains('midiTarget:2'));
    await g.up();
    await tester.pumpAndSettle();
    expect(engine.calls.last, 'noteOff:2:60');
    expect(tester.widget<ChannelNameButton>(find.byType(ChannelNameButton).at(1)).selected, isTrue);
  });

  testWidgets('mute LED mutes, right-click solos', (tester) async {
    final c = await pumpRack(tester);
    await tester.tap(find.byType(MuteLed).first);
    await tester.pump();
    expect(c.read(projectProvider).channelById(1)!.params.mute, isTrue);
    expect(engine.calls.last, 'params:1');
    await tester.tap(find.byType(MuteLed).at(1), buttons: kSecondaryMouseButton);
    await tester.pump();
    expect(c.read(projectProvider).channelById(2)!.params.solo, isTrue);
  });

  testWidgets('velocity graph opens and draws values', (tester) async {
    final c = await pumpRack(tester);
    c.read(projectProvider.notifier).toggleStep(1, 0);
    await tester.ensureVisible(find.text('VEL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('VEL'));
    await tester.pumpAndSettle();
    expect(find.byType(StepGraph), findsOneWidget);
    final graph = find.byType(StepGraph);
    final w = tester.widget<StepGraph>(graph);
    final paint = find.descendant(of: graph, matching: find.byType(CustomPaint)).last;
    final topLeft = tester.getTopLeft(paint);
    // Near the bottom of the lane = low velocity.
    await tester.tapAt(topLeft + Offset(w.cellWidth / 2, StepGraph.height - 12));
    await tester.pump();
    expect(c.read(projectProvider).pattern.stepNote(1, 0)!.velocity, lessThan(0.1));
  });

  testWidgets('adding a channel from a file decodes it in the engine', (tester) async {
    final c = await pumpRack(tester, pickedFile: r'C:\samples\Vox Chop.wav');
    await tester.tap(find.text('Channel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load audio file…'));
    await tester.pumpAndSettle();
    expect(engine.calls, contains(r'load:C:\samples\Vox Chop.wav'));
    final p = c.read(projectProvider);
    expect(p.channels.length, 5);
    expect(p.channels.last.name, 'Vox Chop');
    expect(p.channels.last.sampleId, r'file:C:\samples\Vox Chop.wav');
    expect(find.text('Vox Chop'), findsOneWidget);
  });

  testWidgets('pattern length stepper changes the grid', (tester) async {
    final c = await pumpRack(tester);
    c.read(projectProvider.notifier).setPatternSteps(32);
    await tester.pump();
    expect(tester.widget<StepRow>(find.byType(StepRow).first).steps, 32);
  });
}
