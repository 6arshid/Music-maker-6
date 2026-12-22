import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/automation/automation_state.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/instruments/channel_window.dart';
import 'package:edner_records_6/features/mixer/fx_window.dart';
import 'package:edner_records_6/features/playlist/audio_clip_window.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/panel_focus.dart';
import 'package:edner_records_6/features/workspace/window_frame.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_app.dart';

void main() {
  group('the open windows', () {
    late ProviderContainer c;
    late WindowsNotifier n;
    List<int> ids() => [for (final w in c.read(windowsProvider)) w.id];
    ProjectNotifier pn() => c.read(projectProvider.notifier);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance())],
      );
      addTearDown(c.dispose);
      c.listen(windowsProvider, (_, _) {});
      n = c.read(windowsProvider.notifier)..area = const Size(1000, 700);
    });

    void open(int id, {Size size = const Size(400, 300), Size min = const Size(200, 150)}) =>
        n.open(WindowKind.channel, id, size: size, min: min);

    test('each thing has one window; asking again brings it to the front', () {
      open(1);
      open(2);
      expect(ids(), [1, 2]);
      open(1);
      expect(ids(), [2, 1]);
      n.front(2);
      expect(ids(), [1, 2]);
      n.close(1);
      expect(ids(), [2]);
      n.closeAll();
      expect(ids(), isEmpty);
    });

    test('a window opens inside the workspace, the next one beside it', () {
      open(1);
      open(2);
      final [a, b] = [for (final w in c.read(windowsProvider)) w.rect];
      expect(a.size, const Size(400, 300));
      expect(b.topLeft, a.topLeft + const Offset(24, 24));
      open(3, size: const Size(3000, 2000));
      final big = c.read(windowsProvider).last.rect;
      expect((big.width, big.height), (984, 684));
      expect(big.right <= 1000 && big.bottom <= 700, isTrue);
    });

    test('a window goes when what it shows goes', () {
      final id = pn().addChannel(sampleId: 'builtin:clap', name: 'Clap');
      final fx = pn().addEffect(1, 0, FxKind.press);
      open(id);
      n.open(WindowKind.effect, fx, size: const Size(400, 300), min: const Size(200, 150));
      open(1);
      pn().undo(); // the effect
      expect(ids(), [id, 1]);
      pn().deleteChannels([id]);
      expect(ids(), [1]);
      // Another project has a channel 1 of its own.
      pn().replace(Project.initial());
      expect(ids(), isEmpty);
    });

    test('moves add up', () {
      open(1);
      final at = c.read(windowsProvider).single.rect;
      n
        ..reshape(1, (r) => r.shift(const Offset(10, 0)))
        ..reshape(1, (r) => r.shift(const Offset(0, 5)));
      expect(c.read(windowsProvider).single.rect, at.shift(const Offset(10, 5)));
    });
  });

  group('in the app', () {
    late ProviderContainer c;
    late L10n l;

    Future<void> pumpShell(WidgetTester tester, {String lang = 'en'}) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await prepareAssets(tester);
      await tester.pumpWidget(testApp(await testPrefs(lang: lang), engine: FakeEngineApi()));
      await settleAll(tester);
      c = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
      l = L10n.of(tester.element(find.byType(HintBar)));
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    List<int> ids() => [for (final w in c.read(windowsProvider)) w.id];

    testWidgets('a window has the keyboard, Esc closes it and gives it back', (tester) async {
      await pumpShell(tester);
      c.read(workspaceProvider.notifier).show(PanelId.channelRack);
      c.read(rackViewProvider.notifier).select(2);
      await settle(tester);
      final rack = c.read(panelFocusProvider.notifier).nodeOf(PanelId.channelRack);
      expect(rack.hasFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await settle(tester);
      expect(find.byType(ChannelWindow), findsOneWidget);
      expect(rack.hasFocus, isFalse);
      expect(c.read(activePanelProvider), isNull);
      // The keys of the rack do nothing meanwhile; those of the app still do.
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await settle(tester);
      expect(c.read(workspaceProvider).isOpen(PanelId.mixer), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await settle(tester);
      c.read(workspaceProvider.notifier).show(PanelId.channelRack);
      await settle(tester);

      final other = c.read(projectProvider.notifier).addEffect(1, 0, FxKind.press);
      c
          .read(windowsProvider.notifier)
          .open(WindowKind.effect, other, size: const Size(500, 300), min: const Size(200, 100));
      await settle(tester);
      expect(find.byType(EffectWindow), findsOneWidget);
      expect(ids(), [2, other]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(ids(), [2], reason: 'only the one with the keyboard');
      expect(rack.hasFocus, isTrue, reason: 'back where it was');
    });

    testWidgets('a click brings a window to the front; clicks go through to the panels beside it', (tester) async {
      await pumpShell(tester);
      final n = c.read(windowsProvider.notifier);
      n
        ..open(WindowKind.channel, 1, size: const Size(626, 400), min: ChannelWindow.minSize)
        ..open(WindowKind.channel, 2, size: const Size(626, 400), min: ChannelWindow.minSize)
        ..reshape(1, (_) => const Rect.fromLTWH(10, 10, 626, 400))
        ..reshape(2, (_) => const Rect.fromLTWH(700, 10, 500, 400));
      await settle(tester);
      expect(ids(), [1, 2]);
      final first = find.byWidgetPredicate((w) => w is WindowFrame && w.place.window.id == 1);
      await tester.tapAt(tester.getTopLeft(first) + const Offset(120, 14), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(ids(), [2, 1]);
      expect(c.read(rackViewProvider).selected, {1}, reason: 'live notes play the sound being edited');
      await tester.tapAt(const Offset(720, 800), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(c.read(activePanelProvider), PanelId.mixer);
      expect(ids(), hasLength(2));
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('a window is dragged and resized within the workspace', (tester) async {
      await pumpShell(tester);
      c
          .read(windowsProvider.notifier)
          .open(WindowKind.channel, 1, size: const Size(626, 400), min: ChannelWindow.minSize);
      await settle(tester);
      final frame = find.byType(WindowFrame);
      Rect rect() => c.read(windowsProvider).single.rect;
      final was = rect();
      Future<void> drag(Offset from, Offset by) async {
        final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
        await g.moveBy(by / 2);
        await g.moveBy(by / 2);
        await g.up();
        await settle(tester);
      }

      await drag(tester.getTopLeft(frame) + const Offset(120, 14), const Offset(40, 30));
      expect(rect().topLeft, was.topLeft + const Offset(40, 30));
      expect(rect().size, was.size);
      await drag(tester.getBottomRight(frame) - const Offset(6, 6), const Offset(-100, -60));
      expect(rect().size, was.size + const Offset(-100, -60));
      await drag(tester.getBottomRight(frame) - const Offset(6, 6), const Offset(-2000, -2000));
      expect(rect().size, ChannelWindow.minSize, reason: 'not smaller than is useful');
      await drag(tester.getTopLeft(frame) + const Offset(120, 14), const Offset(-3000, -3000));
      expect(rect().topLeft, Offset.zero, reason: 'stays within reach');
    });

    testWidgets('Esc first ends MIDI learn', (tester) async {
      await pumpShell(tester);
      c
          .read(windowsProvider.notifier)
          .open(WindowKind.channel, 1, size: const Size(626, 400), min: ChannelWindow.minSize);
      c.read(midiLearnProvider.notifier).start('ch:1:vol', 'Kick · Volume');
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(c.read(midiLearnProvider), isNull);
      expect(ids(), [1]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(ids(), isEmpty);
    });

    for (final lang in ['en', 'fa']) {
      testWidgets('every kind of window builds, also at its smallest · $lang', (tester) async {
        await pumpShell(tester, lang: lang);
        final pn = c.read(projectProvider.notifier);
        final kinds = {
          for (final i in [
            Instrument.trio(),
            Instrument.orbit(),
            Instrument.kit(),
            Instrument.soundFont('C:/x.sf2', presetName: 'Piano'),
          ])
            pn.addInstrumentChannel(i, i.kind.name): i.kind,
          1: InstrumentKind.sampler,
        };
        final n = c.read(windowsProvider.notifier);
        for (final e in kinds.entries) {
          n
            ..closeAll()
            ..open(WindowKind.channel, e.key, size: channelWindowSize(e.value), min: ChannelWindow.minSize);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '${e.value}');
          n.reshape(e.key, (_) => Offset.zero & ChannelWindow.minSize);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '${e.value} at its smallest');
        }
        pn.addClips(
          [const Clip(id: 0, trackId: 0, kind: ClipKind.audio, start: 0, length: 3840, sampleId: 'builtin:crash')],
          [0],
        );
        final id = c.read(projectProvider).arrangement.clips.single.id;
        n
          ..closeAll()
          ..open(WindowKind.audio, id, size: const Size(566, 376), min: AudioClipWindow.minSize);
        await settle(tester);
        expect(find.byType(AudioClipEditor), findsOneWidget);
        n.reshape(id, (_) => Offset.zero & AudioClipWindow.minSize);
        await settle(tester);
        expect(tester.takeException(), isNull);
        final close = find.byWidgetPredicate((w) => w is Mm6Button && w.semanticLabel == l.windowClose);
        await tester.tap(close);
        await settle(tester);
        expect(find.byType(AudioClipWindow), findsNothing);
      });
    }
  });
}
