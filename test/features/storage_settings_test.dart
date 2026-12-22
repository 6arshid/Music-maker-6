import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/bidi.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/settings/storage_settings.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/storage.dart';

import '../helpers/test_app.dart';

void main() {
  late L10n l;
  late ProviderContainer c;
  final asked = <StorageQuery>[];

  Future<void> open(WidgetTester tester, StorageReport Function() report, {bool narration = false}) async {
    asked.clear();
    tester.view
      ..physicalSize = const Size(1440, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(more: {'narration.enabled': narration}),
        meter: (q) async {
          asked.add(q);
          return report();
        },
      ),
    );
    await settleAll(tester);
    final context = tester.element(find.byType(HintBar));
    l = L10n.of(context);
    c = ProviderScope.containerOf(context);
  }

  Future<void> settings(WidgetTester tester) async {
    unawaited(showMm6SettingsDialog(tester.element(find.byType(HintBar))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(StorageSettings));
    await tester.pumpAndSettle();
  }

  String mb(int n) => ownDirection('$n MB');
  const size = 1024 * 1024;

  testWidgets('sounds of opened projects: size, and what can go', (tester) async {
    final tmp = Directory(testDirs.media)..createSync(recursive: true);
    addTearDown(() => tmp.deleteSync(recursive: true));
    final file = File('${tmp.path}/a.wav')..writeAsStringSync('x');
    var used = 30 * size;
    await open(
      tester,
      () => StorageReport(
        mediaSize: used,
        unusedMedia: [if (file.existsSync()) StoredFile(file.path, 20 * size)],
        narrationSize: size,
      ),
    );
    await settings(tester);
    expect(find.text(l.setStorageUnused(mb(30), mb(20))), findsOneWidget);
    expect(find.text(l.setStorageTakes), findsNothing, reason: 'narration is off: no trace of it');

    used = 10 * size;
    await tester.tap(find.text(l.setStorageClear));
    for (var i = 0; i < 3; i++) {
      await settleAll(tester);
    }
    expect(file.existsSync(), isFalse);
    expect(find.text(l.setStorageAllUsed(mb(10))), findsOneWidget);
    expect(tester.widget<Mm6Button>(find.widgetWithText(Mm6Button, l.setStorageClear)).onPressed, isNull);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('takes are only deleted after a question', (tester) async {
    final tmp = Directory(testDirs.narration)..createSync(recursive: true);
    addTearDown(() => tmp.deleteSync(recursive: true));
    final file = File('${tmp.path}/take-20260101-120000-1.wav')..writeAsStringSync('x');
    await open(
      tester,
      () => StorageReport(narrationSize: 20 * size, unusedTakes: [StoredFile(file.path, 20 * size)]),
      narration: true,
    );
    await settings(tester);
    final clear = find.widgetWithText(Mm6Button, l.setStorageClear).last;
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text(l.setStorageTakesMessage('1', mb(20))), findsOneWidget);
    await tester.tap(find.text(l.dialogCancel));
    await settleAll(tester);
    expect(file.existsSync(), isTrue);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.setStorageDelete));
    for (var i = 0; i < 3; i++) {
      await settleAll(tester);
    }
    expect(file.existsSync(), isFalse);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('undo steps count as in use', (tester) async {
    await open(tester, () => const StorageReport());
    final pn = c.read(projectProvider.notifier);
    pn.addClips(
      [const Clip(id: 0, trackId: 0, kind: ClipKind.audio, start: 0, length: 960, sampleId: r'file:C:\x\gone.wav')],
      [0],
    );
    pn.undo();
    await settings(tester);
    expect(c.read(projectProvider).arrangement.clips, isEmpty);
    expect(asked.single.used, {r'C:\x\gone.wav'});
    expect(asked.single.media, testDirs.media);
  });

  testWidgets('says why nothing can be deleted', (tester) async {
    await open(tester, () => const StorageReport(mediaSize: size, otherSession: true));
    await settings(tester);
    expect(find.text(l.setStorageOther), findsOneWidget);
  });
}
