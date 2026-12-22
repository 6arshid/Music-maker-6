import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/ui_scale.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/narration/narration_panel.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/features/transport/transport_bar.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/fake_narration.dart';
import '../helpers/test_app.dart';

/// Nothing is cut off, whatever the window's size and the chosen scale.
void main() {
  late ProviderContainer c;
  late L10n l;
  late FakeNarration service;

  Future<void> pumpShell(WidgetTester tester, {String lang = 'en', bool narration = false}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    service = FakeNarration();
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, more: {'narration.enabled': narration}),
        extraOverrides: narrationOverrides(service, FakeHost(), files: {}),
      ),
    );
    await settleAll(tester);
    final ctx = tester.element(find.byType(HintBar));
    c = ProviderScope.containerOf(ctx);
    l = L10n.of(ctx);
  }

  Finder button(String label) => find.byWidgetPredicate((w) => w is Mm6Button && (w.semanticLabel ?? w.label) == label);

  for (final lang in const ['en', 'fa']) {
    testWidgets('the window at every width · $lang', (tester) async {
      await pumpShell(tester, lang: lang);
      for (var w = 1500.0; w >= 820; w -= 8) {
        tester.view.physicalSize = Size(w, 720);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$w wide');
        for (final label in [l.transportPlay, l.transportStop, l.transportRecord, l.settingsTitle, l.transportLoop]) {
          expect(tester.getRect(button(label).first).right, lessThanOrEqualTo(w), reason: '$label at $w');
          expect(tester.getRect(button(label).first).left, greaterThanOrEqualTo(0), reason: '$label at $w');
        }
      }
    });

    testWidgets('with narration and lines, at several sizes and scales · $lang', (tester) async {
      await pumpShell(tester, lang: lang, narration: true);
      final pn = c.read(projectProvider.notifier);
      final ids = pn.addNarrationLines(['One line that is long enough to wrap in a narrow panel, surely.', 'Two', '']);
      c.read(narrationJobsProvider.notifier).generate([ids[0]]);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      SlowSpeech(service).progress;
      c.read(narrationJobsProvider.notifier).generate([ids[0], ids[1]]);
      pn.setNarrationSettings((s) => s.copyWith(seed: 4294967295));
      pn.setNarrationDucking(true, depthDb: 12);
      await tester.pump();
      for (final (size, scale) in const [
        (Size(1440, 900), 1.5),
        (Size(1280, 720), 1.0),
        (Size(1280, 720), 1.5),
        (Size(1024, 640), 1.0),
        (Size(1024, 640), 1.5),
        (Size(960, 600), 1.0),
        (Size(700, 420), 1.0),
        (Size(1920, 1080), 0.8),
      ]) {
        tester.view.physicalSize = size;
        c.read(settingsProvider.notifier).setUiScale(scale);
        await tester.pump();
        await tester.pump();
        expect(find.byType(NarrationPanel), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size at $scale');
      }
    });
  }

  testWidgets('a narrow window keeps everything within reach', (tester) async {
    await pumpShell(tester, narration: true);
    tester.view.physicalSize = const Size(900, 600);
    await tester.pump();
    // The menus move into one button.
    expect(find.text(l.menuFile), findsNothing);
    await tester.tap(find.text(l.menuAll));
    await tester.pumpAndSettle();
    expect(find.text(l.menuFile), findsOneWidget);
    await tester.tap(find.text(l.menuOptions));
    await tester.pumpAndSettle();
    // The count-in has no button of its own here.
    expect(find.descendant(of: find.byType(TransportBar), matching: button(l.transportCountIn)), findsNothing);
    await tester.tap(find.text(l.transportCountIn));
    await tester.pumpAndSettle();
    // The mixer shows the effects or the routing.
    Finder mixer(String text) => find.descendant(of: find.byType(MixerPanel), matching: find.text(text));
    expect(mixer(l.mixMasterNoRoutes), findsNothing);
    await tester.tap(mixer(l.mixRouting).first);
    await tester.pumpAndSettle();
    expect(mixer(l.mixMasterNoRoutes), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the scale gives way in a small window', () {
    expect(UiScale.effective(1, const Size(1440, 900)), 1);
    expect(UiScale.effective(1.5, const Size(1440, 900)), 1.5);
    expect(UiScale.effective(1.5, const Size(1056, 900)), closeTo(1.2, 1e-9));
    expect(UiScale.effective(1, const Size(1000, 240)), 0.5);
    expect(UiScale.effective(1.25, Size.zero), 1.25, reason: 'minimized');
  });

  group('docked panels', () {
    const both = WorkspaceState(visible: {PanelId.browser, PanelId.narration, PanelId.mixer, PanelId.playlist});

    test('as set when there is room', () {
      expect(dockSizes(both, const Size(1432, 800)), (browser: 240, narration: 400, mixer: 300));
      expect(dockSizes(const WorkspaceState(), const Size(700, 800)), (browser: 240, narration: 0, mixer: 300));
    });

    test('narration gives way first, then the browser, then the middle', () {
      expect(dockSizes(both, const Size(1048, 800)), (browser: 240, narration: 360, mixer: 300));
      expect(dockSizes(both, const Size(958, 800)), (browser: 210, narration: 300, mixer: 300));
      expect(dockSizes(both, const Size(852, 800)), (browser: 180, narration: 300, mixer: 300));
    });

    test('a short window takes it from the mixer', () {
      expect(dockSizes(both, const Size(1432, 420)).mixer, 256);
      expect(dockSizes(both, const Size(1432, 200)).mixer, 224);
    });
  });
}
