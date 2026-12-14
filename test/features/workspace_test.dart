import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/features/workspace/workspace_state.dart';

void main() {
  late ProviderContainer c;
  late WorkspaceNotifier n;
  WorkspaceState s() => c.read(workspaceProvider);

  setUp(() {
    c = ProviderContainer();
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
  });
}
