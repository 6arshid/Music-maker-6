import 'package:flutter/material.dart' show TextField;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/browser/browser_panel.dart';
import 'package:edner_records_6/features/narration/narration_panel.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/fake_narration.dart';
import '../helpers/test_app.dart';

/// Typing in the main window: the field's keys belong to the field, all
/// others still to the app.
void main() {
  late ProviderContainer c;

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(more: {'narration.enabled': true}),
        extraOverrides: narrationOverrides(FakeNarration(), FakeHost()),
      ),
    );
    await settleAll(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
  }

  Finder fieldIn(Type panel) => find.descendant(of: find.byType(panel), matching: find.byType(TextField));
  String textOf(WidgetTester tester, Finder f) => tester.widget<TextField>(f).controller!.text;
  bool playing() => c.read(transportProvider).playing;

  /// Presses [key] (with Ctrl); true = the app used it, so the system does
  /// not type it.
  Future<bool> press(WidgetTester tester, LogicalKeyboardKey key, {bool ctrl = false, bool shift = false}) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final used = await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    return used;
  }

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('Space types a space in every field of the window', (tester) async {
    await pumpShell(tester);
    for (final f in [fieldIn(BrowserPanel), fieldIn(NarrationPanel).first]) {
      await tester.tap(f);
      await tester.pump();
      expect(await press(tester, LogicalKeyboardKey.space), isFalse, reason: 'left to the system, which types it');
      expect(playing(), isFalse);
    }
  }, variant: windows);

  testWidgets('after a click next to the field, the keys are the app\'s again', (tester) async {
    await pumpShell(tester);
    for (final f in [fieldIn(BrowserPanel), fieldIn(NarrationPanel).first]) {
      await tester.tap(f);
      await tester.pump();
      await tester.tapAt(tester.getCenter(find.byType(HintBar)));
      await tester.pump();
      expect(await press(tester, LogicalKeyboardKey.space), isTrue);
      expect(playing(), isTrue);
      await press(tester, LogicalKeyboardKey.space);
      expect(playing(), isFalse);
    }
  }, variant: windows);

  testWidgets('Ctrl+Z takes back typing in the script, and the project\'s step in a line', (tester) async {
    await pumpShell(tester);
    final pn = c.read(projectProvider.notifier);
    pn.addNarrationLines(['first line']);
    await tester.pump(const Duration(seconds: 1));

    final script = fieldIn(NarrationPanel).first;
    await tester.tap(script);
    await tester.enterText(script, 'hello');
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(script, 'hello world');
    await tester.pump(const Duration(seconds: 1));
    await press(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(textOf(tester, script), 'hello');
    expect(c.read(projectProvider).narration.lines, hasLength(1), reason: 'the project is left alone');
    await press(tester, LogicalKeyboardKey.keyY, ctrl: true);
    expect(textOf(tester, script), 'hello world');

    final line = fieldIn(NarrationPanel).last;
    await tester.tap(line);
    await tester.enterText(line, 'first line, longer');
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(projectProvider).narration.lines.single.text, 'first line, longer');
    await press(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(c.read(projectProvider).narration.lines.single.text, 'first line');
    expect(textOf(tester, line), 'first line');
    await press(tester, LogicalKeyboardKey.keyZ, ctrl: true, shift: true);
    expect(textOf(tester, line), 'first line, longer');
  }, variant: windows);
}
