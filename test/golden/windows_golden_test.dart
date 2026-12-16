// Goldens of the editor windows, the quick guide and the list of shortcuts;
// they are also the documentation pictures in docs/design.
// Update with: flutter test --update-goldens test/golden

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/key_combo.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/features/automation/automation_editor.dart';
import 'package:music_maker_6/features/help/quick_guide.dart';
import 'package:music_maker_6/features/instruments/channel_window.dart';
import 'package:music_maker_6/features/playlist/audio_clip_window.dart';
import 'package:music_maker_6/features/playlist/playlist_state.dart';
import 'package:music_maker_6/features/project/document.dart';
import 'package:music_maker_6/features/project/templates.dart';
import 'package:music_maker_6/features/shortcuts/commands.dart';
import 'package:music_maker_6/features/shortcuts/shortcuts_dialog.dart';
import 'package:music_maker_6/features/shortcuts/shortcuts_state.dart';
import 'package:music_maker_6/features/workspace/hint_bar.dart';
import 'package:music_maker_6/features/workspace/windows_state.dart';
import 'package:music_maker_6/features/workspace/workspace_state.dart';
import 'package:music_maker_6/l10n/app_localizations.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late ProviderContainer c;
  late BuildContext context;

  Future<void> pumpShell(WidgetTester tester, String lang, String theme, {Size size = const Size(1440, 900)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, theme: theme),
        engine: FakeEngineApi(),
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
