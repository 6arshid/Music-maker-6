// Goldens of the editor windows, the quick guide and the list of shortcuts;
// they are also the documentation pictures in docs/design.
// Update with: flutter test --update-goldens test/golden

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/key_combo.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/about/about_dialog.dart';
import 'package:edner_records_6/features/automation/automation_editor.dart';
import 'package:edner_records_6/features/help/quick_guide.dart';
import 'package:edner_records_6/features/help/tour.dart';
import 'package:edner_records_6/features/project/bring_over.dart';
import 'package:edner_records_6/services/import/foreign_project.dart';
import 'package:edner_records_6/features/instruments/channel_window.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/playlist/audio_clip_window.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/features/shortcuts/commands.dart';
import 'package:edner_records_6/features/shortcuts/shortcuts_dialog.dart';
import 'package:edner_records_6/features/shortcuts/shortcuts_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/plugins.dart';
import '../helpers/test_app.dart';

void main() {
  late ProviderContainer c;
  late BuildContext context;

  Future<void> pumpShell(
    WidgetTester tester,
    String lang,
    String theme, {
    Size size = const Size(1440, 900),
    FakeEngineApi? engine,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, theme: theme),
        engine: engine ?? FakeEngineApi(),
      ),
    );
    await settleAll(tester);
    context = tester.element(find.byType(HintBar));
    c = ProviderScope.containerOf(context);
  }

  Future<void> shot(String name) =>
      expectLater(find.byType(Directionality).first, matchesGoldenFile('../../docs/design/$name.png'));

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    testWidgets('editor windows · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme);
      final l = L10n.of(context);
      final pn = c.read(projectProvider.notifier);
      final wn = c.read(windowsProvider.notifier);
      final lead = pn.addInstrumentChannel(
        Instrument.trio(trioPresets.firstWhere((p) => p.name == 'Acid Line').values, 'Acid Line'),
        'Acid Line',
      );
      pn.addClips(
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
        [0],
      );
      final audio = c.read(projectProvider).arrangement.clips.single.id;
      final auto = pn.addAutomationClip(synthTarget(lead, 'cutoff'), 'Acid Line · Cutoff', 0.3, 0, 16 * ppq);
      pn.setAutomationPoints(auto, const [
        AutoPoint(0, 0.15),
        AutoPoint(6 * ppq, 0.8),
        AutoPoint(8 * ppq, 0.35),
        AutoPoint(16 * ppq, 0.95),
      ]);
      c.read(workspaceProvider.notifier).close(PanelId.mixer);
      void at(WindowKind kind, int id, Rect rect) => wn
        ..open(kind, id, size: rect.size, min: const Size(200, 100))
        ..reshape(id, (_) => rect);
      at(WindowKind.audio, audio, const Rect.fromLTWH(874, 8, 558, 376));
      at(WindowKind.automation, auto, const Rect.fromLTWH(874, 392, 558, 418));
      at(WindowKind.channel, lead, const Rect.fromLTWH(8, 8, 858, 802));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(AutomationWindow), findsOneWidget);
      expect(find.byType(AudioClipWindow), findsOneWidget);
      expect(find.byType(ChannelWindow), findsOneWidget);
      expect(l.localeName, lang);
      await shot('windows_${theme}_$lang');
      wn.closeAll();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('plug-ins · $theme · $lang', (tester) async {
      final engine = FakeEngineApi()
        ..pluginText = ((id, v) => switch (id) {
          2 => '${v.toStringAsFixed(1)} s',
          3 => '${v.round()} ms',
          4 => const ['Hall', 'Plate', 'Chamber', 'Spring'][v.round()],
          5 => v > 0 ? 'On' : 'Off',
          6 || 7 => '${v.round()} Hz',
          8 || 12 => '${v.toStringAsFixed(1)} dB',
          10 => '${v.toStringAsFixed(1)} Hz',
          _ => v < 2 ? '${(v * 100).round()} %' : '${v.round()} %',
        })
        ..pluginParamList = [
          param(1, 'Size', group: 'Room', max: 100, def: 62),
          param(2, 'Decay', group: 'Room', max: 12, def: 2.4),
          param(3, 'Pre-delay', group: 'Room', max: 250, def: 18),
          param(4, 'Mode', group: 'Room', max: 3, def: 1, stepped: true),
          param(5, 'Freeze', group: 'Room', stepped: true),
          param(6, 'Low cut', group: 'Tone', min: 20, max: 1000, def: 180),
          param(7, 'High cut', group: 'Tone', min: 1000, max: 20000, def: 9000),
          param(8, 'Tilt', group: 'Tone', min: -6, max: 6),
          param(9, 'Drift', group: 'Motion', def: 0.3),
          param(10, 'Rate', group: 'Motion', max: 8, def: 0.7),
          param(11, 'Width', group: 'Out', max: 2, def: 1.2),
          param(12, 'Gain', group: 'Out', min: -24, max: 24),
        ];
      await pumpShell(tester, lang, theme, engine: engine);
      final pn = c.read(projectProvider.notifier);
      final fx = pn.addPluginEffect(1, 0, roomUse);
      final lost = pn.addPluginEffect(1, 1, const PluginUse(ref: keys, name: 'Shimmer', vendor: 'Test House'));
      final ch = pn.addInstrumentChannel(Instrument.plugin(keysUse), 'Keys');
      engine.showPlugins([
        view('fx:$fx', latency: 512, hasWindow: true),
        view('fx:$lost', ref: keys, status: PluginStatus.missing),
        view('ch:$ch', ref: keys),
      ]);
      c.read(mixerSelectionProvider.notifier).select(1);
      for (final (id, kind, rect) in [
        (ch, WindowKind.channel, const Rect.fromLTWH(640, 8, 780, 560)),
        (lost, WindowKind.effect, const Rect.fromLTWH(8, 400, 620, 160)),
        (fx, WindowKind.effect, const Rect.fromLTWH(8, 8, 620, 384)),
      ]) {
        c.read(windowsProvider.notifier)
          ..open(kind, id, size: rect.size, min: const Size(200, 100))
          ..reshape(id, (_) => rect);
      }
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await shot('plugins_${theme}_$lang');
      c.read(windowsProvider.notifier).closeAll();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('shortcuts · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme, size: const Size(900, 1000));
      c.read(shortcutsProvider.notifier)
        ..assign(AppCommand.playStop, const KeyCombo(LogicalKeyboardKey.f3))
        ..remove(AppCommand.importMidi, const KeyCombo(LogicalKeyboardKey.f3));
      unawaited(showShortcutsDialog(context));
      await tester.pumpAndSettle();
      await settleAll(tester);
      await shot('shortcuts_${theme}_$lang');
      await tester.tap(find.text(L10n.of(context).keysTabMouse));
      await tester.pumpAndSettle();
      await shot('shortcuts_mouse_${theme}_$lang');
    });

    testWidgets('quick guide · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme, size: const Size(900, 1000));
      unawaited(showQuickGuide(context));
      await tester.pumpAndSettle();
      await settleAll(tester);
      await shot('guide_${theme}_$lang');
    });

    testWidgets('about · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme, size: const Size(900, 1000));
      unawaited(showMm6AboutDialog(context));
      await tester.pumpAndSettle();
      await settleAll(tester);
      expect(find.textContaining('Edner Magby'), findsOneWidget);
      expect(find.text(AboutInfo.repository), findsOneWidget);
      await shot('about_${theme}_$lang');
    });

    testWidgets('tour · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme);
      unawaited(showTour(context, context as WidgetRef));
      await tester.pumpAndSettle();
      final next = lang == 'fa' ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
      for (var step = 1; step <= 10; step++) {
        await settleAll(tester);
        if (const {1, 3, 5, 9, 10}.contains(step)) await shot('tour_${step}_${theme}_$lang');
        await tester.sendKeyEvent(next);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a project only its own program can read · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme, size: const Size(900, 700));
      unawaited(showBringOver(context, ClosedProgram.cubase, name: 'Night Drive.cpr'));
      await tester.pumpAndSettle();
      await settleAll(tester);
      await shot('bring_over_${theme}_$lang');
    });

    testWidgets('sample song · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme);
      final start = builtinTemplate(BuiltinTemplate.song, L10n.of(context));
      c.read(documentProvider.notifier).load(start.project, start.song);
      await tester.pumpAndSettle();
      c.read(playlistProvider.notifier).fit(start.project.arrangement.end, 8);
      await settleAll(tester);
      await shot('sample_song_${theme}_$lang');
    });
  }
}
