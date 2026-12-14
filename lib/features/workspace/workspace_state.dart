import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Every dockable panel. The number is the editorial index shown in the
/// panel header ("01 — …").
enum PanelId {
  channelRack(1, LogicalKeyboardKey.f6, 'F6', 1),
  pianoRoll(2, LogicalKeyboardKey.f7, 'F7', 2),
  playlist(3, LogicalKeyboardKey.f5, 'F5', 3),
  mixer(4, LogicalKeyboardKey.f9, 'F9', 4),
  browser(5, LogicalKeyboardKey.f8, 'F8', 6);

  const PanelId(this.number, this.key, this.keyLabel, this.buildStage);
  final int number;
  final LogicalKeyboardKey key;
  final String keyLabel;

  /// Roadmap stage in which the panel's editor is implemented.
  final int buildStage;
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
    this.rackFraction = 0.42,
    this.mixerHeight = 260,
  });

  final Set<PanelId> visible;
  final PanelId activeTab;
  final PanelId? maximized;

  /// Panels detached from the dock, with their window rectangle.
  final Map<PanelId, Rect> floating;
  final double browserWidth;
  final double rackFraction;
  final double mixerHeight;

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
  }) => WorkspaceState(
    visible: visible ?? this.visible,
    activeTab: activeTab ?? this.activeTab,
    maximized: clearMaximized ? null : (maximized ?? this.maximized),
    floating: floating ?? this.floating,
    browserWidth: browserWidth ?? this.browserWidth,
    rackFraction: rackFraction ?? this.rackFraction,
    mixerHeight: mixerHeight ?? this.mixerHeight,
  );
}

final workspaceProvider = NotifierProvider<WorkspaceNotifier, WorkspaceState>(WorkspaceNotifier.new);

class WorkspaceNotifier extends Notifier<WorkspaceState> {
  @override
  WorkspaceState build() => const WorkspaceState();

  void reset() => state = const WorkspaceState();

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
  void setMixerHeight(double h) => state = state.copyWith(mixerHeight: h.clamp(140, 640));
}
