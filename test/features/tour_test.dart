import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/theme/theme.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/check.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/help/tour.dart';
import 'package:edner_records_6/features/project/bring_over.dart';
import 'package:edner_records_6/features/transport/transport_bar.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/import/foreign_project.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_app.dart';

void main() {
  late L10n l;
  late ProviderContainer c;
  late SharedPreferences prefs;
  var asked = 0;

  Future<void> start(
    WidgetTester tester, {
    String lang = 'en',
    Size size = const Size(1440, 900),
    Map<String, Object> more = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    prefs = await testPrefs(lang: lang, more: more);
    asked = 0;
    await tester.pumpWidget(
      testApp(
        prefs,
        engine: FakeEngineApi(),
        extraOverrides: [
          openFileDialogProvider.overrideWithValue((kind, {initialDirectory}) async {
            asked++;
            return null;
          }),
        ],
      ),
    );
    await settleAll(tester);
    final context = tester.element(find.byType(HintBar));
    l = L10n.of(context);
    c = ProviderScope.containerOf(context);
    unawaited(showTour(context, context as WidgetRef));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  List<String> titles() => [
    l.tourWelcome, l.tourTransport, l.tourRack, l.tourBrowser, l.tourPiano, l.tourPlaylist, l.tourMixer, //
    l.tourAssistant, l.tourProjects, l.tourEnd,
  ];

  Rect card(WidgetTester tester) =>
      tester.getRect(find.descendant(of: find.byType(Tour), matching: find.byType(DecoratedBox)).first);

  testWidgets('leads through the window and leaves it as it was', (tester) async {
    await start(tester);
    final layout = c.read(workspaceProvider);
    expect(layout.isShown(PanelId.pianoRoll), isFalse);
    for (final (i, title) in titles().indexed) {
      expect(find.text(title), findsOneWidget, reason: 'step ${i + 1}');
      final panel = {2: PanelId.channelRack, 3: PanelId.browser, 4: PanelId.pianoRoll, 7: PanelId.assistant}[i];
      if (panel != null) expect(c.read(workspaceProvider).isShown(panel), isTrue);
      // Enter is the next step: its button has the keyboard.
      if (i < titles().length - 1) await press(tester, LogicalKeyboardKey.enter);
    }
    expect(c.read(workspaceProvider.notifier).lasting, same(layout), reason: 'what is saved when the app closes');
    await tester.tap(find.text(l.tourFinish));
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsNothing);
    expect(c.read(workspaceProvider), same(layout));
    expect(prefs.getBool(tourHiddenKey), isTrue, reason: 'been through it');
  });

  testWidgets('only the button the keyboard is on has the ring', (tester) async {
    await start(tester);
    await press(tester, LogicalKeyboardKey.enter);
    Color ring(String label) {
      final box = find.descendant(of: find.widgetWithText(Mm6Button, label), matching: find.byType(AnimatedContainer));
      return ((tester.widget<AnimatedContainer>(box.first).decoration! as BoxDecoration).border! as Border).top.color;
    }

    final colors = tester.element(find.byType(Tour)).colors;
    expect(ring(l.tourBack), colors.hairline);
    expect(ring(l.tourNext), colors.text1);
  });

  testWidgets('the card keeps off the part it is about, when there is room', (tester) async {
    await start(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(card(tester).overlaps(tester.getRect(find.byType(TransportBar))), isFalse);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text(l.tourWelcome), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text(l.tourWelcome), findsOneWidget, reason: 'nothing before the first');
  });

  for (final (lang, size) in [
    ('en', const Size(880, 480)),
    ('fa', const Size(880, 480)),
    ('fa', const Size(1200, 700)),
    ('en', const Size(2560, 1300)),
  ]) {
    testWidgets('fits a window of ${size.width} × ${size.height} · $lang', (tester) async {
      await start(tester, lang: lang, size: size, more: {'narration.enabled': true});
      final next = lang == 'fa' ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
      for (var i = 0; i < 11; i++) {
        final at = card(tester);
        expect((Offset.zero & size).expandToInclude(at), Offset.zero & size, reason: 'step ${i + 1}: $at');
        expect(tester.takeException(), isNull);
        await press(tester, next);
      }
      expect(find.text(l.tourEnd), findsOneWidget);
    });
  }

  testWidgets('a tick switches it off, another one on again', (tester) async {
    await start(tester);
    await tester.tap(find.text(l.tourHide));
    await tester.pumpAndSettle();
    expect(prefs.getBool(tourHiddenKey), isTrue);
    await tester.tap(find.byType(Mm6Check));
    await tester.pumpAndSettle();
    expect(prefs.getBool(tourHiddenKey), isFalse);
    // Who said so themselves is not overruled at the end.
    for (var i = 0; i < titles().length; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(find.text(l.tourEnd), findsOneWidget);
    expect(prefs.getBool(tourHiddenKey), isFalse);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(Tour), findsNothing);
  });

  testWidgets('it says which files can be opened, and how the others get here', (tester) async {
    await start(tester);
    for (var i = 0; i < 8; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(find.text(l.tourProjects), findsOneWidget);
    for (final program in ForeignProgram.values) {
      if (program != ForeignProgram.dawProject) expect(find.text(program.title), findsOneWidget);
    }
    for (final ext in ['.flp', '.flm', '.als', '.rpp', '.mmp  .mmpz', '.dawproject', '.fst', '.fsc', '.mid  .midi']) {
      expect(find.text(ext), findsOneWidget, reason: ext);
    }
    await tester.tap(find.text('GarageBand'));
    await tester.pumpAndSettle();
    expect(find.text(bringOverSteps(l, ClosedProgram.garageBand).first), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(Tour), findsOneWidget, reason: 'only the dialog closes');
    await tester.tap(find.text('Cubase'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.closedChoose));
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsNothing);
    expect(asked, 1);
  });

  testWidgets('from its end one goes on to a song', (tester) async {
    await start(tester);
    for (var i = 0; i < 9; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await tester.tap(find.text(l.tourOpenProject));
    await tester.pumpAndSettle();
    expect(asked, 1);
    final context = tester.element(find.byType(HintBar));
    unawaited(showTour(context, context as WidgetRef));
    await tester.pumpAndSettle();
    for (var i = 0; i < 9; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await tester.tap(find.text(l.menuSampleSong));
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsNothing);
    expect(c.read(transportProvider).songMode, isTrue);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the Help menu has it, and the list of formats', (tester) async {
    await start(tester);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.tap(find.text(l.menuHelp));
    await tester.pumpAndSettle();
    expect(find.text(l.formatsMenu), findsOneWidget);
    await tester.tap(find.text(l.tourMenu));
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsOneWidget);
  });
}
