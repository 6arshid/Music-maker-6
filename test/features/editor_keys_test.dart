import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/channel_rack/channel_rack.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll_state.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/panel_focus.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

/// Working without the mouse: the keys of each editor, in the whole app.
void main() {
  const bar = ppq * 4;
  late ProviderContainer c;
  late FakeEngineApi engine;
  late L10n l;

  Future<void> pumpShell(WidgetTester tester, {String lang = 'en'}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    await tester.pumpWidget(testApp(await testPrefs(lang: lang), engine: engine));
    await settleAll(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
    l = L10n.of(tester.element(find.byType(HintBar)));
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Project project() => c.read(projectProvider);

  /// Brings [p] up with the keyboard in it.
  Future<void> go(WidgetTester tester, PanelId p) async {
    c.read(workspaceProvider.notifier).show(p);
    await tester.pump();
    await tester.pump();
    expect(c.read(panelFocusProvider.notifier).nodeOf(p).hasPrimaryFocus, isTrue, reason: p.name);
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool ctrl = false,
    bool alt = false,
    bool shift = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  /// The hint bar's message goes away by itself.
  Future<void> letNoticesGo(WidgetTester tester) => tester.pump(const Duration(seconds: 10));

  group('Channel Rack', () {
    RackViewState view() => c.read(rackViewProvider);
    List<int> steps(int id) => [for (final n in project().pattern.notesOf(id)) n.start ~/ stepTicks];

    testWidgets('arrows walk over channels and steps, Enter sets a step', (tester) async {
      await pumpShell(tester);
      await go(tester, PanelId.channelRack);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(view().selected, {1});
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(view().selected, {2});
      await press(tester, LogicalKeyboardKey.enter);
      expect(steps(2), isEmpty, reason: 'no step chosen yet');

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(view().cursor, 0);
      await press(tester, LogicalKeyboardKey.enter);
      expect(steps(2), [0]);
      for (var i = 0; i < 4; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      await press(tester, LogicalKeyboardKey.enter);
      expect(steps(2), [0, 4]);
      await press(tester, LogicalKeyboardKey.enter);
      expect(steps(2), [0], reason: 'and off again');
      for (var i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(view().cursor, 15, reason: 'around to the last step');

      // Several channels at once.
      await press(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(view().selected, {2, 3});
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        [steps(2), steps(3)],
        [
          [0, 15],
          [15],
        ],
      );
      pn().undo();
      expect(
        [steps(2), steps(3)],
        [
          [0],
          <int>[],
        ],
        reason: 'one undo step',
      );

      await press(tester, LogicalKeyboardKey.escape);
      expect(view().cursor, isNull);
      expect(view().selected, {2, 3});
      await press(tester, LogicalKeyboardKey.escape);
      expect(view().selected, isEmpty);
    });

    testWidgets('beats are copied from channel to channel', (tester) async {
      await pumpShell(tester);
      pn()
        ..setStep(1, 0, true)
        ..setStep(1, 8, true)
        ..setStep(2, 4, true);
      await go(tester, PanelId.channelRack);
      await press(tester, LogicalKeyboardKey.keyC, ctrl: true);
      expect(find.text(l.selectChannelFirst), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.keyC, ctrl: true);
      expect(find.text(l.copiedNotes('2')), findsOneWidget);
      c.read(rackViewProvider.notifier).selectAll([3, 4]);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(
        [steps(3), steps(4)],
        [
          [0, 8],
          [0, 8],
        ],
      );

      // Two channels go to two, from the first selected one on.
      c.read(rackViewProvider.notifier).selectAll([1, 2]);
      await press(tester, LogicalKeyboardKey.keyX, ctrl: true);
      expect([steps(1), steps(2)], [<int>[], <int>[]]);
      c.read(rackViewProvider.notifier).select(3);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(
        [steps(3), steps(4)],
        [
          [0, 8],
          [4],
        ],
      );
      expect(view().selected, {3, 4});
      await press(tester, LogicalKeyboardKey.delete);
      expect([steps(3), steps(4)], [<int>[], <int>[]]);
      await letNoticesGo(tester);
    });

    testWidgets('channels are moved, doubled, muted, named and opened', (tester) async {
      await pumpShell(tester);
      await go(tester, PanelId.channelRack);
      List<int> order() => [for (final x in project().channels) x.id];
      expect(order(), [1, 2, 3, 4]);
      c.read(rackViewProvider.notifier).select(2);
      await press(tester, LogicalKeyboardKey.arrowDown, alt: true);
      expect(order(), [1, 3, 2, 4]);
      await press(tester, LogicalKeyboardKey.arrowUp, alt: true);
      await press(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(order(), [2, 1, 3, 4]);
      await press(tester, LogicalKeyboardKey.keyM, alt: true);
      expect(project().channelById(2)!.params.mute, isTrue);
      await press(tester, LogicalKeyboardKey.keyS, alt: true);
      expect(project().channelById(2)!.params.solo, isTrue);

      await press(tester, LogicalKeyboardKey.keyD, ctrl: true);
      expect(project().channels, hasLength(5));
      final copy = project().channels[1];
      expect(view().selected, {copy.id}, reason: 'the copy is next to it, and selected');

      await press(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(Mm6Dialog), matching: find.byType(EditableText)), 'Rim');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(project().channelById(copy.id)!.name, 'Rim');

      await press(tester, LogicalKeyboardKey.enter, alt: true);
      expect(c.read(windowsProvider).map((w) => (w.kind, w.id)), [(WindowKind.channel, copy.id)]);
      await tester.pump(const Duration(milliseconds: 50));
      await press(tester, LogicalKeyboardKey.escape);
      expect(c.read(windowsProvider), isEmpty);
    });

    testWidgets('Tab goes through one row only', (tester) async {
      await pumpShell(tester);
      await go(tester, PanelId.channelRack);
      FocusNode focused() => FocusManager.instance.primaryFocus!;
      int? rowOf(FocusNode n) {
        final row = n.context?.findAncestorWidgetOfExactType<ChannelRow>();
        return row?.id;
      }

      /// The rows that Tab visits on one way around the rack.
      Future<Set<int>> visited() async {
        final rows = <int>{};
        for (var i = 0; i < 60; i++) {
          await press(tester, LogicalKeyboardKey.tab);
          if (rowOf(focused()) case final id?) rows.add(id);
        }
        return rows;
      }

      expect(await visited(), {1}, reason: 'the first one when none is selected');
      c.read(rackViewProvider.notifier).select(3);
      await tester.pump();
      expect(await visited(), {3});
    });
  });

  group('Mixer', () {
    int strip() => c.read(mixerSelectionProvider);

    for (final lang in ['en', 'fa']) {
      testWidgets('arrows go along the strips and move the fader · $lang', (tester) async {
        await pumpShell(tester, lang: lang);
        await go(tester, PanelId.mixer);
        expect(strip(), masterInsert);
        final onwards = lang == 'fa' ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
        final back = lang == 'fa' ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft;
        await press(tester, onwards);
        await press(tester, onwards);
        expect(strip(), 2);
        await press(tester, back);
        expect(strip(), 1);
        await press(tester, LogicalKeyboardKey.end);
        expect(strip(), mixerInsertCount - 1);
        expect(find.byWidgetPredicate((w) => w is MixerStrip && w.index == strip()), findsOneWidget, reason: 'in view');
        await press(tester, onwards);
        expect(strip(), mixerInsertCount - 1);
        await press(tester, LogicalKeyboardKey.home);
        expect(strip(), masterInsert);

        await press(tester, onwards);
        final v = project().mixer[1].volume;
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(project().mixer[1].volume, closeTo(v - 0.02, 1e-9));
        await press(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(project().mixer[1].volume, closeTo(v - 0.018, 1e-9));
        pn().undo();
        expect(project().mixer[1].volume, v, reason: 'quick presses are one step');
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('a strip is muted, soloed and named', (tester) async {
      await pumpShell(tester);
      await go(tester, PanelId.mixer);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.keyM, alt: true);
      await press(tester, LogicalKeyboardKey.keyS, alt: true);
      expect((project().mixer[1].mute, project().mixer[1].solo), (true, true));
      expect(project().channels.any((x) => x.params.mute), isFalse, reason: 'the rack has the same keys');
      await press(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(Mm6Dialog), matching: find.byType(EditableText)), 'Drums');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(project().mixer[1].name, 'Drums');
    });
  });

  group('Piano roll', () {
    List<(int, int)> notes() => [for (final n in project().pattern.notesOf(1)) (n.start ~/ stepTicks, n.key)];

    testWidgets('a phrase is copied, repeated, cut and quantized', (tester) async {
      await pumpShell(tester);
      pn().setNotes(1, const [Note(start: 0, key: 60), Note(start: 2 * stepTicks, key: 64)]);
      await go(tester, PanelId.pianoRoll);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(find.text(l.pasteNothing), findsOneWidget);
      await press(tester, LogicalKeyboardKey.keyA, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyC, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(notes(), [(0, 60), (2, 64), (4, 60), (6, 64), (8, 60), (10, 64)]);
      expect(c.read(pianoRollProvider).selection, hasLength(2), reason: 'what was pasted is selected');
      await press(tester, LogicalKeyboardKey.keyX, ctrl: true);
      expect(notes(), hasLength(4));

      await press(tester, LogicalKeyboardKey.arrowRight, ctrl: true);
      expect(c.read(pianoRollProvider).selection.single.start, 0);
      await press(tester, LogicalKeyboardKey.arrowRight, ctrl: true);
      expect(c.read(pianoRollProvider).selection.single.start, 2 * stepTicks);
      await press(tester, LogicalKeyboardKey.arrowLeft, ctrl: true);
      expect(c.read(pianoRollProvider).selection.single.start, 0);

      pn().setNotes(1, const [Note(start: 20, key: 60)]);
      c.read(pianoRollProvider.notifier).clearSelection();
      await press(tester, LogicalKeyboardKey.keyQ, ctrl: true);
      expect(project().pattern.notesOf(1).single.start, 0);
      await letNoticesGo(tester);
    });

    testWidgets('notes of the rack go into the piano roll; clips do not', (tester) async {
      await pumpShell(tester);
      pn().setStep(2, 4, true);
      c.read(rackViewProvider.notifier).select(2);
      await go(tester, PanelId.channelRack);
      await press(tester, LogicalKeyboardKey.keyC, ctrl: true);
      c.read(rackViewProvider.notifier).select(1);
      await go(tester, PanelId.pianoRoll);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(notes().map((n) => n.$1), [4]);
      await go(tester, PanelId.playlist);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(project().arrangement.clips, isEmpty);
      expect(find.text(l.pasteNeedsClips), findsOneWidget);
      await letNoticesGo(tester);
    });

    testWidgets('tools and zoom have keys', (tester) async {
      await pumpShell(tester);
      await go(tester, PanelId.pianoRoll);
      for (final (key, tool) in [
        (LogicalKeyboardKey.digit4, RollTool.erase),
        (LogicalKeyboardKey.digit3, RollTool.select),
        (LogicalKeyboardKey.digit2, RollTool.paint),
        (LogicalKeyboardKey.digit1, RollTool.draw),
      ]) {
        await press(tester, key, alt: true);
        expect(c.read(pianoRollProvider).tool, tool);
      }
      final before = c.read(pianoRollProvider).pxPerTick;
      await press(tester, LogicalKeyboardKey.equal, alt: true);
      expect(c.read(pianoRollProvider).pxPerTick, closeTo(before * 1.25, 1e-9));
      await press(tester, LogicalKeyboardKey.minus, alt: true);
      expect(c.read(pianoRollProvider).pxPerTick, closeTo(before, 1e-9));
      await press(tester, LogicalKeyboardKey.digit0, alt: true);
      final v = c.read(pianoRollProvider);
      expect(v.scrollX, 0);
      expect(v.pxPerTick * project().pattern.lengthTicks, lessThanOrEqualTo(1440));
      expect(c.read(playlistProvider).tool, PlaylistTool.draw, reason: 'the playlist keeps its own tool');
    });
  });

  group('Playlist', () {
    Arrangement arr() => project().arrangement;
    List<(int, int)> clips() =>
        [for (final x in arr().clips) (x.start ~/ bar, arr().indexOfTrack(x.trackId))]
          ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    Clip clip(int start) => Clip(
      id: 0,
      trackId: 0,
      kind: ClipKind.pattern,
      start: start * bar,
      length: bar,
      patternId: project().pattern.id,
    );

    testWidgets('clips are copied on, cut, muted and split', (tester) async {
      await pumpShell(tester);
      pn().addClips([clip(0), clip(1)], [0, 1]);
      await go(tester, PanelId.playlist);
      await press(tester, LogicalKeyboardKey.keyA, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyC, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(clips(), [(0, 0), (1, 1), (2, 0), (3, 1), (4, 0), (5, 1)]);
      await press(tester, LogicalKeyboardKey.keyX, ctrl: true);
      expect(clips(), [(0, 0), (1, 1), (2, 0), (3, 1)]);
      // Back in at the same place.
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(clips(), hasLength(6));
      await press(tester, LogicalKeyboardKey.keyM, alt: true);
      expect(arr().clips.where((x) => x.muted), hasLength(2));
      await press(tester, LogicalKeyboardKey.keyM, alt: true);
      expect(arr().clips.where((x) => x.muted), isEmpty);

      // The play position decides where to paste and to split.
      c.read(transportProvider.notifier).setSongMode(true);
      engine.telemetryController.add(FakeEngineApi.frame(8.0 * bar, playing: false));
      await tester.pump(const Duration(milliseconds: 50));
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(clips().last, (9, 1));
      engine.telemetryController.add(FakeEngineApi.frame(8.5 * bar, playing: false));
      await tester.pump(const Duration(milliseconds: 50));
      await press(tester, LogicalKeyboardKey.keyE, ctrl: true);
      expect(arr().clips.where((x) => x.start >= 8 * bar).map((x) => (x.start, x.length)).toSet(), {
        (8 * bar, bar ~/ 2),
        (8 * bar + bar ~/ 2, bar ~/ 2),
        (9 * bar, bar),
      });
      await letNoticesGo(tester);
    });

    testWidgets('clips of another project are refused', (tester) async {
      await pumpShell(tester);
      pn().addClips([clip(0)], [0]);
      await go(tester, PanelId.playlist);
      await press(tester, LogicalKeyboardKey.keyA, ctrl: true);
      await press(tester, LogicalKeyboardKey.keyC, ctrl: true);
      pn().replace(Project.initial());
      await tester.pump();
      await press(tester, LogicalKeyboardKey.keyV, ctrl: true);
      expect(arr().clips, isEmpty);
      expect(find.text(l.pasteOtherProject), findsOneWidget);
      await letNoticesGo(tester);
    });
  });

  testWidgets('a click anywhere in a panel gives it the keyboard', (tester) async {
    await pumpShell(tester);
    PanelId? active() => c.read(activePanelProvider);
    await tester.tapAt(tester.getCenter(find.byType(MixerPanel)), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(active(), PanelId.mixer);
    await tester.tap(find.text(l.panelChannelRack.toUpperCase()).first, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(active(), PanelId.channelRack);
    expect(c.read(panelFocusProvider.notifier).nodeOf(PanelId.channelRack).hasFocus, isTrue);
    await tester.pump(const Duration(milliseconds: 500));
  });
}
