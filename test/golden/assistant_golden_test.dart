// Pictures of the AI assistant and of Settings › AI · MCP. Update with:
//   flutter test --update-goldens test/golden/assistant_golden_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/features/assistant/ai_prefs.dart';
import 'package:edner_records_6/features/assistant/assistant_chat.dart';
import 'package:edner_records_6/features/assistant/mcp_state.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_narration.dart';
import '../helpers/test_app.dart';

class _Mcp extends McpServerNotifier {
  @override
  McpState build() => ref.watch(aiPrefsProvider.select((p) => p.mcpOn))
      ? const McpState(McpPhase.running, client: 'Claude Code')
      : const McpState(McpPhase.off);
}

const _talk = {
  'en': (
    'Make a calm beat with electric piano, 8 bars',
    'I will start with drums and chords in A minor.',
    '**Ready**: 8 bars at 84 BPM.\n- Drums: kick, snare and hats\n- Electric piano: Am7, Fmaj7, C, G\nPress Space to hear it. Shall I add a bass?',
    'Yes, and a short spoken intro',
  ),
  'fa': (
    'یک بیت آرام با پیانوی الکتریک بساز، ۸ میزان',
    'با درام و آکوردهای لا مینور شروع می‌کنم.',
    '**آماده است**: ۸ میزان با سرعت ۸۴.\n- درام: کیک، اسنیر و هت\n- پیانوی الکتریک: Am7، Fmaj7، C، G\nبرای شنیدن Space را بزنید. بیس هم اضافه کنم؟',
    'بله، و یک مقدمهٔ گفتاری کوتاه',
  ),
};

void main() {
  late FakeAi ai;
  late ProviderContainer c;
  late BuildContext context;

  Future<void> pumpShell(WidgetTester tester, String lang, String theme, Map<String, Object> more) async {
    ai = FakeAi();
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, theme: theme, more: {'input.folder': r'D:\Audio\Recordings', ...more}),
        extraOverrides: [
          ...narrationOverrides(FakeNarration(), FakeHost(), files: {}),
          ...ai.overrides,
          mcpServerProvider.overrideWith(_Mcp.new),
        ],
      ),
    );
    await settleAll(tester);
    context = tester.element(find.byType(HintBar));
    c = ProviderScope.containerOf(context);
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa'), ('dark', 'fa'), ('light', 'en')]) {
    testWidgets('the assistant · $theme · $lang', (tester) async {
      await pumpShell(tester, lang, theme, {'ai.claude.apiKey': 'c', 'narration.enabled': true});
      final (ask, plan, done, more) = _talk[lang]!;
      AiToolCall call(String name, Map<String, Object?> a) => AiToolCall(id: name, name: name, arguments: a);
      ai.script.addAll([
        (_, _, _) => AiTurn(
          text: plan,
          calls: [
            call('set_song', {'tempo': 84}),
            call('add_channels', {
              'channels': [
                {'name': 'Keys', 'sound': 'orbit:Electric Piano'},
              ],
            }),
            call('write_pattern', {'pattern': 999, 'parts': <Object>[]}),
            call('write_pattern', {
              'bars': 2,
              'parts': [
                {'channel': 1, 'grid': 'x---'},
              ],
            }),
          ],
          stop: AiStop.tools,
        ),
        says(done),
        waits(),
      ]);
      c.read(workspaceProvider.notifier).show(PanelId.assistant);
      c.read(assistantChatProvider.notifier).send(ask);
      await tester.pumpAndSettle();
      c.read(assistantChatProvider.notifier).send(more);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(Mm6App), matchesGoldenFile('../../docs/design/assistant_${theme}_$lang.png'));
      c.read(assistantChatProvider.notifier).stop();
      await tester.pumpAndSettle();
    });
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    testWidgets('AI settings · $theme · $lang', (tester) async {
      // The settings offer the error log when an earlier test left one.
      final logs = Directory(testDirs.logs);
      if (logs.existsSync()) logs.deleteSync(recursive: true);
      await pumpShell(tester, lang, theme, {
        'ai.claude.apiKey': 'c',
        'ai.gemini.apiKey': 'g',
        'ai.claude.model': 'model-a',
        'ai.gemini.model': 'model-b',
        'ai.mcp.enabled': true,
        'ai.mcp.token': 'T',
      });
      final l = L10n.of(context);
      unawaited(showMm6SettingsDialog(context, at: SettingsPlace.ai));
      await tester.pumpAndSettle();
      final dialog = find.descendant(of: find.byType(SettingsDialog), matching: find.byType(Mm6Dialog));
      await expectLater(dialog, matchesGoldenFile('../../docs/design/ai_settings_${theme}_$lang.png'));
      await tester.ensureVisible(find.text(l.mcpWebNote));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(dialog, matchesGoldenFile('../../docs/design/mcp_settings_${theme}_$lang.png'));
    });
  }

  testWidgets('before the first message', (tester) async {
    await pumpShell(tester, 'fa', 'dark', const {});
    c.read(workspaceProvider.notifier).show(PanelId.assistant);
    await tester.pumpAndSettle();
    await expectLater(find.byType(Mm6App), matchesGoldenFile('../../docs/design/assistant_welcome_dark_fa.png'));
  });
}
