import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/history_dialog.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/project_file.dart';

import '../helpers/test_app.dart';

void main() {
  late L10n l;
  late ProviderContainer c;
  final savedTo = <String>[];

  Future<void> pumpShell(WidgetTester tester, {String? savePath}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    savedTo.clear();
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(),
        extraOverrides: [
          saveFileDialogProvider.overrideWithValue((kind, {initialDirectory, suggestedName}) async => savePath),
          projectSaverProvider.overrideWithValue((path, project, song, {app = ''}) async {
            savedTo.add(path);
            return const SavedProject(embedded: 0, missing: []);
          }),
        ],
      ),
    );
    await settleAll(tester);
    final ctx = tester.element(find.byType(HintBar));
    l = L10n.of(ctx);
    c = ProviderScope.containerOf(ctx);
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('New asks about unsaved changes first', (tester) async {
    await pumpShell(tester);
    pn().addPattern();
    await tester.pump();
    await ctrl(tester, LogicalKeyboardKey.keyN);
    expect(find.text(l.docUnsavedMessage(l.docUntitled)), findsOneWidget);
    await tester.tap(find.text(l.dialogCancel));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).patterns.length, 2, reason: 'cancel keeps the project');

    await ctrl(tester, LogicalKeyboardKey.keyN);
    await tester.tap(find.text(l.docDontSave));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).patterns.length, 1);
    expect(c.read(documentProvider), const DocumentState());
  });

  testWidgets('Save on an untitled project asks where, adds the extension and reports', (tester) async {
    await pumpShell(tester, savePath: '${testDirs.documents}/My Song');
    pn().addPattern();
    await ctrl(tester, LogicalKeyboardKey.keyS);
    expect(savedTo, ['${testDirs.documents}/My Song.mm6']);
    expect(c.read(documentProvider).name, 'My Song');
    expect(c.read(documentProvider).dirty, isFalse);
    expect(c.read(appNoticeProvider)?.text, l.docSaved('My Song'));

    // Save again: no dialog, same file.
    pn().addPattern();
    await ctrl(tester, LogicalKeyboardKey.keyS);
    expect(savedTo, hasLength(2));
    expect(savedTo.last, savedTo.first);
    c.read(appNoticeProvider.notifier).clear();
  });

  testWidgets('cancelling the save dialog saves nothing', (tester) async {
    await pumpShell(tester);
    pn().addPattern();
    await ctrl(tester, LogicalKeyboardKey.keyS, shift: true);
    expect(savedTo, isEmpty);
    expect(c.read(documentProvider).dirty, isTrue);
  });

  /// Where the window is comes from outside the fake clock, sooner or later:
  /// on a busy computer not within one [settleAll].
  Future<AppExitResponse?> answered(WidgetTester tester, Future<AppExitResponse> answer) async {
    AppExitResponse? got;
    unawaited(answer.then((v) => got = v));
    for (var i = 0; i < 200 && got == null; i++) {
      await settleAll(tester);
    }
    return got;
  }

  testWidgets('closing the app with unsaved changes can be cancelled or saved', (tester) async {
    await pumpShell(tester, savePath: '${testDirs.documents}/Closing');
    var answer = tester.binding.handleRequestAppExit();
    expect(await answered(tester, answer), AppExitResponse.exit, reason: 'nothing unsaved');
    final prefs = c.read(sharedPreferencesProvider);
    expect(prefs.getString('workspace.layout'), isNotNull, reason: 'the panels are remembered');

    pn().addPattern();
    answer = tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.dialogCancel));
    await tester.pumpAndSettle();
    expect(await answer, AppExitResponse.cancel);

    answer = tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.docSave));
    await tester.pumpAndSettle();
    expect(await answered(tester, answer), AppExitResponse.exit);
    expect(savedTo, ['${testDirs.documents}/Closing.mm6']);
    c.read(appNoticeProvider.notifier).clear();
  });

  testWidgets('the history list jumps to any step', (tester) async {
    await pumpShell(tester);
    pn().addPattern();
    pn().addPattern();
    pn().renamePattern('Third');
    await tester.pump();
    unawaited(showHistoryDialog(tester.element(find.byType(HintBar))));
    await tester.pumpAndSettle();
    expect(find.text(l.historyStart), findsOneWidget);
    expect(find.text(l.histAddPattern), findsNWidgets(2));

    await tester.tap(find.text(l.historyStart));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).patterns.length, 1);
    expect(pn().history.redoEntries, hasLength(3));
    expect(c.read(documentProvider).dirty, isFalse, reason: 'back at the start');

    await tester.tap(find.text(l.histAddPattern).last);
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).patterns.length, 3);
    expect(pn().history.redoEntries, hasLength(1));
  });
}
