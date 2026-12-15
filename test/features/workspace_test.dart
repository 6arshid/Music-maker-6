import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/settings/app_settings.dart';
import 'package:music_maker_6/features/narration/narration_prefs.dart';
import 'package:music_maker_6/features/workspace/workspace_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer c;
  late WorkspaceNotifier n;
  WorkspaceState s() => c.read(workspaceProvider);

  Future<ProviderContainer> container(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    return ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance())],
    );
  }

  setUp(() async {
    c = await container({});
    n = c.read(workspaceProvider.notifier);
  });
  tearDown(() => c.dispose());

  test('F-key toggle opens and closes panels', () {
    expect(s().isOpen(PanelId.mixer), isTrue);
    n.toggle(PanelId.mixer);
    expect(s().isOpen(PanelId.mixer), isFalse);
    n.toggle(PanelId.mixer);
    expect(s().isOpen(PanelId.mixer), isTrue);
  });

  test('toggling a background tab brings it to front instead of closing', () {
    n.toggle(PanelId.pianoRoll);
    expect(s().isOpen(PanelId.pianoRoll), isTrue);
    expect(s().activeTab, PanelId.pianoRoll);
    n.toggle(PanelId.playlist); // open but in background → activate
    expect(s().activeTab, PanelId.playlist);
    expect(s().isOpen(PanelId.playlist), isTrue);
    n.toggle(PanelId.playlist); // now active → close
    expect(s().isOpen(PanelId.playlist), isFalse);
  });

  test('closing the active tab selects the remaining one', () {
    n.toggle(PanelId.pianoRoll);
    n.close(PanelId.pianoRoll);
    expect(s().activeTab, PanelId.playlist);
  });

  test('maximize, float and dock', () {
    n.toggleMaximize(PanelId.mixer);
    expect(s().maximized, PanelId.mixer);
    n.float(PanelId.mixer, const Rect.fromLTWH(10, 10, 400, 300));
    expect(s().maximized, isNull);
    expect(s().isFloating(PanelId.mixer), isTrue);
    expect(s().isDocked(PanelId.mixer), isFalse);
    n.dock(PanelId.mixer);
    expect(s().isDocked(PanelId.mixer), isTrue);
  });

  test('split sizes are clamped', () {
    n.setBrowserWidth(10);
    expect(s().browserWidth, 180);
    n.setRackFraction(2);
    expect(s().rackFraction, 0.8);
    n.setMixerHeight(5000);
    expect(s().mixerHeight, 640);
    n.setNarrationWidth(100);
    expect(s().narrationWidth, 320);
  });

  group('the narration panel', () {
    test('is not there while narration is off', () {
      expect(c.read(narrationPrefsProvider).enabled, isFalse, reason: 'off until the user wants it');
      expect(s().isOpen(PanelId.narration), isFalse);
      expect(PanelId.narration.key, isNull);
    });

    test('comes and goes with its switch', () {
      // The window always shows the workspace.
      c.listen(workspaceProvider, (_, _) {});
      final narration = c.read(narrationPrefsProvider.notifier);
      narration.setEnabled(true);
      expect(s().isDocked(PanelId.narration), isTrue);
      n.close(PanelId.narration);
      narration.setEnabled(false);
      narration.setEnabled(true);
      expect(s().isOpen(PanelId.narration), isTrue);
      n.float(PanelId.narration, const Rect.fromLTWH(10, 10, 400, 500));
      narration.setEnabled(false);
      expect(s().isOpen(PanelId.narration), isFalse);
      expect(s().isFloating(PanelId.narration), isFalse);
    });

    test('belongs to the default layout when it is on', () async {
      final on = await container({'narration.enabled': true});
      addTearDown(on.dispose);
      final ws = on.read(workspaceProvider.notifier);
      expect(on.read(workspaceProvider).isOpen(PanelId.narration), isTrue);
      ws.close(PanelId.narration);
      ws.close(PanelId.mixer);
      ws.reset();
      expect(on.read(workspaceProvider).isOpen(PanelId.narration), isTrue);
      expect(on.read(workspaceProvider).isOpen(PanelId.mixer), isTrue);
      n.reset();
      expect(s().isOpen(PanelId.narration), isFalse);
    });
  });
}
