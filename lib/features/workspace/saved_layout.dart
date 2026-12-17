import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:shared_preferences/shared_preferences.dart';

import '../../services/native_window.dart';
import 'workspace_state.dart';

/// The panels and the place of the window, kept from one start to the next.
/// Both are written when the app closes.
abstract final class SavedLayout {
  static const _kPanels = 'workspace.layout';
  static const _kWindow = 'workspace.window';

  /// The saved panels, or null when there are none (or no readable ones).
  static WorkspaceState? panels(SharedPreferences prefs) {
    final text = prefs.getString(_kPanels);
    if (text == null) return null;
    try {
      return _decode(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  static Future<void> save(SharedPreferences prefs, WorkspaceState panels) async {
    await prefs.setString(_kPanels, jsonEncode(_encode(panels)));
    final place = await NativePlacement.read();
    if (place != null) await prefs.setString(_kWindow, place.join(','));
  }

  /// Puts the window where it was; before it is shown.
  static Future<void> placeWindow(SharedPreferences prefs) async {
    final place = [for (final n in (prefs.getString(_kWindow) ?? '').split(',')) ?int.tryParse(n)];
    if (place.length == 5) await NativePlacement.apply(place);
  }

  // A maximized panel is a moment's view, not a part of the layout.
  static Map<String, Object?> _encode(WorkspaceState s) => {
    'visible': [for (final p in s.visible) p.name],
    'tab': s.activeTab.name,
    'side': s.activeSide.name,
    'floating': [
      for (final MapEntry(key: p, value: r) in s.floating.entries) [p.name, r.left, r.top, r.width, r.height],
    ],
    'browser': s.browserWidth,
    'rack': s.rackFraction,
    'mixer': s.mixerHeight,
    'narration': s.narrationWidth,
  };

  static WorkspaceState? _decode(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final visible = json['visible'];
    if (visible is! List<Object?>) return null;
    PanelId? panel(Object? name) => PanelId.values.where((p) => p.name == name).firstOrNull;
    double size(String key, double fallback, double min, double max) => switch (json[key]) {
      final num n when n.isFinite => n.toDouble().clamp(min, max),
      _ => fallback,
    };
    final open = {for (final name in visible) ?panel(name)};
    final tab = panel(json['tab']);
    final side = panel(json['side']);
    const usual = WorkspaceState();
    return WorkspaceState(
      visible: open,
      activeTab: mainTabPanels.contains(tab) ? tab! : usual.activeTab,
      activeSide: sideTabPanels.contains(side) ? side! : usual.activeSide,
      floating: {
        for (final f in json['floating'] is List<Object?> ? json['floating']! as List<Object?> : const <Object?>[])
          if (f case [final name, final num x, final num y, final num w, final num h])
            if (panel(name) case final p? when open.contains(p) && w > 0 && h > 0)
              p: Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()),
      },
      browserWidth: size('browser', usual.browserWidth, WorkspaceNotifier.minBrowser, WorkspaceNotifier.maxBrowser),
      rackFraction: size('rack', usual.rackFraction, WorkspaceNotifier.minRack, WorkspaceNotifier.maxRack),
      mixerHeight: size('mixer', usual.mixerHeight, WorkspaceNotifier.minMixerHeight, WorkspaceNotifier.maxMixerHeight),
      narrationWidth: size(
        'narration',
        usual.narrationWidth,
        WorkspaceNotifier.minNarration,
        WorkspaceNotifier.maxNarration,
      ),
    );
  }
}
