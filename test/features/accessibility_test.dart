// What people get who work with the keyboard or a screen reader, or need
// stronger contrast or less motion.
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/core/theme/theme.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/design/dropdown.dart';
import 'package:edner_records_6/design/hint.dart';
import 'package:edner_records_6/design/knob.dart';
import 'package:edner_records_6/design/pick_list.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/about/about_dialog.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/help/formats.dart';
import 'package:edner_records_6/features/help/quick_guide.dart';
import 'package:edner_records_6/features/help/tour.dart';
import 'package:edner_records_6/features/narration/voicestudio_install_dialog.dart';
import 'package:edner_records_6/features/project/bring_over.dart';
import 'package:edner_records_6/features/project/export_dialog.dart';
import 'package:edner_records_6/features/project/history_dialog.dart';
import 'package:edner_records_6/features/project/project_actions.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/shortcuts/shortcuts_dialog.dart';
import 'package:edner_records_6/features/sync/sync_dialogs.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll_state.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/features/workspace/workspace_view.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/import/foreign_project.dart';

import '../helpers/fake_narration.dart';
import '../helpers/semantics.dart';
import '../helpers/test_app.dart';

void main() {
  late ProviderContainer c;
  late BuildContext context;
  final problems = <String>[];
  setUp(problems.clear);

  void found(String where, WidgetTester tester) =>
      problems.addAll([for (final p in spokenProblems(tester)) '$where: $p']);

  ProjectNotifier pn() => c.read(projectProvider.notifier);

  Future<void> pumpShell(
    WidgetTester tester, {
    String lang = 'en',
    Map<String, Object> more = const {},
    Size size = const Size(1440, 1000),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, more: more),
        engine: FakeEngineApi(),
        extraOverrides: narrationOverrides(FakeNarration(), FakeHost(), files: {}),
      ),
    );
    await settleAll(tester);
    context = tester.element(find.byType(HintBar));
    c = ProviderScope.containerOf(context);
  }

  Future<void> few(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  for (final lang in const ['en', 'fa']) {
    group('everything that can be used has a name · $lang', () {
      testWidgets('panels', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpShell(tester, lang: lang, more: {'narration.enabled': true});
        found('at the start', tester);
        final ids = pn().addNarrationLines(const ['One.', 'Two.']);
        expect(ids, hasLength(2));
        for (final p in PanelId.values) {
          c.read(workspaceProvider.notifier).show(p);
          await few(tester);
          found(p.name, tester);
        }
        expect(problems, isEmpty);
        handle.dispose();
      });

      testWidgets('windows', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpShell(tester, lang: lang);
        final wn = c.read(windowsProvider.notifier);
        Future<void> check(WindowKind kind, int id, String what) async {
          wn.open(kind, id, size: const Size(900, 900), min: const Size(200, 100));
          await few(tester);
          found(what, tester);
          wn.closeAll();
          await few(tester);
        }

        for (final i in [
          const Instrument.sampler(),
          Instrument.trio(),
          Instrument.orbit(),
          Instrument.kit(),
          Instrument.soundFont(r'D:\Fonts\some.sf2'),
        ]) {
          await check(WindowKind.channel, pn().addInstrumentChannel(i, i.kind.name), i.kind.name);
        }
        for (final kind in fxKindSpecs) {
          final id = pn().addEffect(1, 0, kind.code);
          await check(WindowKind.effect, id, kind.name);
          pn().removeEffect(1, 0);
        }
        final auto = pn().addAutomationClip(insertTarget(1, 'vol'), 'Volume', 0.5, 0, 4 * ppq);
        await check(WindowKind.automation, auto, 'automation');
        pn().addClips(
          [
            const Clip(
              id: 0,
              trackId: 0,
              kind: ClipKind.audio,
              start: 0,
              length: 4 * ppq,
              sampleId: 'builtin:crash',
              name: 'Crash',
            ),
          ],
          [1],
        );
        final audio = c.read(projectProvider).arrangement.clips.last.id;
        await check(WindowKind.audio, audio, 'audio clip');
        await tester.pump(const Duration(seconds: 1));
        expect(problems, isEmpty);
        handle.dispose();
      });

      testWidgets('the tour', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpShell(tester, lang: lang, more: {'narration.enabled': true});
        unawaited(showTour(context, context as WidgetRef));
        await few(tester);
        final next = lang == 'fa' ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
        for (var i = 0; i < 11; i++) {
          found('step ${i + 1}', tester);
          tester.takeAnnouncements();
          await tester.sendKeyEvent(next);
          await few(tester);
          if (i < 10) expect(tester.takeAnnouncements(), hasLength(1));
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await few(tester);
        expect(find.byType(Tour), findsNothing);
        expect(problems, isEmpty);
        handle.dispose();
      });

      testWidgets('dialogs', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpShell(tester, lang: lang, more: {'narration.enabled': true});
        pn().setStep(c.read(projectProvider).channels.first.id, 3, true);
        for (final (name, show) in <(String, Future<void> Function(BuildContext))>[
          ('settings', showMm6SettingsDialog),
          ('shortcuts', showShortcutsDialog),
          ('quick guide', showQuickGuide),
          ('formats', (x) => showFormats(x, x as WidgetRef)),
          for (final x in ClosedProgram.values) (x.title, (y) => showBringOver(y, x, name: 'Song')),
          ('history', showHistoryDialog),
          ('export', showExportDialog),
          ('about', showMm6AboutDialog),
          ('install', showVoiceStudioInstallDialog),
          ('devices', showSyncDialog),
          ('older versions', showOlderVersions),
          ('missing files', (x) => showMissingFiles(x, const [r'D:\Audio\kick.wav'])),
        ]) {
          unawaited(show(context));
          await few(tester);
          expect(find.byType(HintBar), findsOneWidget);
          found(name, tester);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await few(tester);
        }
        expect(problems, isEmpty);
        handle.dispose();
      });
    });
  }

  const windows = TargetPlatformVariant({TargetPlatform.windows});
  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await few(tester);
  }

  List<String> said(WidgetTester tester) => [for (final a in tester.takeAnnouncements()) a.message];

  group('with the keyboard', () {
    testWidgets('Tab reaches the controls and shows what they do', variant: windows, (tester) async {
      await pumpShell(tester);
      final hints = <String>{};
      for (var i = 0; i < 12; i++) {
        await press(tester, LogicalKeyboardKey.tab);
        if (c.read(hintProvider) case final h?) hints.add(h);
      }
      expect(hints.length, greaterThan(6), reason: '$hints');
    });

    testWidgets('a value is typed for a knob', variant: windows, (tester) async {
      await pumpShell(tester);
      final id = pn().addInstrumentChannel(Instrument.trio(), 'Trio');
      c
          .read(windowsProvider.notifier)
          .open(WindowKind.channel, id, size: const Size(900, 700), min: const Size(200, 100));
      await few(tester);
      final knobs = find.descendant(of: find.byType(WindowLayer), matching: find.byType(Mm6Knob));
      final knob = tester
          .widgetList<Mm6Knob>(knobs)
          .toList()
          .indexWhere((k) => (k.valueText?.call(0) ?? '').contains('%'));
      expect(knob, greaterThanOrEqualTo(0));
      Focus.of(tester.element(find.descendant(of: knobs.at(knob), matching: find.byType(CustomPaint)).last))
          .requestFocus();
      await few(tester);
      await press(tester, LogicalKeyboardKey.enter);
      final field = find.descendant(of: find.byType(Mm6Dialog), matching: find.byType(EditableText));
      expect(field, findsOneWidget);
      await tester.enterText(field, '25%');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await few(tester);
      expect(field, findsNothing);
      expect(
        tester.widget<Mm6Knob>(knobs.at(knob)).valueText!(tester.widget<Mm6Knob>(knobs.at(knob)).value),
        contains('25'),
      );
    });

    testWidgets('a drop-down goes through its options, Enter opens it', variant: windows, (tester) async {
      await prepareAssets(tester);
      var value = 2;
      await tester.pumpWidget(
        testApp(
          await testPrefs(),
          home: StatefulBuilder(
            builder: (context, set) => Center(
              child: Mm6Dropdown<int>(
                semanticLabel: 'Number',
                value: value,
                options: const [(1, 'one'), (2, 'two'), (3, 'three')],
                onChanged: (v) => set(() => value = v),
              ),
            ),
          ),
        ),
      );
      await settleAll(tester);
      await press(tester, LogicalKeyboardKey.tab);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(value, 3);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(value, 3);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(value, 1);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('three'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);
      expect(value, 2);
    });

    testWidgets('a pick list says the row it goes to', variant: windows, (tester) async {
      final handle = tester.ensureSemantics();
      await prepareAssets(tester);
      var at = 0;
      await tester.pumpWidget(
        testApp(
          await testPrefs(),
          home: StatefulBuilder(
            builder: (context, set) => Center(
              child: SizedBox(
                height: 120,
                child: PickList(
                  label: 'Presets',
                  count: 50,
                  chosen: at,
                  autofocus: true,
                  onChoose: (i) => set(() => at = i),
                  nameOf: (i) => 'Preset $i',
                  rowBuilder: (_, i) => Text('$i'),
                ),
              ),
            ),
          ),
        ),
      );
      await settleAll(tester);
      said(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(at, 1);
      expect(said(tester), ['Preset 1']);
      await press(tester, LogicalKeyboardKey.end);
      expect(at, 49);
      expect(find.text('49'), findsOneWidget, reason: 'it is scrolled to');
      await press(tester, LogicalKeyboardKey.pageUp);
      expect(at, inInclusiveRange(40, 48));
      await press(tester, LogicalKeyboardKey.home);
      expect(at, 0);
      handle.dispose();
    });

    testWidgets('the menu key opens the menu of the selected clip; Enter opens the clip', variant: windows, (
      tester,
    ) async {
      await pumpShell(tester);
      final l = L10n.of(context);
      final p = c.read(projectProvider);
      final ids = pn().addClips(
        [Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: 0, length: 4 * ppq, patternId: p.pattern.id)],
        [1],
      );
      c.read(workspaceProvider.notifier).show(PanelId.playlist);
      c.read(playlistProvider.notifier).select(ids);
      await few(tester);
      await press(tester, LogicalKeyboardKey.contextMenu);
      expect(find.text(l.plClipOpenPattern), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text(l.plClipOpenPattern), findsNothing);
      await press(tester, LogicalKeyboardKey.f10, shift: true);
      expect(find.text(l.plClipOpenPattern), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    });

    testWidgets('the points of an automation clip', variant: windows, (tester) async {
      final handle = tester.ensureSemantics();
      await pumpShell(tester);
      final id = pn().addAutomationClip(insertTarget(1, 'vol'), 'Volume', 0.5, 0, 4 * ppq);
      List<AutoPoint> points() => c.read(projectProvider).arrangement.clipById(id)!.points;
      final before = points().length;
      c
          .read(windowsProvider.notifier)
          .open(WindowKind.automation, id, size: const Size(760, 320), min: const Size(200, 100));
      await few(tester);
      said(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(said(tester).single, startsWith('Point 1: bar 1'));
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(points().first.value, closeTo(0.55, 1e-9));
      await press(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(points().first.value, closeTo(0.54, 1e-9));
      await press(tester, LogicalKeyboardKey.enter);
      expect(points(), hasLength(before + 1));
      final added = points()[1];
      expect(added.value, closeTo(0.54, 1e-9));
      await press(tester, LogicalKeyboardKey.arrowRight, shift: true);
      expect(points()[1].tick, greaterThan(added.tick));
      await press(tester, LogicalKeyboardKey.delete);
      expect(points(), hasLength(before));
      expect(said(tester), contains(L10n.of(context).spokenPointDeleted));
      handle.dispose();
    });
  });

  group('with a screen reader', () {
    testWidgets('notes and clips have names, and moves are said', variant: windows, (tester) async {
      final handle = tester.ensureSemantics();
      await pumpShell(tester);
      final channel = c.read(projectProvider).channels.first;
      c.read(rackViewProvider.notifier).select(channel.id);
      pn().setNotes(channel.id, const [
        Note(start: 0, length: stepTicks, key: 60),
        Note(start: ppq + stepTicks, length: 2 * stepTicks, key: 64),
      ], label: 'notes');
      c.read(workspaceProvider.notifier).show(PanelId.pianoRoll);
      await few(tester);
      expect(spokenNames(tester), containsAll(['C4, bar 1, 1 steps long', 'E4, bar 1, beat 2, step 2, 2 steps long']));
      c.read(pianoRollProvider.notifier).select([c.read(projectProvider).pattern.notesOf(channel.id).first]);
      await few(tester);
      said(tester);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(said(tester), ['C#4, bar 1, 1 steps long']);

      final p = c.read(projectProvider);
      pn().addClips(
        [Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: 4 * ppq, length: 4 * ppq, patternId: p.pattern.id)],
        [1],
      );
      c.read(workspaceProvider.notifier).show(PanelId.playlist);
      await few(tester);
      final track = c.read(projectProvider).arrangement.tracks[1].name;
      final name = '${p.pattern.name}, $track, bar 2, 1 bars long';
      expect(spokenNames(tester), contains(name));
      // Its press selects the clip.
      final node = spokenNodes(tester).firstWhere((n) => n.label == name);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await few(tester);
      expect(c.read(playlistProvider).selection, hasLength(1));
      said(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(said(tester), ['${p.pattern.name}, $track, bar 3, 1 bars long']);
      handle.dispose();
    });
  });

  testWidgets('high contrast: by the setting, or with a contrast theme of Windows', (tester) async {
    await pumpShell(tester);
    expect(context.colors, same(Mm6Colors.dark));
    c.read(settingsProvider.notifier).setHighContrast(true);
    await tester.pumpAndSettle();
    expect(context.colors.bg, Mm6Colors.darkContrast.bg);
    c.read(settingsProvider.notifier).setHighContrast(false);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    expect(context.colors.bg, Mm6Colors.darkContrast.bg);
  });
}
