import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/design/fader.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/mixer/fx_editors.dart';
import 'package:edner_records_6/features/mixer/fx_window.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;
  late L10n l;

  Future<void> pumpApp(WidgetTester tester, {String lang = 'en', Size size = const Size(1440, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    await tester.pumpWidget(testApp(await testPrefs(lang: lang), engine: engine));
    await settleAll(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(MixerPanel)));
    l = L10n.of(tester.element(find.byType(MixerPanel)));
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Mixer mixer() => c.read(projectProvider).mixer;
  Finder strip(int i) => find.byWidgetPredicate((w) => w is MixerStrip && w.index == i);
  Finder button(String hint, {Finder? within}) {
    final f = find.byWidgetPredicate((w) => w is Mm6Button && w.hint == hint);
    return within == null ? f : find.descendant(of: within, matching: f);
  }

  /// A button by its name (its hint also says which key does the same).
  Finder named(String label, {required Finder within}) =>
      find.descendant(of: within, matching: find.byWidgetPredicate((w) => w is Mm6Button && w.semanticLabel == label));

  /// Selects a strip (the header reacts on pointer-down; waiting out the
  /// double-tap window keeps the recognizer from leaving a timer behind).
  Future<void> select(WidgetTester tester, int i) async {
    await tester.tap(find.descendant(of: strip(i), matching: find.text(i == 0 ? l.mixMaster : l.mixInsertN('$i'))));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Opens an editor window the way the slot does and lets it build.
  Future<void> openEditor(WidgetTester tester, int id) async {
    final fx = mixer().effect(id)!;
    c
        .read(windowsProvider.notifier)
        .open(WindowKind.effect, id, size: fxWindowSize(fx.kind), min: fxWindowMinSize(fx.kind));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('the master is selected first; clicking a strip selects it', (tester) async {
    await pumpApp(tester);
    expect(strip(masterInsert), findsOneWidget);
    expect(strip(5), findsOneWidget);
    expect(c.read(mixerSelectionProvider), masterInsert);
    expect(find.text('M · ${l.mixMaster}'), findsOneWidget);
    expect(find.text(l.mixInsertRange('1', '32')), findsOneWidget, reason: 'the master receives every insert');
    await select(tester, 3);
    expect(c.read(mixerSelectionProvider), 3);
    expect(find.text('03 · ${l.mixInsertN('3')}'), findsOneWidget);
    expect(find.byType(EffectSlotRow), findsNWidgets(fxSlotCount));
  });

  testWidgets('mute, solo and polarity switch the insert and reach the engine', (tester) async {
    await pumpApp(tester);
    engine.calls.clear();
    await tester.tap(named(l.mixMute, within: strip(2)));
    await tester.tap(button(l.mixInvert, within: strip(2)));
    await tester.tap(named(l.cmdSoloInsert, within: strip(4)));
    await tester.tap(named(l.cmdSoloInsert, within: strip(5)));
    await tester.pump();
    expect((mixer()[2].mute, mixer()[2].invert), (true, true));
    expect((mixer()[4].solo, mixer()[5].solo), (false, true), reason: 'a plain click solos exclusively');
    expect(named(l.cmdSoloInsert, within: strip(masterInsert)), findsNothing, reason: 'the master has no solo');
    expect(engine.calls.where((x) => x == 'mixer'), isEmpty);
    expect(engine.insertUpdates[2]!.invert, isTrue);
    expect(engine.insertUpdates[5]!.solo, isTrue);
  });

  testWidgets('dragging a fader sets the volume and seals one undo step', (tester) async {
    await pumpApp(tester);
    final fader = find.descendant(of: strip(1), matching: find.byType(Mm6Fader));
    await tester.drag(fader, const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 100)); // double-tap countdown
    final v = mixer()[1].volume;
    expect(v, lessThan(unityVolume));
    expect(engine.insertUpdates[1]!.volume, v);
    pn().undo();
    expect(mixer()[1].volume, unityVolume);
  });

  testWidgets('the number under a fader goes with its automation lane', (tester) async {
    await pumpApp(tester);
    final id = pn().addAutomationClip(insertTarget(2, 'vol'), 'Ramp', 0, 0, 8 * ppq);
    pn().setAutomationPoints(id, const [AutoPoint(0, 0), AutoPoint(8 * ppq, unityVolume)]);
    String level() => [
      for (final t in tester.widgetList<Text>(find.descendant(of: strip(2), matching: find.byType(Text))))
        if (t.data case final d? when d == '−∞' || double.tryParse(d.replaceAll('−', '-')) != null && d.contains('.'))
          d,
    ].single;
    expect(level(), '0.0');
    final tn = c.read(transportProvider.notifier)
      ..setSongMode(true)
      ..togglePlay();
    Future<void> at(double ticks) async {
      engine.telemetryController.add(FakeEngineApi.frame(ticks));
      await tester.pump(const Duration(milliseconds: 16));
    }

    await at(4.0 * ppq);
    expect(level(), '−12.0', reason: 'half the way of the fader');
    await at(8.0 * ppq - 1);
    expect(level(), '0.0');
    tn.stop();
    engine.telemetryController.add(FakeEngineApi.frame(0, playing: false));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('an empty slot opens the effect picker; the new effect opens its editor', (tester) async {
    await pumpApp(tester);
    await select(tester, 1);
    await tester.tap(find.text(l.mixSlotEmpty).first);
    await tester.pumpAndSettle();
    expect(find.text(l.fxCatDynamics), findsOneWidget);
    await tester.tap(find.text(l.fxCatDynamics));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Press — Compressor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final fx = mixer()[1].slot(0)!;
    expect(fx.kind, FxKind.press);
    expect(c.read(windowsProvider).single.id, fx.id);
    expect(find.byType(EffectWindow), findsOneWidget);
    expect(find.byType(DynamicsEditor), findsOneWidget);
    expect(engine.lastMixer!.inserts[1].slots.single.kind, FxKind.press);
    // The slot now names the effect; its power button bypasses it.
    expect(find.descendant(of: find.byType(EffectSlotRow), matching: find.text('Press')), findsOneWidget);
    await tester.tap(button(l.mixEffectPower, within: find.byType(EffectSlotRow).first));
    await tester.pump();
    expect(mixer()[1].slot(0)!.enabled, isFalse);
    // Closing the window keeps the effect.
    await tester.tap(button(l.windowCloseHint));
    await tester.pump();
    expect(find.byType(EffectWindow), findsNothing);
    expect(mixer()[1].slot(0), isNotNull);
  });

  testWidgets('effects drag between slots', (tester) async {
    await pumpApp(tester);
    await select(tester, 1);
    final id = pn().addEffect(1, 0, FxKind.relay);
    await tester.pump();
    final rows = find.byType(EffectSlotRow);
    final from = tester.getCenter(find.descendant(of: rows.at(0), matching: find.text('Relay')));
    final to = tester.getCenter(rows.at(3));
    final g = await tester.startGesture(from);
    await g.moveBy(const Offset(0, 8));
    await tester.pump();
    await g.moveTo(to);
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(mixer().locate(id), (1, 3));
  });

  testWidgets('route buttons send the selected insert; right-click makes a sidechain', (tester) async {
    await pumpApp(tester);
    await select(tester, 1);
    final toTwo = button(l.mixRouteHint(l.mixInsertN('1'), l.mixInsertN('2')), within: strip(2));
    expect(toTwo, findsOneWidget);
    await tester.tap(toTwo);
    await tester.pump();
    expect(mixer()[1].route(2), const MixerRoute(to: 2));
    expect(engine.lastMixer!.inserts[1].routes.map((r) => r.to), [0, 2]);

    await tester.tap(toTwo, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.mixSidechainTo));
    await tester.pumpAndSettle();
    expect(mixer()[1].route(2)!.sidechain, isTrue);

    // From insert 2, a route back to 1 would loop: the switch is disabled.
    await select(tester, 2);
    final back = button(l.mixRouteBlocked(l.mixInsertN('2'), l.mixInsertN('1')), within: strip(1));
    expect(tester.widget<Mm6Button>(back).onPressed, isNull);
    expect(find.textContaining(l.mixSidechainShort), findsOneWidget, reason: 'receives-from tags the feed');
  });

  testWidgets('double-clicking a strip name renames it', (tester) async {
    await pumpApp(tester);
    final name = find.descendant(of: strip(5), matching: find.text(l.mixInsertN('5')));
    await tester.tap(name);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(name);
    await tester.pumpAndSettle();
    // The rename dialog's field (the browser has a search field too).
    await tester.enterText(
      find.descendant(of: find.byType(Mm6Dialog), matching: find.byType(EditableText)),
      'Bass bus',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(mixer()[5].name, 'Bass bus');
    expect(find.descendant(of: strip(5), matching: find.text('Bass bus')), findsOneWidget);
  });

  testWidgets('an editor window follows its effect and closes when it goes away', (tester) async {
    await pumpApp(tester);
    final id = pn().addEffect(4, 2, FxKind.contour);
    await openEditor(tester, id);
    expect(find.byType(ContourEditor), findsOneWidget);
    expect(find.textContaining('04 · ${l.mixInsertN('4')}'), findsOneWidget);
    pn().moveEffectTo(id, 6, 0);
    await tester.pump();
    expect(find.textContaining('06 · ${l.mixInsertN('6')}'), findsOneWidget, reason: 'moved with its effect');
    pn().undo();
    pn().undo();
    await tester.pump();
    await tester.pump();
    expect(c.read(windowsProvider), isEmpty);
    expect(find.byType(EffectWindow), findsNothing);
  });

  testWidgets('editor windows stack; a click brings one to the front', (tester) async {
    await pumpApp(tester);
    final a = pn().addEffect(1, 0, FxKind.nave);
    final b = pn().addEffect(1, 1, FxKind.relay);
    await openEditor(tester, a);
    await openEditor(tester, b);
    expect(c.read(windowsProvider).map((w) => w.id), [a, b]);
    final title = find.text('Nave — ${fxKindSpecs[FxKind.nave].en}');
    await tester.tap(title);
    await tester.pump();
    expect(c.read(windowsProvider).last.id, a);
    final before = c.read(windowsProvider).last.rect;
    await tester.drag(title, const Offset(-60, 30));
    await tester.pump();
    expect(c.read(windowsProvider).last.rect.topLeft, before.topLeft + const Offset(-60, 30));
  });

  for (final lang in ['en', 'fa']) {
    testWidgets('every effect editor builds without errors · $lang', (tester) async {
      await pumpApp(tester, lang: lang);
      final windows = c.read(windowsProvider.notifier);
      for (final k in fxKindSpecs) {
        final id = pn().addEffect(1 + k.code ~/ fxSlotCount, k.code % fxSlotCount, k.code);
        windows.closeAll();
        await openEditor(tester, id);
        expect(tester.takeException(), isNull, reason: k.name);
        expect(find.byType(FxEditor), findsOneWidget, reason: k.name);
        // Shrunk to the smallest window, it must still lay out.
        windows.reshape(id, (_) => const Rect.fromLTWH(0, 0, 280, 180));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '${k.name} at the smallest size');
      }
      windows.closeAll();
      await tester.pump();
    });
  }
}
