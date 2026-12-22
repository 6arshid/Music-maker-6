import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/mixer/kiln_editor.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;
  late L10n l;
  String? picked;

  Future<void> pumpApp(WidgetTester tester, {String lang = 'en'}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang),
        engine: engine,
        extraOverrides: [openFileDialogProvider.overrideWithValue((kind, {initialDirectory}) async => picked)],
      ),
    );
    await settleAll(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(MixerPanel)));
    l = L10n.of(tester.element(find.byType(MixerPanel)));
  }

  Future<int> openKiln(WidgetTester tester) async {
    final id = c.read(projectProvider.notifier).addEffect(1, 0, FxKind.kiln);
    c
        .read(windowsProvider.notifier)
        .open(WindowKind.effect, id, size: fxWindowSize(FxKind.kiln), min: fxWindowMinSize(FxKind.kiln));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return id;
  }

  Finder inKiln(Finder f) => find.descendant(of: find.byType(KilnEditor), matching: f);
  Finder button(String label) => inKiln(find.widgetWithText(Mm6Button, label));

  testWidgets('a model is loaded, shown and taken away again', (tester) async {
    await pumpApp(tester);
    final id = await openKiln(tester);
    expect(inKiln(find.text(l.kilnBuiltin)), findsOneWidget);
    picked = 'C:/amps/Plexi.nam';
    await tester.tap(button(l.kilnLoadModel));
    await tester.pump();
    await tester.pump();
    expect(c.read(projectProvider).mixer.effect(id)!.file, 'C:/amps/Plexi.nam');
    expect(engine.kilnCalls, ['load:$id:C:/amps/Plexi.nam']);
    expect(inKiln(find.textContaining('Plexi · WaveNet · 48 kHz')), findsOneWidget);
    // Drive is for the built-in amp only.
    expect(inKiln(find.text('Drive')), findsNothing);

    await tester.tap(button(l.kilnClearModel));
    await tester.pump();
    expect(c.read(projectProvider).mixer.effect(id)!.file, isNull);
    expect(engine.kilnCalls.last, 'clear:$id');
    c.read(projectProvider.notifier).undo();
    await tester.pump();
    expect(c.read(projectProvider).mixer.effect(id)!.file, 'C:/amps/Plexi.nam');
  });

  testWidgets('a model that cannot be read says so', (tester) async {
    await pumpApp(tester);
    await openKiln(tester);
    picked = 'C:/amps/broken.nam';
    engine.kilnFailures.add(picked!);
    await tester.tap(button(l.kilnLoadModel));
    await tester.pump();
    await tester.pump();
    expect(inKiln(find.text(l.kilnProblem('broken', 'not a model file'))), findsOneWidget);
  });

  testWidgets('a tone in words sets the amp and an EQ after it, in one undo step', (tester) async {
    await pumpApp(tester, lang: 'fa');
    final id = await openKiln(tester);
    await tester.enterText(inKiln(find.byType(Mm6TextField)), 'متال سفت و روشن');
    await tester.tap(button(l.kilnToneApply));
    await tester.pump();
    final strip = c.read(projectProvider).mixer[1];
    expect(strip.slot(0)!.v(KilnP.drive), greaterThan(0.85));
    expect(strip.slot(1)!.kind, FxKind.contour);
    expect(inKiln(find.textContaining(l.kilnToneDone('').trim())), findsOneWidget);
    c.read(projectProvider.notifier).undo();
    expect(c.read(projectProvider).mixer[1].slot(1), isNull);
    expect(c.read(projectProvider).mixer.effect(id)!.v(KilnP.drive), 0.5);

    await tester.enterText(inKiln(find.byType(Mm6TextField)), 'something');
    await tester.tap(button(l.kilnToneApply));
    await tester.pump();
    expect(inKiln(find.text(l.kilnToneUnknown)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
