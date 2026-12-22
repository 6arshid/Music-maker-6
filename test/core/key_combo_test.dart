import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/key_combo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  KeyDownEvent down(LogicalKeyboardKey key, PhysicalKeyboardKey at, {String? character}) =>
      KeyDownEvent(logicalKey: key, physicalKey: at, character: character, timeStamp: Duration.zero);

  /// A keyboard on which [held] are down.
  HardwareKeyboard holding(Map<LogicalKeyboardKey, PhysicalKeyboardKey> held) {
    final kb = HardwareKeyboard();
    held.forEach((key, at) => kb.handleKeyEvent(down(key, at)));
    return kb;
  }

  final ctrl = {LogicalKeyboardKey.controlLeft: PhysicalKeyboardKey.controlLeft};
  final alt = {LogicalKeyboardKey.altRight: PhysicalKeyboardKey.altRight};
  final shift = {LogicalKeyboardKey.shiftLeft: PhysicalKeyboardKey.shiftLeft};

  test('a press is read with the modifiers held', () {
    final e = down(LogicalKeyboardKey.keyS, PhysicalKeyboardKey.keyS);
    expect(KeyCombo.pressed(e, holding({})), const KeyCombo(LogicalKeyboardKey.keyS));
    expect(
      KeyCombo.pressed(e, holding({...ctrl, ...shift})),
      const KeyCombo(LogicalKeyboardKey.keyS, control: true, shift: true),
    );
    expect(
      KeyCombo.pressed(down(LogicalKeyboardKey.shiftLeft, PhysicalKeyboardKey.shiftLeft), holding(ctrl)),
      isNull,
      reason: 'a modifier alone is no combination',
    );
  });

  test('with a Persian layout the key at the place of a Latin letter counts', () {
    // س is on the S key.
    final seen = down(const LogicalKeyboardKey(0x633), PhysicalKeyboardKey.keyS, character: 'س');
    expect(KeyCombo.pressed(seen, holding(ctrl)), const KeyCombo(LogicalKeyboardKey.keyS, control: true));
  });

  test('labels read like the key caps', () {
    expect(const KeyCombo(LogicalKeyboardKey.keyS, control: true, shift: true).label, 'Ctrl+Shift+S');
    expect(const KeyCombo(LogicalKeyboardKey.space).label, 'Space');
    expect(const KeyCombo(LogicalKeyboardKey.f9).label, 'F9');
    expect(const KeyCombo(LogicalKeyboardKey.arrowLeft, alt: true).label, 'Alt+←');
    expect(const KeyCombo(LogicalKeyboardKey.numpadAdd, control: true).label, 'Ctrl+Num +');
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(const KeyCombo(LogicalKeyboardKey.keyS, meta: true, alt: true).label, 'Option+Cmd+S');
    debugDefaultTargetPlatformOverride = null;
  });

  test('a combination survives being saved', () {
    for (final k in const [
      KeyCombo(LogicalKeyboardKey.keyS, control: true, shift: true),
      KeyCombo(LogicalKeyboardKey.f12),
      KeyCombo(LogicalKeyboardKey.numpadAdd, alt: true, meta: true),
      KeyCombo(LogicalKeyboardKey.slash, control: true),
    ]) {
      final back = KeyCombo.decode(k.encode())!;
      expect(back, k);
      expect(back.hashCode, k.hashCode);
      expect(back.label, k.label);
    }
    for (final junk in ['', 'ctrl+', 'ctrl+zz', 'hyper+73', '-5', 'ctrl+0']) {
      expect(KeyCombo.decode(junk), isNull, reason: '"$junk"');
    }
  });

  test('what a text field needs itself is not a shortcut there', () {
    bool typed(KeyCombo k, {String? character}) =>
        k.typesInto(down(k.key, PhysicalKeyboardKey.keyA, character: character));
    expect(typed(const KeyCombo(LogicalKeyboardKey.keyA)), isTrue);
    expect(typed(const KeyCombo(LogicalKeyboardKey.keyA, shift: true)), isTrue);
    expect(typed(const KeyCombo(LogicalKeyboardKey.space)), isTrue);
    expect(typed(const KeyCombo(LogicalKeyboardKey.backspace)), isTrue);
    expect(typed(const KeyCombo(LogicalKeyboardKey.numpad5)), isTrue);
    expect(typed(const KeyCombo(LogicalKeyboardKey.f5)), isFalse);
    expect(typed(const KeyCombo(LogicalKeyboardKey.keyS, control: true)), isFalse);
    expect(typed(const KeyCombo(LogicalKeyboardKey.digit1, alt: true)), isFalse);
    // AltGr+E types € on many layouts and arrives as Ctrl+Alt+E.
    const altGr = KeyCombo(LogicalKeyboardKey.keyE, control: true, alt: true);
    expect(typed(altGr, character: '€'), isTrue);
    expect(typed(altGr), isFalse);
    expect(
      KeyCombo.pressed(down(LogicalKeyboardKey.keyE, PhysicalKeyboardKey.keyE), holding({...ctrl, ...alt})),
      altGr,
    );
  });

  test('keys that move around, and those of the system, are known', () {
    expect(const KeyCombo(LogicalKeyboardKey.arrowUp).navigates, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.tab, shift: true).navigates, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.enter).navigates, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.arrowUp, alt: true).navigates, isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(const KeyCombo(LogicalKeyboardKey.f4, alt: true).isSystem, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.space, alt: true).isSystem, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.escape, control: true).isSystem, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.keyL, meta: true).isSystem, isTrue);
    expect(const KeyCombo(LogicalKeyboardKey.f4).isSystem, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
