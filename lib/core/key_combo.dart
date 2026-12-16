import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A key with its modifiers, the way it is pressed: "Ctrl+Shift+S".
@immutable
class KeyCombo {
  const KeyCombo(this.key, {this.control = false, this.shift = false, this.alt = false, this.meta = false});

  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;
  final bool alt;

  /// Command on a Mac; the Windows key elsewhere.
  final bool meta;

  /// What [e] presses, with the modifiers held right now. Null when the
  /// key is itself a modifier.
  static KeyCombo? pressed(KeyEvent e, [HardwareKeyboard? keyboard]) {
    final kb = keyboard ?? HardwareKeyboard.instance;
    final key = _latin(e);
    if (_modifiers.contains(key)) return null;
    return KeyCombo(
      key,
      control: kb.isControlPressed,
      shift: kb.isShiftPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
  }

  /// The key of [e]. With a layout that has no Latin letters (Persian on
  /// macOS and Linux; Windows reports them anyway) it is the Latin key at
  /// the same place, so Ctrl+S works whatever the layout is.
  static LogicalKeyboardKey _latin(KeyEvent e) {
    final k = e.logicalKey;
    final letter = k.keyId & LogicalKeyboardKey.planeMask == LogicalKeyboardKey.unicodePlane;
    return letter && k.keyId > 0x7f ? (_usLayout[e.physicalKey] ?? k) : k;
  }

  bool get _plain => !control && !alt && !meta;

  /// A text field needs this key itself: it types a character or moves
  /// the cursor. AltGr arrives as Ctrl+Alt, so there the character that
  /// [e] types decides.
  bool typesInto(KeyEvent e) =>
      _plain &&
          (key.keyId & LogicalKeyboardKey.planeMask == LogicalKeyboardKey.unicodePlane || _textKeys.contains(key)) ||
      control && alt && (e.character?.isNotEmpty ?? false);

  /// Keys that move around (focus, selection, menus, dialogs) and so are
  /// never given to a command.
  bool get navigates => _plain && _navigation.contains(key);

  /// The system keeps this one for itself: the Windows key, Alt+F4,
  /// Alt+Space, Ctrl+Esc.
  bool get isSystem => defaultTargetPlatform == TargetPlatform.macOS
      ? meta && (key == LogicalKeyboardKey.keyQ || key == LogicalKeyboardKey.keyH || key == LogicalKeyboardKey.tab)
      : meta ||
            alt && (_altSystem.contains(key)) ||
            control && key == LogicalKeyboardKey.escape ||
            key == LogicalKeyboardKey.printScreen;

  KeyCombo copyWith({bool? control, bool? meta}) =>
      KeyCombo(key, control: control ?? this.control, shift: shift, alt: alt, meta: meta ?? this.meta);

  /// "Ctrl+Shift+S", as printed on the keys.
  String get label => [
    if (control) 'Ctrl',
    if (alt) defaultTargetPlatform == TargetPlatform.macOS ? 'Option' : 'Alt',
    if (shift) 'Shift',
    if (meta) defaultTargetPlatform == TargetPlatform.macOS ? 'Cmd' : 'Win',
    keyName(key),
  ].join('+');

  static String keyName(LogicalKeyboardKey key) =>
      _names[key] ?? (key.keyLabel.isEmpty ? 'Key ${key.keyId.toRadixString(16)}' : key.keyLabel);

  /// "ctrl+shift+73": the modifiers and the key's id in hex.
  String encode() => [
    if (control) 'ctrl',
    if (alt) 'alt',
    if (shift) 'shift',
    if (meta) 'meta',
    key.keyId.toRadixString(16),
  ].join('+');

  /// Reads [encode]'s text; null when it is not one.
  static KeyCombo? decode(String text) {
    final parts = text.split('+');
    final id = int.tryParse(parts.removeLast(), radix: 16);
    if (id == null || id <= 0 || parts.any((p) => !const {'ctrl', 'alt', 'shift', 'meta'}.contains(p))) return null;
    return KeyCombo(
      LogicalKeyboardKey.findKeyByKeyId(id) ?? LogicalKeyboardKey(id),
      control: parts.contains('ctrl'),
      alt: parts.contains('alt'),
      shift: parts.contains('shift'),
      meta: parts.contains('meta'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.key.keyId == key.keyId &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key.keyId, control, shift, alt, meta);

  @override
  String toString() => label;
}

final _modifiers = {
  LogicalKeyboardKey.control,
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.shift,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.alt,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.altGraph,
  LogicalKeyboardKey.meta,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
  LogicalKeyboardKey.capsLock,
  LogicalKeyboardKey.numLock,
  LogicalKeyboardKey.scrollLock,
  LogicalKeyboardKey.fn,
};

final _altSystem = {LogicalKeyboardKey.f4, LogicalKeyboardKey.space, LogicalKeyboardKey.tab, LogicalKeyboardKey.escape};

final _navigation = {
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
};

final _textKeys = {
  ..._navigation,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.backspace,
  LogicalKeyboardKey.delete,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.pageUp,
  LogicalKeyboardKey.pageDown,
  LogicalKeyboardKey.numpad0,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
  LogicalKeyboardKey.numpadAdd,
  LogicalKeyboardKey.numpadSubtract,
  LogicalKeyboardKey.numpadMultiply,
  LogicalKeyboardKey.numpadDivide,
  LogicalKeyboardKey.numpadDecimal,
};

/// Short names, as on the key caps.
final _names = {
  LogicalKeyboardKey.space: 'Space',
  LogicalKeyboardKey.escape: 'Esc',
  LogicalKeyboardKey.delete: 'Del',
  LogicalKeyboardKey.insert: 'Ins',
  LogicalKeyboardKey.backspace: 'Backspace',
  LogicalKeyboardKey.enter: 'Enter',
  LogicalKeyboardKey.tab: 'Tab',
  LogicalKeyboardKey.pageUp: 'PgUp',
  LogicalKeyboardKey.pageDown: 'PgDn',
  LogicalKeyboardKey.home: 'Home',
  LogicalKeyboardKey.end: 'End',
  LogicalKeyboardKey.arrowUp: '↑',
  LogicalKeyboardKey.arrowDown: '↓',
  LogicalKeyboardKey.arrowLeft: '←',
  LogicalKeyboardKey.arrowRight: '→',
  LogicalKeyboardKey.numpadAdd: 'Num +',
  LogicalKeyboardKey.numpadSubtract: 'Num −',
  LogicalKeyboardKey.numpadMultiply: 'Num *',
  LogicalKeyboardKey.numpadDivide: 'Num /',
  LogicalKeyboardKey.numpadDecimal: 'Num .',
  LogicalKeyboardKey.numpadEnter: 'Num Enter',
  LogicalKeyboardKey.numpad0: 'Num 0',
  LogicalKeyboardKey.numpad1: 'Num 1',
  LogicalKeyboardKey.numpad2: 'Num 2',
  LogicalKeyboardKey.numpad3: 'Num 3',
  LogicalKeyboardKey.numpad4: 'Num 4',
  LogicalKeyboardKey.numpad5: 'Num 5',
  LogicalKeyboardKey.numpad6: 'Num 6',
  LogicalKeyboardKey.numpad7: 'Num 7',
  LogicalKeyboardKey.numpad8: 'Num 8',
  LogicalKeyboardKey.numpad9: 'Num 9',
};

/// The Latin key at each place of the keyboard.
final _usLayout = {
  PhysicalKeyboardKey.keyA: LogicalKeyboardKey.keyA,
  PhysicalKeyboardKey.keyB: LogicalKeyboardKey.keyB,
  PhysicalKeyboardKey.keyC: LogicalKeyboardKey.keyC,
  PhysicalKeyboardKey.keyD: LogicalKeyboardKey.keyD,
  PhysicalKeyboardKey.keyE: LogicalKeyboardKey.keyE,
  PhysicalKeyboardKey.keyF: LogicalKeyboardKey.keyF,
  PhysicalKeyboardKey.keyG: LogicalKeyboardKey.keyG,
  PhysicalKeyboardKey.keyH: LogicalKeyboardKey.keyH,
  PhysicalKeyboardKey.keyI: LogicalKeyboardKey.keyI,
  PhysicalKeyboardKey.keyJ: LogicalKeyboardKey.keyJ,
  PhysicalKeyboardKey.keyK: LogicalKeyboardKey.keyK,
  PhysicalKeyboardKey.keyL: LogicalKeyboardKey.keyL,
  PhysicalKeyboardKey.keyM: LogicalKeyboardKey.keyM,
  PhysicalKeyboardKey.keyN: LogicalKeyboardKey.keyN,
  PhysicalKeyboardKey.keyO: LogicalKeyboardKey.keyO,
  PhysicalKeyboardKey.keyP: LogicalKeyboardKey.keyP,
  PhysicalKeyboardKey.keyQ: LogicalKeyboardKey.keyQ,
  PhysicalKeyboardKey.keyR: LogicalKeyboardKey.keyR,
  PhysicalKeyboardKey.keyS: LogicalKeyboardKey.keyS,
  PhysicalKeyboardKey.keyT: LogicalKeyboardKey.keyT,
  PhysicalKeyboardKey.keyU: LogicalKeyboardKey.keyU,
  PhysicalKeyboardKey.keyV: LogicalKeyboardKey.keyV,
  PhysicalKeyboardKey.keyW: LogicalKeyboardKey.keyW,
  PhysicalKeyboardKey.keyX: LogicalKeyboardKey.keyX,
  PhysicalKeyboardKey.keyY: LogicalKeyboardKey.keyY,
  PhysicalKeyboardKey.keyZ: LogicalKeyboardKey.keyZ,
  PhysicalKeyboardKey.digit0: LogicalKeyboardKey.digit0,
  PhysicalKeyboardKey.digit1: LogicalKeyboardKey.digit1,
  PhysicalKeyboardKey.digit2: LogicalKeyboardKey.digit2,
  PhysicalKeyboardKey.digit3: LogicalKeyboardKey.digit3,
  PhysicalKeyboardKey.digit4: LogicalKeyboardKey.digit4,
  PhysicalKeyboardKey.digit5: LogicalKeyboardKey.digit5,
  PhysicalKeyboardKey.digit6: LogicalKeyboardKey.digit6,
  PhysicalKeyboardKey.digit7: LogicalKeyboardKey.digit7,
  PhysicalKeyboardKey.digit8: LogicalKeyboardKey.digit8,
  PhysicalKeyboardKey.digit9: LogicalKeyboardKey.digit9,
  PhysicalKeyboardKey.minus: LogicalKeyboardKey.minus,
  PhysicalKeyboardKey.equal: LogicalKeyboardKey.equal,
  PhysicalKeyboardKey.bracketLeft: LogicalKeyboardKey.bracketLeft,
  PhysicalKeyboardKey.bracketRight: LogicalKeyboardKey.bracketRight,
  PhysicalKeyboardKey.backslash: LogicalKeyboardKey.backslash,
  PhysicalKeyboardKey.semicolon: LogicalKeyboardKey.semicolon,
  PhysicalKeyboardKey.quote: LogicalKeyboardKey.quote,
  PhysicalKeyboardKey.backquote: LogicalKeyboardKey.backquote,
  PhysicalKeyboardKey.comma: LogicalKeyboardKey.comma,
  PhysicalKeyboardKey.period: LogicalKeyboardKey.period,
  PhysicalKeyboardKey.slash: LogicalKeyboardKey.slash,
};
