import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bidi.dart';
import '../../core/key_combo.dart';
import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../workspace/workspace_state.dart' show PanelId;
import 'commands.dart';

/// Which keys run which commands: the keys out of the box, with what the
/// user changed.
@immutable
class ShortcutMap {
  ShortcutMap([Map<AppCommand, List<KeyCombo>> changed = const {}])
    : changed = Map.unmodifiable({for (final e in changed.entries) e.key: List<KeyCombo>.unmodifiable(e.value)});

  /// Commands with keys of the user's own (maybe none at all).
  final Map<AppCommand, List<KeyCombo>> changed;

  /// A key the user gave to a command is taken from the commands that had
  /// it out of the box, where the two could be meant at the same time.
  late final Map<AppCommand, List<KeyCombo>> _keys = {
    for (final c in AppCommand.values)
      c:
          changed[c] ??
          [
            for (final k in c.defaultKeys)
              if (!changed.entries.any((e) => e.key.scope.overlaps(c.scope) && e.value.contains(k))) k,
          ],
  };

  late final Map<KeyCombo, List<AppCommand>> _commands = () {
    final out = <KeyCombo, List<AppCommand>>{};
    for (final e in _keys.entries) {
      for (final k in e.value) {
        (out[k] ??= []).add(e.key);
      }
    }
    return out;
  }();

  List<KeyCombo> keysOf(AppCommand c) => _keys[c]!;

  bool isChanged(AppCommand c) => !listEquals(keysOf(c), c.defaultKeys);

  bool get anyChanged => changed.isNotEmpty;

  /// The command [k] runs while the keyboard is in [panel] (null = in
  /// none).
  AppCommand? find(KeyCombo k, PanelId? panel) =>
      (_commands[k] ?? const <AppCommand>[]).where((c) => c.scope.worksIn(panel)).firstOrNull;

  /// Another command that [k] would be taken from if it went to [c].
  AppCommand? ownerOf(KeyCombo k, AppCommand c) =>
      (_commands[k] ?? const <AppCommand>[]).where((o) => o != c && o.scope.overlaps(c.scope)).firstOrNull;

  /// The first key of [c] as printed on the keyboard; null = it has none.
  String? label(AppCommand c) => keysOf(c).firstOrNull?.label;

  /// [text] with the keys of [commands] before its full stop: "Stop and
  /// return to the start (Space)."
  String hint(L10n l, String text, List<AppCommand> commands) {
    final keys = [for (final c in commands) ?label(c)];
    if (keys.isEmpty) return text;
    final list = '(${keys.map(ownDirection).join(l.localeName == 'fa' ? '، ' : ', ')})';
    return text.endsWith('.') ? '${text.substring(0, text.length - 1)} $list.' : '$text $list';
  }
}

final shortcutsProvider = NotifierProvider<ShortcutsNotifier, ShortcutMap>(ShortcutsNotifier.new);

/// The shortcuts, kept in the settings. Only what was changed is saved, so
/// new defaults of later versions arrive.
class ShortcutsNotifier extends Notifier<ShortcutMap> {
  static const prefsKey = 'shortcuts.v1';

  /// More keys than this do not help anybody.
  static const maxKeys = 3;

  @override
  ShortcutMap build() => ShortcutMap(_read(ref.watch(sharedPreferencesProvider).getString(prefsKey)));

  /// Whether [k] can be given to commands: keys that move around and keys
  /// of the system cannot.
  static bool allowed(KeyCombo k) => !k.navigates && !k.isSystem;

  /// What [_save] wrote. Anything unknown is left out: commands of another
  /// version, keys edited by hand.
  static Map<AppCommand, List<KeyCombo>> _read(String? json) {
    if (json == null) return const {};
    final Object? data;
    try {
      data = jsonDecode(json);
    } on FormatException {
      return const {};
    }
    if (data is! Map) return const {};
    final out = <AppCommand, List<KeyCombo>>{};
    for (final c in AppCommand.values) {
      final keys = data[c.name];
      if (keys is! List) continue;
      out[c] = [
        for (final k in {for (final text in keys.whereType<String>()) ?KeyCombo.decode(text)})
          // A key counts once among commands that can be meant together.
          if (allowed(k) && !out.entries.any((e) => e.key.scope.overlaps(c.scope) && e.value.contains(k))) k,
      ].take(maxKeys).toList();
    }
    return out;
  }

  void _set(Map<AppCommand, List<KeyCombo>> changed) {
    // Back at the keys out of the box: nothing to remember.
    changed.removeWhere((c, keys) => listEquals(keys, c.defaultKeys));
    state = ShortcutMap(changed);
    final prefs = ref.read(sharedPreferencesProvider);
    if (changed.isEmpty) {
      prefs.remove(prefsKey);
    } else {
      prefs.setString(
        prefsKey,
        jsonEncode({
          for (final e in changed.entries) e.key.name: [for (final k in e.value) k.encode()],
        }),
      );
    }
  }

  /// Takes [keys] from the changed commands that can be meant together
  /// with [c]. (Commands with their default keys give way by themselves.)
  Map<AppCommand, List<KeyCombo>> _without(Iterable<KeyCombo> keys, AppCommand c) => {
    for (final e in state.changed.entries)
      if (e.key != c)
        e.key: e.key.scope.overlaps(c.scope)
            ? [
                for (final k in e.value)
                  if (!keys.contains(k)) k,
              ]
            : e.value,
  };

  /// Gives [k] to [c] (and takes it from the command that had it). False
  /// when [c] has enough keys already or [k] cannot be given away.
  bool assign(AppCommand c, KeyCombo k) {
    final keys = state.keysOf(c);
    if (keys.contains(k)) return true;
    if (keys.length >= maxKeys || !allowed(k)) return false;
    _set({
      ..._without([k], c),
      c: [...keys, k],
    });
    return true;
  }

  void remove(AppCommand c, KeyCombo k) => _set({
    ...state.changed,
    c: [
      for (final x in state.keysOf(c))
        if (x != k) x,
    ],
  });

  /// Gives [c] its original keys back, also those that went to others.
  void reset(AppCommand c) => _set(_without(c.defaultKeys, c));

  void resetAll() => _set({});
}
