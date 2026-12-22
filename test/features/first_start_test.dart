import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/help/quick_guide.dart';
import 'package:edner_records_6/features/help/tour.dart';
import 'package:edner_records_6/features/project/autosave.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/export_dialog.dart';
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_app.dart';

void main() {
  late L10n l;
  late ProviderContainer c;
  late SharedPreferences prefs;

  Future<void> start(WidgetTester tester, {bool startup = false, Map<String, Object> more = const {}}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final support = Directory(testDirs.support);
    if (support.existsSync()) support.deleteSync(recursive: true);
    await prepareAssets(tester);
    prefs = await testPrefs(more: more);
    await tester.pumpWidget(testApp(prefs, engine: FakeEngineApi(), startup: startup));
    await settleAll(tester);
    await settleAll(tester);
    final context = tester.element(find.byType(HintBar));
    l = L10n.of(context);
    c = ProviderScope.containerOf(context);
    if (startup) addTearDown(() => support.deleteSync(recursive: true));
  }

  Future<void> quit(WidgetTester tester) async {
    c.read(appNoticeProvider.notifier).clear();
    c.read(autosaveProvider).shutdown();
    await tester.pumpAndSettle();
  }

  int songChannels() => builtinTemplate(BuiltinTemplate.song, l).project.channels.length;

  testWidgets('the tour opens at the start until it is switched off', (tester) async {
    await start(tester, startup: true);
    expect(find.byType(Tour), findsOneWidget);
    await tester.tap(find.text(l.tourSkip));
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsNothing);
    expect(prefs.getBool(tourHiddenKey), isNull, reason: 'skipped is not switched off');
    await quit(tester);
  });

  testWidgets('and not when it is', (tester) async {
    await start(tester, startup: true, more: {tourHiddenKey: true});
    expect(find.byType(Tour), findsNothing);
    await quit(tester);
  });

  testWidgets('the guide opens the sample song, ready to play', (tester) async {
    await start(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.menuSampleSong));
    await tester.pumpAndSettle();
    expect(find.byType(QuickGuide), findsNothing);
    expect(c.read(projectProvider).channels, hasLength(songChannels()));
    expect(c.read(transportProvider).songMode, isTrue);
    expect(c.read(transportProvider).tempo, 104);
    expect(c.read(documentProvider), const DocumentState(), reason: 'a new project without changes');
    expect(c.read(appNoticeProvider)?.text, contains('Space'));
    await quit(tester);
  });

  testWidgets('the Help menu has it too, and unsaved work is asked about', (tester) async {
    await start(tester);
    c.read(projectProvider.notifier).addPattern();
    await tester.pump();
    Future<void> open() async {
      await tester.tap(find.text(l.menuHelp));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.menuSampleSong), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.text(l.dialogCancel));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).patterns, hasLength(2));
    await open();
    await tester.tap(find.text(l.docDontSave));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).channels, hasLength(songChannels()));

    // The keys of the app work right away.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(ExportDialog), findsAny);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await quit(tester);
  });
}
