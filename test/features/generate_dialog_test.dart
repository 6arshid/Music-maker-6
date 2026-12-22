import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/features/generate/generate_dialog.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('a part from a description lands on a new track as one undo step', (tester) async {
    await prepareAssets(tester);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = await testPrefs();
    await tester.pumpWidget(testApp(prefs));
    await settleAll(tester);
    final ctx = tester.element(find.byType(HintBar));
    final l = L10n.of(ctx);
    final c = ProviderScope.containerOf(ctx);
    final before = c.read(projectProvider);

    unawaited(showGenerateDialog(ctx));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(Mm6TextField), 'a busy funk bass line, 8 bars');
    await tester.tap(find.widgetWithText(Mm6Button, l.genPromptRead));
    await tester.pumpAndSettle();
    expect(find.text('Syncopated funk'), findsOneWidget);

    await tester.tap(find.widgetWithText(Mm6Button, l.genGenerate));
    await settleAll(tester);
    final p = c.read(projectProvider);
    final a = p.arrangement;
    expect(a.tracks.length, before.arrangement.tracks.length + 1);
    final clip = a.clips.single;
    expect(clip.isPattern, isTrue);
    expect(clip.length, 8 * 4 * ppq);
    final bass = p.channels.last;
    expect(bass.instrument.kind, InstrumentKind.orbit);
    expect(p.patternById(clip.patternId)!.notesOf(bass.id), isNotEmpty);
    expect(a.chords, isNotEmpty, reason: 'the chords it played are written down');
    expect(find.textContaining('8'), findsWidgets);

    // Another take replaces the first.
    await tester.tap(find.widgetWithText(Mm6Button, l.genAgain));
    await settleAll(tester);
    expect(c.read(projectProvider).arrangement.clips.length, 1);
    expect(c.read(projectProvider).arrangement.tracks.length, before.arrangement.tracks.length + 1);

    c.read(projectProvider.notifier).undo();
    expect(c.read(projectProvider).arrangement.clips, isEmpty);
    expect(c.read(projectProvider).channels.length, before.channels.length);
  });
}
