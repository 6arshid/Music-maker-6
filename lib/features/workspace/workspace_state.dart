import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'package:flutter/widgets.dart' show FocusNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../narration/narration_prefs.dart';
import 'panel_focus.dart';
import 'saved_layout.dart';

/// Every dockable panel. The number is the editorial index shown in the
/// panel header ("01 — …").
enum PanelId {
  channelRack(1),
  pianoRoll(2),
  playlist(3),
  mixer(4),
  browser(5),

  /// Only while narration is switched on in the settings.
  narration(6),

  /// The AI that makes music and narration on request.
  assistant(7);

  const PanelId(this.number);
  final int number;
}

/// Whether [id] can be opened here. A web page has no narration and no
/// assistant: both talk to programs and services through `dart:io`.
bool panelAvailable(PanelId id) => !onWeb || (id != PanelId.narration && id != PanelId.assistant);

/// Panels that share the main tab area.
const mainTabPanels = [PanelId.playlist, PanelId.pianoRoll];

/// Panels that share the side opposite the browser.
const sideTabPanels = [PanelId.narration, PanelId.assistant];

/// The panels [p] takes turns with in one place, itself included; none when
/// it has a place of its own.
List<PanelId> tabsWith(PanelId p) => mainTabPanels.contains(p)
    ? mainTabPanels
    : sideTabPanels.contains(p)
    ? sideTabPanels
    : const [];

class WorkspaceState {
  const WorkspaceState({
    this.visible = const {PanelId.browser, PanelId.channelRack, PanelId.playlist, PanelId.mixer},
    this.activeTab = PanelId.playlist,
    this.activeSide = PanelId.narration,
    this.maximized,
    this.floating = const {},
    this.browserWidth = 240,
    this.rackFraction = 0.58,
    this.mixerHeight = 300,
    this.narrationWidth = 400,
  });

  final Set<PanelId> visible;
  final PanelId activeTab;
  final PanelId activeSide;
  final PanelId? maximized;

  /// Panels detached from the dock, with their window rectangle; the front
  /// one last.
  final Map<PanelId, Rect> floating;
  final double browserWidth;
  final double rackFraction;
  final double mixerHeight;

  /// The width of the side opposite the browser, where narration and the
  /// assistant dock.
  final double narrationWidth;

  bool isOpen(PanelId p) => visible.contains(p);
  bool isFloating(PanelId p) => floating.containsKey(p);
  bool isDocked(PanelId p) => isOpen(p) && !isFloating(p);

  /// The docked panel that fills the workspace, if one does.
  PanelId? get filling => maximized != null && isDocked(maximized!) ? maximized : null;

  /// The panel in front of the shared tab area (null = neither is docked).
  PanelId? get frontTab => isDocked(activeTab) ? activeTab : mainTabPanels.where(isDocked).firstOrNull;

  /// The same for the side opposite the browser.
  PanelId? get frontSide => isDocked(activeSide) ? activeSide : sideTabPanels.where(isDocked).firstOrNull;

  /// Whether the panel can be seen: open, and neither behind the other tab
  /// nor behind a maximized panel.
  bool isShown(PanelId p) {
    if (!isOpen(p)) return false;
    if (isFloating(p)) return true;
    if (filling case final m?) return m == p;
    return tabsWith(p).isEmpty || frontTab == p || frontSide == p;
  }

  WorkspaceState copyWith({
    Set<PanelId>? visible,
    PanelId? activeTab,
    PanelId? activeSide,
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
    activeSide: activeSide ?? this.activeSide,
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
/// a small window the side of narration and the assistant gives way first, then
/// the browser.
({double browser, double narration, double mixer}) dockSizes(WorkspaceState ws, Size room) {
  const splitter = 4.0;
  const minMiddle = 440.0;
  const minNarration = 300.0;
  const minBrowser = WorkspaceNotifier.minBrowser;
  const minUpper = 160.0;
  const minMixer = WorkspaceNotifier.minMixerHeight;

  final hasBrowser = ws.isDocked(PanelId.browser);
  final hasNarration = ws.frontSide != null;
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
    ref.listen<bool>(narrationPrefsProvider.select((p) => p.enabled), (_, on) {
      if (!on) return close(PanelId.narration);
      // The assistant may have switched it on: it stays in front.
      if (state.frontSide == PanelId.assistant && state.isShown(PanelId.assistant)) {
        state = state.copyWith(activeSide: PanelId.assistant, visible: {...state.visible, PanelId.narration});
      } else {
        show(PanelId.narration);
      }
    });
    final saved = SavedLayout.panels(ref.read(sharedPreferencesProvider));
    if (saved == null) return _initial();
    if (onWeb) {
      return saved.copyWith(
        visible: saved.visible.where(panelAvailable).toSet(),
        floating: {...saved.floating}..removeWhere((id, _) => !panelAvailable(id)),
      );
    }
    // It may have been saved while narration was on.
    if (ref.read(narrationPrefsProvider).enabled || !saved.isOpen(PanelId.narration)) return saved;
    return saved.copyWith(
      visible: {...saved.visible}..remove(PanelId.narration),
      floating: {...saved.floating}..remove(PanelId.narration),
    );
  }

  /// The default layout; with narration on, its panel is part of it.
  WorkspaceState _initial() {
    const s = WorkspaceState();
    if (!ref.read(narrationPrefsProvider).enabled) return s;
    return s.copyWith(visible: {...s.visible, PanelId.narration});
  }

  void reset() => state = _initial();

  WorkspaceState? _held;

  /// What is shown from now on is only for a look around: [release] brings
  /// the layout of this moment back.
  void hold() => _held ??= state;

  void release() {
    final held = _held;
    _held = null;
    if (held != null) state = held;
  }

  /// The layout to save.
  WorkspaceState get lasting => _held ?? state;

  /// The panel keys (F5–F9): a panel that can be seen closes; one that is
  /// closed or hidden (behind a tab or a maximized panel) comes up.
  void toggle(PanelId p) {
    if (!state.isShown(p)) return show(p);
    state = state.copyWith(visible: {...state.visible}..remove(p), clearMaximized: state.maximized == p);
  }

  /// Opens [p] if need be, brings it into view and gives it the keyboard:
  /// its editor, or the control [on].
  void show(PanelId p, {FocusNode? on}) {
    if (!panelAvailable(p)) return;
    final tabs = tabsWith(p);
    var next = _inFront(p).copyWith(visible: {...state.visible, p});
    // The tabs share one place, maximized too; any other panel would stay
    // hidden behind the maximized one.
    if (next.filling case final m? when m != p && !next.isFloating(p)) {
      next = tabs.contains(m) ? next.copyWith(maximized: p) : next.copyWith(clearMaximized: true);
    }
    state = next;
    front(p);
    ref.read(panelFocusProvider.notifier).focus(p, on: on);
  }

  /// [state] with [p] as the chosen tab of its place.
  WorkspaceState _inFront(PanelId p) =>
      state.copyWith(activeTab: mainTabPanels.contains(p) ? p : null, activeSide: sideTabPanels.contains(p) ? p : null);

  /// Puts a floating panel over the other ones.
  void front(PanelId p) {
    final rect = state.floating[p];
    if (rect == null || state.floating.keys.last == p) return;
    state = state.copyWith(
      floating: {...state.floating}
        ..remove(p)
        ..[p] = rect,
    );
  }

  /// Takes the keyboard from panel to panel, in the order of their
  /// numbers; a maximized one hands its place on.
  void showNext(PanelId? from, {bool back = false}) {
    final open = PanelId.values.where(state.isOpen).toList();
    if (open.isEmpty) return;
    final i = from == null ? -1 : open.indexOf(from);
    final p = open[i < 0 ? (back ? open.length - 1 : 0) : (i + (back ? -1 : 1)) % open.length];
    if (state.filling != null && !state.isFloating(p)) state = state.copyWith(maximized: p);
    show(p);
  }

  void close(PanelId p) {
    if (!state.isOpen(p)) return;
    final visible = {...state.visible}..remove(p);
    final floating = {...state.floating}..remove(p);
    PanelId left(PanelId tab) =>
        tab == p ? tabsWith(p).firstWhere((t) => t != p && visible.contains(t), orElse: () => tab) : tab;
    state = state.copyWith(
      visible: visible,
      floating: floating,
      activeTab: left(state.activeTab),
      activeSide: left(state.activeSide),
      clearMaximized: state.maximized == p,
    );
  }

  /// Fills the workspace with [p] (a floating one docks), or goes back to
  /// the layout.
  void toggleMaximize(PanelId p) {
    state = state.filling == p
        ? state.copyWith(clearMaximized: true)
        : _inFront(p).copyWith(maximized: p, visible: {...state.visible, p}, floating: {...state.floating}..remove(p));
    ref.read(panelFocusProvider.notifier).focus(p);
  }

  void float(PanelId p, Rect rect) {
    state = state.copyWith(
      floating: {...state.floating, p: rect},
      visible: {...state.visible, p},
      clearMaximized: state.maximized == p,
    );
    ref.read(panelFocusProvider.notifier).focus(p);
  }

  /// Changes the rectangle of a floating panel from its current one (drags
  /// build on the last move even within one frame).
  void moveFloating(PanelId p, Rect Function(Rect current) f) {
    final rect = state.floating[p];
    if (rect != null) state = state.copyWith(floating: {...state.floating, p: f(rect)});
  }

  void dock(PanelId p) {
    state = state.copyWith(floating: {...state.floating}..remove(p));
    show(p);
  }

  void setBrowserWidth(double w) => state = state.copyWith(browserWidth: w.clamp(minBrowser, maxBrowser));
  void setRackFraction(double f) => state = state.copyWith(rackFraction: f.clamp(minRack, maxRack));
  void setMixerHeight(double h) => state = state.copyWith(mixerHeight: h.clamp(minMixerHeight, maxMixerHeight));

  void setNarrationWidth(double w) => state = state.copyWith(narrationWidth: w.clamp(minNarration, maxNarration));

  static const minBrowser = 180.0;
  static const maxBrowser = 480.0;
  static const minRack = 0.2;
  static const maxRack = 0.8;

  /// Less than this cuts off the strips' buttons.
  static const minMixerHeight = 224.0;
  static const maxMixerHeight = 640.0;
  static const minNarration = 320.0;
  static const maxNarration = 720.0;
}
