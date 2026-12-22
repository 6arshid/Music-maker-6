import 'dart:convert';

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart' show TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/key_combo.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/live_input.dart';
import 'package:edner_records_6/features/browser/browser_panel.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/shortcuts/commands.dart';
import 'package:edner_records_6/features/shortcuts/shortcuts_dialog.dart';
import 'package:edner_records_6/features/shortcuts/shortcuts_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/panel_focus.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_app.dart';

const f3 = KeyCombo(LogicalKeyboardKey.f3);
const space = KeyCombo(LogicalKeyboardKey.space);
const ctrlM = KeyCombo(LogicalKeyboardKey.keyM, control: true);
const altM = KeyCombo(LogicalKeyboardKey.keyM, alt: true);

void main() {
  group('the key map', () {
    test('out of the box no key means two things at once', () {
      for (final a in AppCommand.values) {
        for (final b in AppCommand.values) {
          if (a.index >= b.index || !a.scope.overlaps(b.scope)) continue;
          expect(a.defaultKeys.toSet().intersection(b.defaultKeys.toSet()), isEmpty, reason: '${a.name} and ${b.name}');
        }
      }
    });

    test('out of the box every key can be given away and taken back', () {
      for (final c in AppCommand.values) {
        expect(c.defaultKeys.length, lessThanOrEqualTo(ShortcutsNotifier.maxKeys), reason: c.name);
        for (final k in c.defaultKeys) {
          expect(ShortcutsNotifier.allowed(k), isTrue, reason: '${c.name}: $k');
        }
      }
    });

    test('a Mac uses Command', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(AppCommand.saveProject.defaultKeys, const [KeyCombo(LogicalKeyboardKey.keyS, meta: true)]);
      expect(AppCommand.playStop.defaultKeys, const [space]);
      debugDefaultTargetPlatformOverride = null;
    });

    test('a key works where its command does', () {
      final map = ShortcutMap();
      expect(map.find(altM, PanelId.playlist), AppCommand.muteClips);
      expect(map.find(altM, PanelId.channelRack), AppCommand.muteChannel);
      expect(map.find(altM, PanelId.mixer), AppCommand.muteInsert);
      expect(map.find(altM, PanelId.browser), isNull);
      expect(map.find(altM, null), isNull);
      for (final panel in [null, ...PanelId.values]) {
        expect(map.find(space, panel), AppCommand.playStop);
      }
    });

    test('a key that is given away leaves the command that had it', () {
      final map = ShortcutMap({
        AppCommand.tapTempo: const [ctrlM],
      });
      expect(map.find(ctrlM, null), AppCommand.tapTempo);
      expect(map.keysOf(AppCommand.metronome), isEmpty);
      expect(map.isChanged(AppCommand.metronome), isTrue);
      expect(map.isChanged(AppCommand.tapTempo), isTrue);
      expect(map.isChanged(AppCommand.loop), isFalse);
      // Alt+M for a command that works everywhere takes it from all three.
      final wide = ShortcutMap({
        AppCommand.tapTempo: const [altM],
      });
      for (final p in PanelId.values) {
        expect(wide.find(altM, p), AppCommand.tapTempo);
      }
      // For the piano roll it can be another thing than in the playlist.
      final local = ShortcutMap({
        AppCommand.quantize: const [altM],
      });
      expect(local.find(altM, PanelId.pianoRoll), AppCommand.quantize);
      expect(local.find(altM, PanelId.playlist), AppCommand.muteClips);
    });

    testWidgets('hints name the key before their full stop', (tester) async {
      final map = ShortcutMap({AppCommand.loop: const []});
      for (final (lang, sep) in [('en', ', '), ('fa', '، ')]) {
        final l = lookupL10n(Locale(lang));
        String plain(String s) => s.replaceAll(RegExp('[\u2066-\u2069\u200e\u200f]'), '');
        expect(plain(map.hint(l, 'Stop.', const [AppCommand.playStop])), 'Stop (Space).');
        expect(plain(map.hint(l, 'Stop', const [AppCommand.playStop])), 'Stop (Space)');
        expect(plain(map.hint(l, 'Both.', const [AppCommand.undo, AppCommand.redo])), 'Both (Ctrl+Z${sep}Ctrl+Y).');
        expect(map.hint(l, 'Loop.', const [AppCommand.loop]), 'Loop.', reason: 'no key, nothing to say');
      }
    });
  });

  group('the saved shortcuts', () {
    late SharedPreferences prefs;

    Future<ProviderContainer> open([Map<String, Object> saved = const {}]) async {
      SharedPreferences.setMockInitialValues(saved);
      prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      return c;
    }

    ProviderContainer reopen() {
      final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      return c;
    }

    test('changes are kept, defaults are not written down', () async {
      final c = await open();
      final n = c.read(shortcutsProvider.notifier);
      expect(n.assign(AppCommand.playStop, f3), isTrue);
      expect(c.read(shortcutsProvider).keysOf(AppCommand.playStop), const [space, f3]);
      expect((jsonDecode(prefs.getString(ShortcutsNotifier.prefsKey)!) as Map).keys, ['playStop']);
      final again = reopen().read(shortcutsProvider);
      expect(again.keysOf(AppCommand.playStop), const [space, f3]);
      expect(again.find(f3, null), AppCommand.playStop);

      n.remove(AppCommand.playStop, f3);
      expect(prefs.getString(ShortcutsNotifier.prefsKey), isNull, reason: 'as out of the box');
      expect(c.read(shortcutsProvider).anyChanged, isFalse);
    });

    test('a command may lose all its keys', () async {
      final c = await open();
      c.read(shortcutsProvider.notifier).remove(AppCommand.playStop, space);
      expect(c.read(shortcutsProvider).keysOf(AppCommand.playStop), isEmpty);
      expect(reopen().read(shortcutsProvider).keysOf(AppCommand.playStop), isEmpty);
    });

    test('assigning takes the key from its owner; a reset brings it back', () async {
      final c = await open();
      final n = c.read(shortcutsProvider.notifier);
      ShortcutMap map() => c.read(shortcutsProvider);
      expect(map().ownerOf(ctrlM, AppCommand.tapTempo), AppCommand.metronome);
      n.assign(AppCommand.tapTempo, ctrlM);
      expect(map().keysOf(AppCommand.metronome), isEmpty);
      // On to a third command: the second, changed before, gives it up.
      n.assign(AppCommand.loop, ctrlM);
      expect(map().find(ctrlM, null), AppCommand.loop);
      expect(map().keysOf(AppCommand.tapTempo), const [KeyCombo(LogicalKeyboardKey.keyT, control: true)]);
      expect(map().isChanged(AppCommand.tapTempo), isFalse);
      n.reset(AppCommand.metronome);
      expect(map().find(ctrlM, null), AppCommand.metronome);
      expect(map().keysOf(AppCommand.loop), AppCommand.loop.defaultKeys);
      expect(map().anyChanged, isFalse);
    });

    test('a command takes three keys; none that move around or are the system\'s', () async {
      final c = await open();
      final n = c.read(shortcutsProvider.notifier);
      expect(n.assign(AppCommand.redo, const KeyCombo(LogicalKeyboardKey.arrowUp)), isFalse);
      expect(n.assign(AppCommand.redo, const KeyCombo(LogicalKeyboardKey.f4, alt: true)), isFalse);
      expect(n.assign(AppCommand.redo, f3), isTrue);
      expect(n.assign(AppCommand.redo, f3), isTrue, reason: 'it has it already');
      expect(n.assign(AppCommand.redo, const KeyCombo(LogicalKeyboardKey.f4)), isFalse, reason: 'full');
      expect(c.read(shortcutsProvider).keysOf(AppCommand.redo), hasLength(3));
      n.resetAll();
      expect(c.read(shortcutsProvider).keysOf(AppCommand.redo), AppCommand.redo.defaultKeys);
      expect(prefs.getString(ShortcutsNotifier.prefsKey), isNull);
    });

    test('a damaged or foreign setting does no harm', () async {
      for (final text in ['{', '[]', '"x"', '{"playStop": 5}', '{"playStop": [7, "ctrl+zz"], "gone": ["73"]}']) {
        final map = (await open({ShortcutsNotifier.prefsKey: text})).read(shortcutsProvider);
        expect(map.find(const KeyCombo(LogicalKeyboardKey.keyS, control: true), null), AppCommand.saveProject);
      }
      // Two commands with one key, refused keys, too many keys.
      final k = [for (var i = 0; i < 5; i++) KeyCombo(LogicalKeyboardKey(LogicalKeyboardKey.f13.keyId + i)).encode()];
      final map = (await open({
        ShortcutsNotifier.prefsKey: jsonEncode({
          'playStop': [f3.encode(), const KeyCombo(LogicalKeyboardKey.tab).encode()],
          'tapTempo': [f3.encode()],
          'loop': k,
        }),
      })).read(shortcutsProvider);
      expect(map.keysOf(AppCommand.playStop), const [f3]);
      expect(map.keysOf(AppCommand.tapTempo), isEmpty);
      expect(map.keysOf(AppCommand.loop), hasLength(ShortcutsNotifier.maxKeys));
    });
  });

  group('in the app', () {
    late ProviderContainer c;
    late FakeEngineApi engine;
    late L10n l;

    Future<void> pumpShell(WidgetTester tester, {Map<String, Object> prefs = const {}, String lang = 'en'}) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      engine = FakeEngineApi();
      await prepareAssets(tester);
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, more: prefs),
          engine: engine,
        ),
      );
      await settleAll(tester);
      c = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
      l = L10n.of(tester.element(find.byType(HintBar)));
    }

    Future<void> press(WidgetTester tester, KeyCombo k, {bool hold = false}) async {
      if (k.control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (k.alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      if (k.shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(k.key);
      if (hold) {
        await tester.sendKeyRepeatEvent(k.key);
        await tester.sendKeyRepeatEvent(k.key);
      }
      await tester.sendKeyUpEvent(k.key);
      if (k.shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      if (k.alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      if (k.control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    bool playing() => c.read(transportProvider).playing;
    bool metronome() => c.read(transportProvider).metronome;

    testWidgets('keys run their commands, also the ones the user chose', (tester) async {
      await pumpShell(
        tester,
        prefs: {
          ShortcutsNotifier.prefsKey: jsonEncode({
            'playStop': [f3.encode()],
          }),
        },
      );
      await press(tester, space);
      expect(playing(), isFalse, reason: 'Space was taken from it');
      await press(tester, f3);
      expect(playing(), isTrue);
      await press(tester, f3);
      expect(playing(), isFalse);
      await press(tester, const KeyCombo(LogicalKeyboardKey.f9));
      expect(c.read(workspaceProvider).isOpen(PanelId.mixer), isFalse);
    });

    testWidgets('a held key repeats only where that makes sense', (tester) async {
      await pumpShell(tester);
      final was = metronome();
      await press(tester, ctrlM, hold: true);
      expect(metronome(), !was, reason: 'switched once');
      for (var i = 0; i < 3; i++) {
        c.read(projectProvider.notifier).addPattern();
      }
      expect(c.read(projectProvider).patterns, hasLength(4));
      await press(tester, const KeyCombo(LogicalKeyboardKey.keyZ, control: true), hold: true);
      expect(c.read(projectProvider).patterns, hasLength(1), reason: 'three steps back');
    });

    testWidgets('the keys of a text field stay with it', (tester) async {
      await pumpShell(tester);
      c.read(projectProvider.notifier).toggleStep(1, 0);
      c.read(workspaceProvider.notifier).show(PanelId.channelRack);
      await tester.pump();
      await press(tester, const KeyCombo(LogicalKeyboardKey.keyA, control: true));
      final field = find.descendant(of: find.byType(BrowserPanel), matching: find.byType(TextField));
      await tester.tap(field);
      await tester.pump();
      await press(tester, space);
      expect(playing(), isFalse);
      await press(tester, const KeyCombo(LogicalKeyboardKey.delete));
      await press(tester, const KeyCombo(LogicalKeyboardKey.keyX, control: true));
      expect(c.read(projectProvider).pattern.notesOf(1), hasLength(1), reason: 'Ctrl+X is about the text');
      // A key that types nothing still belongs to the app.
      await press(tester, const KeyCombo(LogicalKeyboardKey.f9));
      expect(c.read(workspaceProvider).isOpen(PanelId.mixer), isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('while the typing keys play, letters do nothing else', (tester) async {
      const m = KeyCombo(LogicalKeyboardKey.keyM);
      await pumpShell(
        tester,
        prefs: {
          ShortcutsNotifier.prefsKey: jsonEncode({
            'metronome': [m.encode()],
          }),
        },
      );
      c.listen(liveInputProvider, (_, _) {});
      final was = metronome();
      await press(tester, m);
      expect(metronome(), !was);
      await press(tester, const KeyCombo(LogicalKeyboardKey.keyK, control: true));
      expect(c.read(keyboardPianoProvider).enabled, isTrue);
      engine.calls.clear();
      await press(tester, m);
      expect(metronome(), !was, reason: 'M plays a note now');
      expect(engine.calls.where((x) => x.startsWith('noteOn')), hasLength(1));
      await press(tester, const KeyCombo(LogicalKeyboardKey.keyK, control: true));
      await press(tester, m);
      expect(metronome(), was);
    });

    testWidgets('a dialog keeps the keys to itself', (tester) async {
      await pumpShell(tester);
      await press(tester, const KeyCombo(LogicalKeyboardKey.comma, control: true));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDialog), findsOneWidget);
      await press(tester, const KeyCombo(LogicalKeyboardKey.f9));
      expect(c.read(workspaceProvider).isOpen(PanelId.mixer), isTrue);
      await press(tester, space);
      expect(playing(), isFalse);
      await press(tester, const KeyCombo(LogicalKeyboardKey.escape));
      await tester.pumpAndSettle();
      expect(find.byType(Mm6Dialog), findsNothing);
      await press(tester, space);
      expect(playing(), isTrue);
      await press(tester, space);
    });

    testWidgets('Ctrl+Tab takes the keyboard around, Ctrl+F to the search', (tester) async {
      await pumpShell(tester);
      const next = KeyCombo(LogicalKeyboardKey.tab, control: true);
      const back = KeyCombo(LogicalKeyboardKey.tab, control: true, shift: true);
      PanelId? active() => c.read(activePanelProvider);
      bool has(PanelId p) => c.read(panelFocusProvider.notifier).nodeOf(p).hasFocus;
      expect(active(), isNull);
      for (final p in [PanelId.channelRack, PanelId.playlist, PanelId.mixer, PanelId.browser, PanelId.channelRack]) {
        await press(tester, next);
        await tester.pump();
        expect(active(), p);
        expect(has(p), isTrue, reason: p.name);
      }
      await press(tester, back);
      await tester.pump();
      expect(active(), PanelId.browser);

      await press(tester, const KeyCombo(LogicalKeyboardKey.f8));
      await tester.pump();
      expect(c.read(workspaceProvider).isOpen(PanelId.browser), isFalse);
      expect(active(), PanelId.channelRack, reason: 'the keyboard goes back to where it was before');
      await press(tester, const KeyCombo(LogicalKeyboardKey.keyF, control: true));
      await tester.pumpAndSettle();
      final field = find.descendant(of: find.byType(BrowserPanel), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      expect(active(), PanelId.browser);
      await press(tester, const KeyCombo(LogicalKeyboardKey.escape));
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
      expect(has(PanelId.browser), isTrue, reason: 'Esc in the empty field goes to the list');
    });

    testWidgets('menus show the current keys', (tester) async {
      await pumpShell(tester);
      await tester.tap(find.text(l.menuFile));
      await tester.pumpAndSettle();
      expect(find.text('Ctrl+S'), findsOneWidget);
      c.read(shortcutsProvider.notifier)
        ..remove(AppCommand.saveProject, const KeyCombo(LogicalKeyboardKey.keyS, control: true))
        ..assign(AppCommand.saveProject, f3);
      await tester.pump();
      expect(find.text('Ctrl+S'), findsNothing);
      expect(find.text('F3'), findsOneWidget);
      await press(tester, const KeyCombo(LogicalKeyboardKey.escape));
      await tester.pumpAndSettle();
    });

    Finder row(AppCommand command) => find.ancestor(
      of: find.descendant(of: find.byType(ShortcutsDialog), matching: find.text(commandTitle(l, command))),
      matching: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_CommandRow'),
    );
    Finder labeled(String label, {Finder? within}) {
      final f = find.byWidgetPredicate((w) => w is Mm6Button && w.semanticLabel == label);
      return within == null ? f : find.descendant(of: within, matching: f);
    }

    Future<void> openList(WidgetTester tester) async {
      await press(tester, const KeyCombo(LogicalKeyboardKey.slash, control: true));
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsDialog), findsOneWidget);
    }

    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(
        find.descendant(of: find.byType(ShortcutsDialog), matching: find.byType(EditableText)),
        text,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a key is given in the list: pressed, confirmed when it is taken, taken back', (tester) async {
      await pumpShell(tester);
      await openList(tester);
      await search(tester, 'tap');
      expect(row(AppCommand.tapTempo), findsOneWidget);
      expect(row(AppCommand.loop), findsNothing);

      // A free key is given straight away.
      await tester.tap(labeled(l.keysAddTo(l.cmdTapTempo)));
      await tester.pump();
      expect(find.byType(KeyRecorder), findsOneWidget);
      await press(tester, f3);
      expect(find.byType(KeyRecorder), findsNothing);
      expect(c.read(shortcutsProvider).find(f3, null), AppCommand.tapTempo);
      expect(find.descendant(of: row(AppCommand.tapTempo), matching: find.text('F3')), findsOneWidget);

      // The key of another command only after a click.
      await tester.tap(labeled(l.keysAddTo(l.cmdTapTempo)));
      await tester.pump();
      await press(tester, ctrlM);
      expect(c.read(shortcutsProvider).find(ctrlM, null), AppCommand.metronome);
      expect(find.textContaining(l.transportMetronome), findsOneWidget);
      await tester.tap(find.text(l.keysUseHere));
      await tester.pump();
      expect(c.read(shortcutsProvider).find(ctrlM, null), AppCommand.tapTempo);

      // Refused keys say so; Esc gives up.
      await tester.tap(labeled('${l.keysReset}: ${l.cmdTapTempo}'));
      await tester.pump();
      expect(c.read(shortcutsProvider).anyChanged, isFalse);
      await tester.tap(labeled(l.keysAddTo(l.cmdTapTempo)));
      await tester.pump();
      await press(tester, const KeyCombo(LogicalKeyboardKey.f4, alt: true));
      expect(find.byType(KeyRecorder), findsOneWidget, reason: 'still waiting for a good one');
      expect(c.read(shortcutsProvider).anyChanged, isFalse);
      await press(tester, const KeyCombo(LogicalKeyboardKey.escape));
      expect(find.byType(KeyRecorder), findsNothing);
      expect(find.byType(ShortcutsDialog), findsOneWidget, reason: 'Esc went to the recorder');
    });

    testWidgets('a key is found by its name; all of them can be reset', (tester) async {
      await pumpShell(tester);
      c.read(shortcutsProvider.notifier).assign(AppCommand.loop, f3);
      await openList(tester);
      await search(tester, 'f3');
      expect(row(AppCommand.loop), findsOneWidget);
      expect(find.byWidgetPredicate((w) => '${w.runtimeType}' == '_CommandRow'), findsOneWidget);
      await search(tester, 'no such thing');
      expect(find.text(l.keysNoMatch), findsOneWidget);
      await tester.tap(find.text(l.keysResetAll));
      await tester.pumpAndSettle();
      expect(c.read(shortcutsProvider).anyChanged, isTrue, reason: 'asks first');
      await tester.tap(find.text(l.keysResetAll).last);
      await tester.pumpAndSettle();
      expect(c.read(shortcutsProvider).anyChanged, isFalse);
      // The other page: the mouse.
      await search(tester, '');
      await tester.tap(find.text(l.keysTabMouse));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byWidgetPredicate((w) => '${w.runtimeType}' == '_CommandRow'), findsNothing);
    });

    testWidgets('narration is not mentioned while it is off', (tester) async {
      await pumpShell(tester);
      await openList(tester);
      expect(row(AppCommand.panelNarration), findsNothing);
    });
  });
}
