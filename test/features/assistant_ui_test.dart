// The panel of the AI assistant and Settings › AI · MCP, the way they are
// used.
import 'dart:async';

import 'package:flutter/material.dart' show TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/design/dropdown.dart';
import 'package:edner_records_6/features/assistant/ai_prefs.dart';
import 'package:edner_records_6/features/assistant/ai_settings.dart';
import 'package:edner_records_6/features/assistant/assistant_chat.dart';
import 'package:edner_records_6/features/assistant/assistant_panel.dart';
import 'package:edner_records_6/features/assistant/mcp_state.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';
import 'package:edner_records_6/services/mcp/mcp_server.dart';
import 'package:edner_records_6/services/open_link.dart';

import '../helpers/fake_ai.dart';
import '../helpers/fake_narration.dart';
import '../helpers/test_app.dart';

/// The state of the server without opening a port.
class _Mcp extends McpServerNotifier {
  @override
  McpState build() => ref.watch(aiPrefsProvider.select((p) => p.mcpOn))
      ? const McpState(McpPhase.running, client: 'Claude Code')
      : const McpState(McpPhase.off);
}

void main() {
  late FakeAi ai;
  late List<Uri> links;
  late ProviderContainer c;
  late L10n l;

  Future<void> pumpShell(WidgetTester tester, {Map<String, Object> more = const {}, String lang = 'en'}) async {
    ai = FakeAi();
    links = [];
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, more: more),
        extraOverrides: [
          ...narrationOverrides(FakeNarration(), FakeHost(), files: {}),
          ...ai.overrides,
          mcpServerProvider.overrideWith(_Mcp.new),
          openLinkProvider.overrideWithValue((link) async {
            links.add(link);
            return true;
          }),
        ],
      ),
    );
    await settleAll(tester);
    final ctx = tester.element(find.byType(HintBar));
    l = L10n.of(ctx);
    c = ProviderScope.containerOf(ctx);
  }

  Finder button(String label) => find.byWidgetPredicate((w) => w is Mm6Button && (w.semanticLabel ?? w.label) == label);
  Finder inPanel(Finder f) => find.descendant(of: find.byType(AssistantPanel), matching: f);
  Finder inBlock(AiService s, Finder f) => find.descendant(of: find.byKey(ValueKey(s)), matching: f);

  Future<void> openPanel(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.pumpAndSettle();
    expect(find.byType(AssistantPanel), findsOneWidget);
  }

  Future<void> openSettings(WidgetTester tester) async {
    unawaited(showMm6SettingsDialog(tester.element(find.byType(HintBar)), at: SettingsPlace.ai));
    await tester.pumpAndSettle();
    expect(find.byType(AiSettings), findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('without a key the built-in assistant answers, and the panel leads to where models are added', (
    tester,
  ) async {
    await pumpShell(tester);
    await openPanel(tester);
    expect(c.read(aiPrefsProvider).service, AiService.builtin);
    expect(find.text(l.aiNoKeyYet), findsNothing);
    expect(inPanel(find.text(l.aiBuiltinWelcome)), findsOneWidget);
    expect(inPanel(find.text(l.aiBuiltinExample1)), findsOneWidget);
    await tap(tester, inPanel(button(l.aiAddModel)));
    expect(find.byType(AiSettings), findsOneWidget);
    expect(find.text(l.aiBuiltinOn), findsOneWidget);
    expect(tester.getRect(find.byKey(const ValueKey(AiService.claude))).top, lessThan(900), reason: 'it is in view');
  });

  testWidgets('asking for music', (tester) async {
    await pumpShell(tester, more: {'ai.gemini.apiKey': 'g-key'});
    await openPanel(tester);
    // An example is put into the field, not sent.
    await tap(tester, find.text(l.aiExampleBeat));
    final field = inPanel(find.byType(TextField));
    expect(tester.widget<TextField>(field).controller!.text, l.aiExampleBeat);
    expect(ai.sessions, isEmpty);

    final gate = Completer<void>();
    ai.script.addAll([
      (_, say, _) async {
        say('A moment. ');
        await gate.future;
        return const AiTurn(
          text: 'A moment. ',
          calls: [
            AiToolCall(id: '1', name: 'set_song', arguments: {'tempo': 84, 'swing': 40}),
          ],
          stop: AiStop.tools,
        );
      },
      says('**Ready**: press `Space`.'),
    ]);
    // Enter sends.
    await tester.enterText(field, 'Slower');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(inPanel(button(l.aiStop)), findsOneWidget);
    expect(find.textContaining('A moment.', findRichText: true), findsOneWidget);
    expect(tester.widget<Mm6Dropdown<AiService>>(inPanel(find.byType(Mm6Dropdown<AiService>))).onChanged, isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text(l.aiToolSong), findsOneWidget);
    expect(find.textContaining('Ready: press Space.', findRichText: true), findsOneWidget);
    expect(c.read(transportProvider).tempo, 84);
    expect(inPanel(button(l.aiStop)), findsNothing);

    // Its work is one step of undo, like work by hand.
    expect(c.read(projectProvider).swing, 0.4);
    c.read(projectProvider.notifier).undo();
    expect(c.read(projectProvider).swing, isNot(0.4));
    await tap(tester, inPanel(button(l.aiNewChat)));
    expect(find.text(l.aiExampleBeat), findsOneWidget);
  });

  testWidgets('Shift+Enter is a new line; typing does not play or cut anything', (tester) async {
    await pumpShell(tester, more: {'ai.gemini.apiKey': 'g-key'});
    await openPanel(tester);
    final field = inPanel(find.byType(TextField));
    await tester.enterText(field, 'One');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(ai.sessions, isEmpty);
    expect(c.read(transportProvider).playing, isFalse);
  });

  testWidgets('something went wrong, and again', (tester) async {
    await pumpShell(tester, more: {'ai.grok.apiKey': 'x-key'}, lang: 'fa');
    await openPanel(tester);
    ai.script.addAll([fails(AiErrorKind.noCredit), says('سلام.')]);
    c.read(assistantChatProvider.notifier).send('سلام');
    await tester.pumpAndSettle();
    expect(find.textContaining('Grok'), findsWidgets);
    await tap(tester, inPanel(button(l.aiRetry)));
    expect(find.textContaining('سلام.', findRichText: true), findsOneWidget);
    expect(inPanel(button(l.aiRetry)), findsNothing);
  });

  testWidgets('the conversation goes on while its panel is closed', (tester) async {
    await pumpShell(tester, more: {'ai.grok.apiKey': 'x-key'});
    await openPanel(tester);
    await tester.enterText(inPanel(find.byType(TextField)), 'half a tho');
    final gate = Completer<void>();
    ai.script.add((_, say, _) async {
      await gate.future;
      return const AiTurn(text: 'Here.');
    });
    c.read(assistantChatProvider.notifier).send('Hi');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AssistantPanel), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    await openPanel(tester);
    expect(find.textContaining('Here.', findRichText: true), findsOneWidget);
    expect(tester.widget<TextField>(inPanel(find.byType(TextField))).controller!.text, 'half a tho');
  });

  testWidgets('a key is entered for each service, and never shown again', (tester) async {
    await pumpShell(tester);
    await openSettings(tester);
    for (final s in AiService.values) {
      expect(find.byKey(ValueKey(s)), findsOneWidget);
    }
    await tap(tester, inBlock(AiService.deepseek, find.text(l.aiKeyGet)));
    expect(links.single.host, endsWith('deepseek.com'));

    for (final s in [AiService.deepseek, AiService.gemini]) {
      final field = inBlock(s, find.byType(TextField));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'secret-${s.name}');
      expect(tester.widget<TextField>(field).obscureText, isTrue);
      await tester.pump();
      await tap(tester, inBlock(s, button(l.aiKeySave)));
      expect(c.read(aiPrefsProvider).keyOf(s), 'secret-${s.name}');
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(inBlock(s, find.text(l.aiKeyGood('2'))), findsOneWidget);
    }
    expect(find.textContaining('secret-'), findsNothing);
    expect(ai.clients, [(AiService.deepseek, 'secret-deepseek'), (AiService.gemini, 'secret-gemini')]);
    expect(c.read(aiPrefsProvider).hasKey(AiService.claude), isFalse);

    await tap(tester, inBlock(AiService.deepseek, button(l.aiKeyRemoveOf('\u2066DeepSeek\u2069'))));
    expect(c.read(aiPrefsProvider).hasKey(AiService.deepseek), isFalse);
    expect(c.read(aiPrefsProvider).hasKey(AiService.gemini), isTrue);
  });

  testWidgets('ElevenLabs: a key, no model to choose, and voices without a speed', (tester) async {
    await pumpShell(tester, more: {'narration.enabled': true, 'narration.service': 'elevenlabs'});
    await openSettings(tester);
    const s = AiService.elevenlabs;
    await tester.ensureVisible(inBlock(s, find.byType(TextField)));
    await tester.enterText(inBlock(s, find.byType(TextField)), 'secret-el');
    await tester.pump();
    await tap(tester, inBlock(s, button(l.aiKeySave)));
    expect(ai.clients, [(s, 'secret-el')]);
    expect(inBlock(s, find.text(l.aiKeyWorks)), findsOneWidget);
    expect(inBlock(s, find.byType(Mm6Dropdown<String>)), findsNothing);
    expect(c.read(aiPrefsProvider).service, AiService.builtin, reason: 'it has voices, not answers');
  });

  testWidgets('a key that is refused says so', (tester) async {
    await pumpShell(tester);
    ai.modelsError = const AiException(AiErrorKind.unauthorized);
    await openSettings(tester);
    await tester.enterText(inBlock(AiService.claude, find.byType(TextField)), 'wrong');
    await tester.pump();
    await tap(tester, inBlock(AiService.claude, button(l.aiKeySave)));
    expect(inBlock(AiService.claude, find.textContaining('refuses the API key')), findsOneWidget);
  });

  testWidgets('the MCP server: on, its address, and the setup to copy', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await pumpShell(tester);
    await openSettings(tester);
    expect(find.text(l.mcpAddress), findsNothing);
    await tap(
      tester,
      find.descendant(
        of: find.ancestor(of: find.text(l.mcpServer), matching: find.byType(SettingsRow)),
        matching: find.text(l.narrOn),
      ),
    );
    expect(c.read(aiPrefsProvider).mcpOn, isTrue);
    expect(find.textContaining('Claude Code'), findsWidgets);
    expect(find.text('${McpServer.addressFor(AiPrefs.defaultMcpPort)}'), findsOneWidget);
    final token = c.read(aiPrefsProvider).mcpToken;
    expect(find.textContaining(token), findsNothing, reason: 'the secret is copied, not shown');

    await tap(tester, button('Claude Code'));
    expect(copied, allOf(startsWith('claude mcp add'), contains(token)));
    expect(find.text(l.mcpCopiedCommand), findsOneWidget);

    final port = find.byWidgetPredicate((w) => w is Mm6TextField && w.semanticLabel == l.mcpPort);
    await tester.ensureVisible(port);
    await tester.enterText(port, '80');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(l.mcpPortBad), findsOneWidget);
    await tester.enterText(port, '۷۰۰۰');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(c.read(aiPrefsProvider).mcpPort, 7000);
    expect(find.text(l.mcpPortBad), findsNothing);

    await tap(tester, button(l.mcpNewSecret));
    expect(c.read(aiPrefsProvider).mcpToken, isNot(token));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the voices of a service with a key are offered for narration', (tester) async {
    await pumpShell(tester, more: {'narration.enabled': true, 'ai.chatgpt.apiKey': 'o'});
    unawaited(showMm6SettingsDialog(tester.element(find.byType(HintBar))));
    await tester.pumpAndSettle();
    final choice = find.byWidgetPredicate((w) => w is Mm6Dropdown && w.semanticLabel == l.narrService);
    expect(choice, findsOneWidget);
    await tap(tester, choice);
    await tester.tap(find.text('ChatGPT').first);
    await tester.pumpAndSettle();
    expect(c.read(narrationPrefsProvider).cloud, AiService.chatgpt);
    expect(c.read(narrationPrefsProvider).serviceName, contains('ChatGPT'));
    expect(tester.takeException(), isNull);
  });
}
