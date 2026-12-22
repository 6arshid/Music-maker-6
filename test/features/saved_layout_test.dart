import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/features/workspace/saved_layout.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('mm6/window');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<ProviderContainer> start(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance())],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<WorkspaceState> again(ProviderContainer c, {bool narration = false}) async {
    final prefs = c.read(sharedPreferencesProvider);
    await SavedLayout.save(prefs, c.read(workspaceProvider));
    return (await start({'workspace.layout': prefs.getString('workspace.layout')!, 'narration.enabled': narration}))
        .read(workspaceProvider);
  }

  test('open panels, the tab in front, windows and sizes come back', () async {
    final c = await start(const {});
    c.read(workspaceProvider.notifier)
      ..close(PanelId.browser)
      ..show(PanelId.pianoRoll)
      ..float(PanelId.mixer, const Rect.fromLTWH(10, 20, 500, 300))
      ..setRackFraction(0.4)
      ..setMixerHeight(333);
    final was = c.read(workspaceProvider);
    final now = await again(c);
    expect(now.visible, was.visible);
    expect(now.activeTab, PanelId.pianoRoll);
    expect(now.floating, {PanelId.mixer: const Rect.fromLTWH(10, 20, 500, 300)});
    expect((now.rackFraction, now.mixerHeight, now.browserWidth), (0.4, 333, was.browserWidth));
  });

  test('a maximized panel is back in its place', () async {
    final c = await start(const {});
    c.read(workspaceProvider.notifier).toggleMaximize(PanelId.mixer);
    expect((await again(c)).maximized, isNull);
  });

  test('the narration panel only comes back while narration is on', () async {
    final c = await start(const {'narration.enabled': true});
    expect(c.read(workspaceProvider).isOpen(PanelId.narration), isTrue);
    expect((await again(c, narration: true)).isOpen(PanelId.narration), isTrue);
    expect((await again(c)).isOpen(PanelId.narration), isFalse);
  });

  test('the assistant shares a side with narration and comes back in front', () async {
    final c = await start(const {'narration.enabled': true});
    final wn = c.read(workspaceProvider.notifier)..show(PanelId.assistant);
    expect(c.read(workspaceProvider).frontSide, PanelId.assistant);
    expect(c.read(workspaceProvider).isShown(PanelId.narration), isFalse, reason: 'it is the tab behind');
    final now = await again(c, narration: true);
    expect((now.frontSide, now.isOpen(PanelId.narration)), (PanelId.assistant, true));
    wn.close(PanelId.assistant);
    expect(c.read(workspaceProvider).frontSide, PanelId.narration);
  });

  test('a layout that cannot be read is the usual one', () async {
    const usual = WorkspaceState();
    for (final bad in ['', '[]', '{', '{"visible": 3}']) {
      final ws = (await start({'workspace.layout': bad})).read(workspaceProvider);
      expect((ws.visible, ws.browserWidth), (usual.visible, usual.browserWidth), reason: bad);
    }
    final odd = (await start(const {
      'workspace.layout':
          '{"visible": ["mixer", "gone", 4], "tab": "mixer", "browser": 9999, "rack": "x", '
          '"floating": [["mixer", 1, 2, 0, 0], ["playlist", 1, 2, 300, 300], 7]}',
    })).read(workspaceProvider);
    expect(odd.visible, {PanelId.mixer});
    expect(odd.activeTab, PanelId.playlist);
    expect(odd.floating, isEmpty);
    expect((odd.browserWidth, odd.rackFraction), (WorkspaceNotifier.maxBrowser, usual.rackFraction));
  });

  test('the window goes back to where it was', () async {
    final asked = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'placement') return <Object?>[-1200, 40, -100, 800, 1];
      if (call.method == 'setPlacement') asked.add(call.arguments);
      return true;
    });
    final c = await start(const {});
    final prefs = c.read(sharedPreferencesProvider);
    await SavedLayout.placeWindow(prefs);
    expect(asked, isEmpty, reason: 'nothing saved yet');
    await SavedLayout.save(prefs, c.read(workspaceProvider));
    await SavedLayout.placeWindow(prefs);
    expect(asked, [
      [-1200, 40, -100, 800, 1],
    ]);
    await prefs.setString('workspace.window', '1,2,x');
    await SavedLayout.placeWindow(prefs);
    expect(asked, hasLength(1));
  });
}
