import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/piano_roll/note_tools.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  Future<void> pumpRoll(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    await tester.pumpWidget(testApp(await testPrefs(), engine: engine, home: panelHome(PanelId.pianoRoll)));
    c = ProviderScope.containerOf(tester.element(find.byType(PianoRoll)));
    c.read(workspaceProvider.notifier).show(PanelId.pianoRoll);
    await settleAll(tester);
  }

  Finder painter(String type) => find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == type);

  /// Screen point of [tick] / [key] in the note grid.
  Offset at(WidgetTester tester, int tick, int key) {
    final origin = tester.getTopLeft(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is RollNotesPainter));
    final g = RollGeometry(c.read(pianoRollProvider));
    return origin + Offset(g.x(tick) + 4, g.y(key) + g.v.keyHeight / 2);
  }

  List<Note> notes() => c.read(projectProvider).pattern.notesOf(1);

  testWidgets('a click on the ruler puts the play position on that step', (tester) async {
    await pumpRoll(tester);
    final ruler = painter('_RulerPainter');
    expect(tester.getSize(ruler).height, 22, reason: 'the bar numbers have room');
    engine.calls.clear();
    final x = RollGeometry(c.read(pianoRollProvider)).x(6 * stepTicks);
    await tester.tapAt(tester.getTopLeft(ruler) + Offset(x + 4, 11));
    await tester.pump();
    expect(engine.calls, ['position:${6.0 * stepTicks}']);
  });

  testWidgets('a click draws a note on the grid and auditions it', (tester) async {
    await pumpRoll(tester);
    engine.calls.clear();
    await tester.tapAt(at(tester, 4 * stepTicks + 30, 72));
    await tester.pump();
    expect(notes().map((n) => (n.start, n.length, n.key)), [(4 * stepTicks, stepTicks, 72)]);
    expect(engine.calls, containsAllInOrder(['noteOn:1:72', 'noteOff:1:72']));
    c.read(projectProvider.notifier).undo();
    expect(notes(), isEmpty);
  });

  testWidgets('dragging a note moves it on the grid as one undo step', (tester) async {
    await pumpRoll(tester);
    c.read(projectProvider.notifier).setNotes(1, const [Note(start: 0, key: 72)]);
    await tester.pump();
    final g = await tester.startGesture(at(tester, 0, 72), kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= 4; i++) {
      await g.moveTo(at(tester, i * stepTicks ~/ 2, 72 + (i == 4 ? 2 : 0)));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
    expect(notes().map((n) => (n.start, n.key)), [(2 * stepTicks, 74)]);
    c.read(projectProvider.notifier).undo();
    expect(notes().map((n) => (n.start, n.key)), [(0, 72)]);
  });

  testWidgets('dragging the right edge resizes on the grid', (tester) async {
    await pumpRoll(tester);
    c.read(projectProvider.notifier).setNotes(1, const [Note(start: 0, key: 72)]);
    await tester.pump();
    final edge = at(tester, stepTicks, 72) - const Offset(6, 0);
    final g = await tester.startGesture(edge, kind: PointerDeviceKind.mouse);
    await g.moveTo(edge + Offset(3 * stepTicks * c.read(pianoRollProvider).pxPerTick, 0));
    await g.up();
    await tester.pump();
    expect(notes().single.length, 4 * stepTicks);
  });

  testWidgets('right click erases; keys edit the selection', (tester) async {
    await pumpRoll(tester);
    c.read(projectProvider.notifier).setNotes(1, const [Note(start: 0, key: 72), Note(start: stepTicks * 2, key: 76)]);
    await tester.pump();
    await tester.tapAt(at(tester, 0, 72), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(notes().map((n) => n.key), [76]);

    // Clicking a note selects it and focuses the editor.
    await tester.tapAt(at(tester, stepTicks * 2, 76));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(notes().single.key, 77);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
    expect(notes().single.key, 65);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(notes().map((n) => n.start), [stepTicks * 2, stepTicks * 3]);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(notes().map((n) => n.start), [stepTicks * 2], reason: 'the duplicate was selected and deleted');
  });

  testWidgets('chord stamp draws a whole chord', (tester) async {
    await pumpRoll(tester);
    c.read(pianoRollProvider.notifier).set((v) => v.copyWith(chord: ChordType.minor7));
    await tester.pump();
    await tester.tapAt(at(tester, 0, 69));
    await tester.pump();
    expect(notes().map((n) => n.key), [69, 72, 76, 79]);
  });

  testWidgets('the velocity lane draws values under the stroke', (tester) async {
    await pumpRoll(tester);
    c.read(projectProvider.notifier).setNotes(1, [for (var i = 0; i < 4; i++) Note(start: i * stepTicks, key: 72)]);
    await tester.pump();
    final lane = painter('_LanePainter');
    final rect = tester.getRect(lane);
    final px = c.read(pianoRollProvider).pxPerTick;
    final g = await tester.startGesture(rect.topLeft + const Offset(1, 2), kind: PointerDeviceKind.mouse);
    await g.moveTo(rect.topLeft + Offset(3 * stepTicks * px + 1, rect.height - 2));
    await g.up();
    await tester.pump();
    final v = notes().map((n) => n.velocity).toList();
    expect(v.first, greaterThan(0.9));
    expect(v.last, lessThan(0.1));
    expect(v[1], greaterThan(v[2]));
    c.read(projectProvider.notifier).undo();
    expect(notes().every((n) => n.velocity == defaultVelocity), isTrue, reason: 'one stroke = one undo step');
  });

  testWidgets('the key column auditions notes', (tester) async {
    await pumpRoll(tester);
    engine.calls.clear();
    final keys = tester.getRect(painter('_KeysPainter'));
    final y = at(tester, 0, 72).dy;
    await tester.tapAt(Offset(keys.center.dx, y));
    await tester.pump();
    expect(engine.calls, containsAllInOrder(['noteOn:1:72', 'noteOff:1:72']));
  });
}
