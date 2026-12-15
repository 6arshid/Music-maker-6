import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../narration/narration_prefs.dart';

/// Every dockable panel. The number is the editorial index shown in the
/// panel header ("01 — …").
enum PanelId {
  channelRack(1, LogicalKeyboardKey.f6, 'F6'),
  pianoRoll(2, LogicalKeyboardKey.f7, 'F7'),
  playlist(3, LogicalKeyboardKey.f5, 'F5'),
  mixer(4, LogicalKeyboardKey.f9, 'F9'),
  browser(5, LogicalKeyboardKey.f8, 'F8'),

  /// Only while narration is switched on in the settings.
  narration(6, null, '');

  const PanelId(this.number, this.key, this.keyLabel);
  final int number;

  /// Function key that toggles it (null = from the View menu only).
  final LogicalKeyboardKey? key;
  final String keyLabel;
}

/// Panels that share the main tab area.
const mainTabPanels = [PanelId.playlist, PanelId.pianoRoll];

class WorkspaceState {
  const WorkspaceState({
    this.visible = const {PanelId.browser, PanelId.channelRack, PanelId.playlist, PanelId.mixer},
    this.activeTab = PanelId.playlist,
    this.maximized,
    this.floating = const {},
    this.browserWidth = 240,
    this.rackFraction = 0.58,
    this.mixerHeight = 300,
    this.narrationWidth = 400,
  });

  final Set<PanelId> visible;
  final PanelId activeTab;
  final PanelId? maximized;

  /// Panels detached from the dock, with their window rectangle.
  final Map<PanelId, Rect> floating;
  final double browserWidth;
  final double rackFraction;
  final double mixerHeight;

  /// The narration panel docks at the side opposite the browser.
  final double narrationWidth;

  bool isOpen(PanelId p) => visible.contains(p);
  bool isFloating(PanelId p) => floating.containsKey(p);
  bool isDocked(PanelId p) => isOpen(p) && !isFloating(p);

  WorkspaceState copyWith({
    Set<PanelId>? visible,
    PanelId? activeTab,
    PanelId? maximized,
    bool clearMaximized = false,
    Map<PanelId, Rect>? floating,
    double? browserWidth,
    double? rackFraction,
    double? mixerHeight,
    double? narrationWidth,
  }) => WorkspaceState(
    visible: visible ?? this.visible,
    activeTab: activeTab ?? this.activeTab,
    maximized: clearMaximized ? null : (maximized ?? this.maximized),
    floating: floating ?? this.floating,
    browserWidth: browserWidth ?? this.browserWidth,
    rackFraction: rackFraction ?? this.rackFraction,
    mixerHeight: mixerHeight ?? this.mixerHeight,
    narrationWidth: narrationWidth ?? this.narrationWidth,
  );
}

/// The sizes the docked side panels and the mixer are drawn with in a
/// workspace of [room]: the user's, as long as the middle stays usable. In
/// a small window narration gives way first, then the browser.
({double browser, double narration, double mixer}) dockSizes(WorkspaceState ws, Size room) {
  const splitter = 4.0;
  const minMiddle = 440.0;
  const minNarration = 300.0;
  const minBrowser = 180.0;
  const minUpper = 160.0;
  const minMixer = WorkspaceNotifier.minMixerHeight;

  final hasBrowser = ws.isDocked(PanelId.browser);
  final hasNarration = ws.isDocked(PanelId.narration);
  var browser = hasBrowser ? ws.browserWidth : 0.0;
  var narration = hasNarration ? ws.narrationWidth : 0.0;
  final sides = room.width - minMiddle - (hasBrowser ? splitter : 0) - (hasNarration ? splitter : 0);
  if (hasNarration && browser + narration > sides) {
    narration = math.min(narration, math.max(minNarration, sides - browser));
  }
  if (hasBrowser && browser + narration > sides) {
    browser = math.min(browser, math.max(minBrowser, sides - narration));
  }
  return (
    browser: browser,
    narration: narration,
    mixer: math.min(ws.mixerHeight, math.max(minMixer, room.height - splitter - minUpper)),
  );
}

final workspaceProvider = NotifierProvider<WorkspaceNotifier, WorkspaceState>(WorkspaceNotifier.new);

class WorkspaceNotifier extends Notifier<WorkspaceState> {
  @override
  WorkspaceState build() {
    // The narration panel comes and goes with its switch.
    ref.listen<bool>(
      narrationPrefsProvider.select((p) => p.enabled),
      (_, on) => on ? open(PanelId.narration) : close(PanelId.narration),
    );
    return _initial();
  }

  /// The default layout; with narration on, its panel is part of it.
  WorkspaceState _initial() {
    const s = WorkspaceState();
    if (!ref.read(narrationPrefsProvider).enabled) return s;
    return s.copyWith(visible: {...s.visible, PanelId.narration});
  }

  void reset() => state = _initial();

  /// F5–F9 behaviour: a hidden panel opens (and comes to front in the tab
  /// area); a visible one closes.
  void toggle(PanelId p) {
    final open = state.isOpen(p);
    if (mainTabPanels.contains(p) && open && state.activeTab != p && !state.isFloating(p)) {
      state = state.copyWith(activeTab: p);
      return;
    }
    final visible = {...state.visible};
    open ? visible.remove(p) : visible.add(p);
    state = state.copyWith(
      visible: visible,
      activeTab: !open && mainTabPanels.contains(p) ? p : null,
      clearMaximized: open && state.maximized == p,
    );
  }

  void close(PanelId p) {
    if (!state.isOpen(p)) return;
    final visible = {...state.visible}..remove(p);
    final floating = {...state.floating}..remove(p);
    var tab = state.activeTab;
    if (tab == p) tab = mainTabPanels.firstWhere((t) => t != p && visible.contains(t), orElse: () => tab);
    state = state.copyWith(visible: visible, floating: floating, activeTab: tab, clearMaximized: state.maximized == p);
  }

  void activateTab(PanelId p) => state = state.copyWith(activeTab: p, visible: {...state.visible, p});

  void toggleMaximize(PanelId p) =>
      state = state.maximized == p ? state.copyWith(clearMaximized: true) : state.copyWith(maximized: p);

  void float(PanelId p, Rect rect) => state = state.copyWith(
    floating: {...state.floating, p: rect},
    visible: {...state.visible, p},
    clearMaximized: state.maximized == p,
  );

  void moveFloating(PanelId p, Rect rect) {
    if (!state.isFloating(p)) return;
    state = state.copyWith(floating: {...state.floating, p: rect});
  }

  void dock(PanelId p) => state = state.copyWith(floating: {...state.floating}..remove(p));

  void setBrowserWidth(double w) => state = state.copyWith(browserWidth: w.clamp(180, 480));
  void setRackFraction(double f) => state = state.copyWith(rackFraction: f.clamp(0.2, 0.8));
  void setMixerHeight(double h) => state = state.copyWith(mixerHeight: h.clamp(minMixerHeight, 640));

  /// Less than this cuts off the strips' buttons.
  static const minMixerHeight = 224.0;
  void setNarrationWidth(double w) => state = state.copyWith(narrationWidth: w.clamp(320, 720));

  /// Opens a panel (and brings a tab to the front); no-op when open.
  void open(PanelId p) {
    if (state.isOpen(p)) {
      if (mainTabPanels.contains(p)) activateTab(p);
      return;
    }
    toggle(p);
  }
}
