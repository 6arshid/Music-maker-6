import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/ltr_editor.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_view.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';

import '../helpers/test_app.dart';

void main() {
  Future<void> pumpShell(WidgetTester tester, {String lang = 'en'}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(testApp(await testPrefs(lang: lang)));
    await settleAll(tester);
  }

  testWidgets('English shell is LTR and shows the hint bar', (tester) async {
    await pumpShell(tester);
    final ctx = tester.element(find.byType(HintBar));
    expect(Directionality.of(ctx), TextDirection.ltr);
    expect(find.text(L10n.of(ctx).hintIdle), findsOneWidget);
  });

  testWidgets('Persian shell is RTL but time editors stay LTR', (tester) async {
    await pumpShell(tester, lang: 'fa');
    final ctx = tester.element(find.byType(HintBar));
    expect(Directionality.of(ctx), TextDirection.rtl);
    final editors = find.byType(LtrEditor);
    expect(editors, findsWidgets);
    for (final e in editors.evaluate()) {
      final inner = find.descendant(of: find.byWidget(e.widget), matching: find.byType(Directionality)).first;
      expect(tester.widget<Directionality>(inner).textDirection, TextDirection.ltr);
    }
  });

  testWidgets('F9 hides and shows the mixer', (tester) async {
    await pumpShell(tester);
    final l = L10n.of(tester.element(find.byType(HintBar)));
    expect(find.text(l.panelMixer.toUpperCase()), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.text(l.panelMixer.toUpperCase()), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.text(l.panelMixer.toUpperCase()), findsOneWidget);
  });

  testWidgets('hovering a control writes its description to the hint bar', (tester) async {
    await pumpShell(tester);
    final l = L10n.of(tester.element(find.byType(HintBar)));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final stop = find.byWidgetPredicate((w) => w is Mm6Button && w.semanticLabel == l.transportStop);
    await gesture.moveTo(tester.getCenter(stop));
    await tester.pumpAndSettle();
    final hint = tester.widget<Mm6Button>(stop).hint!;
    expect(find.text(hint), findsOneWidget);
    expect(hint, contains('Space'), reason: 'it names the key');
  });

  testWidgets('switching language at runtime re-renders the shell', (tester) async {
    await pumpShell(tester);
    expect(find.text('PLAYLIST'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
    container.read(settingsProvider.notifier).setLanguage('fa');
    await tester.pumpAndSettle();
    expect(find.text('پلی‌لیست'), findsOneWidget);
    expect(find.byType(WorkspaceView), findsOneWidget);
  });
}
