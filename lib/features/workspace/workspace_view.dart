import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assistant/assistant_panel.dart';
import '../automation/automation_editor.dart';
import '../browser/browser_panel.dart';
import '../channel_rack/channel_rack.dart';
import '../help/tour_spot.dart';
import '../instruments/channel_window.dart';
import '../mixer/fx_window.dart';
import '../mixer/mixer_panel.dart';
import '../narration/narration_panel.dart';
import '../piano_roll/piano_roll.dart';
import '../playlist/audio_clip_window.dart';
import '../playlist/playlist.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../design/panel.dart';
import '../../design/spoken.dart';
import '../../l10n/app_localizations.dart';
import 'panel_focus.dart';
import 'window_frame.dart';
import 'windows_state.dart';
import 'workspace_state.dart';

String panelTitle(L10n l, PanelId p) => switch (p) {
  PanelId.channelRack => l.panelChannelRack,
  PanelId.pianoRoll => l.panelPianoRoll,
  PanelId.playlist => l.panelPlaylist,
  PanelId.mixer => l.panelMixer,
  PanelId.browser => l.panelBrowser,
  PanelId.narration => l.panelNarration,
  PanelId.assistant => l.panelAssistant,
};

Mm6Icons panelIcon(PanelId p) => switch (p) {
  PanelId.channelRack => Mm6Icons.channelRack,
  PanelId.pianoRoll => Mm6Icons.pianoRoll,
  PanelId.playlist => Mm6Icons.playlist,
  PanelId.mixer => Mm6Icons.mixer,
  PanelId.browser => Mm6Icons.browser,
  PanelId.narration => Mm6Icons.narrator,
  PanelId.assistant => Mm6Icons.assistant,
};

/// Time-based editors must stay LTR in the Persian UI.
bool isTimeEditor(PanelId p) => p == PanelId.channelRack || p == PanelId.pianoRoll || p == PanelId.playlist;

/// Central workspace: docked panels with draggable splits, a tab area for
/// Playlist / Piano Roll, maximize, floating panels, and over them all the
/// editor windows.
class WorkspaceView extends ConsumerWidget {
  const WorkspaceView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ws = ref.watch(workspaceProvider);
    // What moves by itself in a panel or window (automated knobs) has the
    // LayoutBuilders here laid out again with every frame. All they draw are
    // a few frames; the boundary keeps the window's background out of it.
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, box) {
          final filling = ws.filling;
          final docked = filling != null ? _DockedPanel(id: filling) : _DockLayout(ws: ws);
          return Stack(
            children: [
              Positioned.fill(child: docked),
              for (final e in ws.floating.entries)
                if (ws.isOpen(e.key))
                  _FloatingPanel(key: ValueKey(e.key), id: e.key, rect: e.value, bounds: box.biggest),
              const Positioned.fill(child: WindowLayer()),
            ],
          );
        },
      ),
    );
  }
}

/// The editor windows (effects, instruments, clips), the front one on top.
class WindowLayer extends ConsumerWidget {
  const WindowLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final windows = ref.watch(windowsProvider);
    return LayoutBuilder(
      builder: (context, box) {
        ref.read(windowsProvider.notifier).area = box.biggest;
        return Stack(
          children: [
            for (final (i, w) in windows.indexed)
              _window(WindowPlace(w, bounds: box.biggest, front: i == windows.length - 1)),
          ],
        );
      },
    );
  }

  static Widget _window(WindowPlace place) {
    final key = ValueKey(place.window.id);
    return switch (place.window.kind) {
      WindowKind.effect => EffectWindow(key: key, place: place),
      WindowKind.channel => ChannelWindow(key: key, place: place),
      WindowKind.audio => AudioClipWindow(key: key, place: place),
      WindowKind.automation => AutomationWindow(key: key, place: place),
    };
  }
}

class _DockLayout extends ConsumerWidget {
  const _DockLayout({required this.ws});
  final WorkspaceState ws;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wn = ref.read(workspaceProvider.notifier);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final tabs = mainTabPanels.where(ws.isDocked).toList();
    final side = sideTabPanels.where(ws.isDocked).toList();
    final rack = ws.isDocked(PanelId.channelRack);

    Widget upper;
    if (rack && tabs.isNotEmpty) {
      upper = LayoutBuilder(
        builder: (context, box) {
          final room = box.maxWidth - Sp.x1;
          final w = math.max(_minRack, math.min(room * ws.rackFraction, room - _minTabArea));
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: w,
                child: const _DockedPanel(id: PanelId.channelRack),
              ),
              _Splitter(axis: Axis.horizontal, onDrag: (d) => wn.setRackFraction((w + (rtl ? -d : d)) / room)),
              Expanded(
                child: _TabArea(tabs: tabs, active: ws.activeTab),
              ),
            ],
          );
        },
      );
    } else if (rack) {
      upper = const _DockedPanel(id: PanelId.channelRack);
    } else if (tabs.isNotEmpty) {
      upper = _TabArea(tabs: tabs, active: ws.activeTab);
    } else {
      upper = const SizedBox.expand();
    }

    return LayoutBuilder(
      builder: (context, box) {
        final (:browser, :narration, :mixer) = dockSizes(ws, box.biggest);
        final center = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: upper),
            if (ws.isDocked(PanelId.mixer)) ...[
              _Splitter(axis: Axis.vertical, onDrag: (d) => wn.setMixerHeight(mixer - d)),
              SizedBox(
                height: mixer,
                child: const _DockedPanel(id: PanelId.mixer),
              ),
            ],
          ],
        );
        // Row follows the shell direction, so the browser sits on the right
        // in the Persian UI (and narration and the assistant on the other
        // side).
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ws.isDocked(PanelId.browser)) ...[
              SizedBox(
                width: browser,
                child: const _DockedPanel(id: PanelId.browser),
              ),
              _Splitter(axis: Axis.horizontal, onDrag: (d) => wn.setBrowserWidth(browser + (rtl ? -d : d))),
            ],
            Expanded(child: center),
            if (side.isNotEmpty) ...[
              _Splitter(axis: Axis.horizontal, onDrag: (d) => wn.setNarrationWidth(narration - (rtl ? -d : d))),
              SizedBox(
                width: narration,
                child: _TabArea(tabs: side, active: ws.activeSide),
              ),
            ],
          ],
        );
      },
    );
  }

  static const _minRack = 150.0;
  static const _minTabArea = 220.0;
}

/// The 4 px gutter between panels doubles as the resize handle.
class _Splitter extends StatefulWidget {
  const _Splitter({required this.axis, required this.onDrag});

  /// horizontal = a vertical bar between side-by-side panels.
  final Axis axis;
  final ValueChanged<double> onDrag;

  @override
  State<_Splitter> createState() => _SplitterState();
}

class _SplitterState extends State<_Splitter> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final h = widget.axis == Axis.horizontal;
    return MouseRegion(
      cursor: h ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _active = true),
      onExit: (_) => setState(() => _active = false),
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: h ? (d) => widget.onDrag(d.delta.dx) : null,
        onVerticalDragUpdate: h ? null : (d) => widget.onDrag(d.delta.dy),
        child: SizedBox(
          width: h ? Sp.x1 : null,
          height: h ? null : Sp.x1,
          child: Center(
            child: AnimatedContainer(
              duration: context.motion(Motion.fast),
              width: h ? 1 : null,
              height: h ? null : 1,
              color: _active ? c.accent : const Color(0x00000000),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabArea extends ConsumerWidget {
  const _TabArea({required this.tabs, required this.active});
  final List<PanelId> tabs;
  final PanelId active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = tabs.contains(active) ? active : tabs.first;
    return _DockedPanel(id: shown, tabs: tabs.length > 1 ? tabs : null);
  }
}

class _DockedPanel extends ConsumerWidget {
  const _DockedPanel({required this.id, this.tabs});
  final PanelId id;
  final List<PanelId>? tabs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maximized = ref.watch(workspaceProvider.select((w) => w.filling == id));
    final active = ref.watch(activePanelProvider.select((p) => p == id));
    final keys = ref.watch(shortcutsProvider);
    final wn = ref.read(workspaceProvider.notifier);
    final l = L10n.of(context);
    final panel = Mm6Panel(
      header: PanelHeader(
        number: id.number,
        title: panelTitle(l, id),
        active: active,
        onDoubleTap: () => wn.toggleMaximize(id),
        leading: tabs == null ? null : _TabStrip(tabs: tabs!, active: id),
        actions: [
          HeaderAction(
            icon: Mm6Icons.float,
            label: l.panelFloat,
            onPressed: () {
              final size = MediaQuery.sizeOf(context);
              final w = (size.width * 0.5).clamp(360.0, 900.0);
              final h = (size.height * 0.5).clamp(240.0, 640.0);
              wn.float(id, Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 3, w, h));
            },
          ),
          HeaderAction(
            icon: maximized ? Mm6Icons.restore : Mm6Icons.maximize,
            label: maximized ? l.panelRestore : l.panelMaximize,
            hint: active
                ? keys.hint(l, maximized ? l.panelRestore : l.panelMaximize, [AppCommand.maximizePanel])
                : null,
            onPressed: () => wn.toggleMaximize(id),
          ),
          HeaderAction(
            icon: Mm6Icons.close,
            label: l.panelClose,
            hint: keys.hint(l, l.panelClose, [panelCommand(id)]),
            onPressed: () => wn.close(id),
          ),
        ],
      ),
      child: PanelBody(id: id),
    );
    // The tabs take turns in one place: each has a focus area of its own.
    return PanelFocus(
      key: ValueKey(id),
      id: id,
      child: TourSpot(
        spot: id,
        child: SpokenGroup(label: panelTitle(l, id), child: panel),
      ),
    );
  }
}

class _TabStrip extends ConsumerWidget {
  const _TabStrip({required this.tabs, required this.active});
  final List<PanelId> tabs;
  final PanelId active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final keys = ref.watch(shortcutsProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final t in tabs)
          if (t != active)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: Sp.x1),
              child: Mm6Button(
                label: panelTitle(l, t),
                icon: panelIcon(t),
                iconSize: 13,
                height: 22,
                dense: true,
                hint: keys.hint(l, l.panelToggleHint(panelTitle(l, t)), [panelCommand(t)]),
                onPressed: () => ref.read(workspaceProvider.notifier).show(t),
              ),
            ),
      ],
    );
  }
}

class _FloatingPanel extends ConsumerWidget {
  const _FloatingPanel({super.key, required this.id, required this.rect, required this.bounds});
  final PanelId id;
  final Rect rect;
  final Size bounds;

  Rect _clamp(Rect r) {
    final w = r.width.clamp(280.0, bounds.width);
    final h = r.height.clamp(180.0, bounds.height);
    final left = r.left.clamp(0.0, (bounds.width - w).clamp(0.0, double.infinity));
    final top = r.top.clamp(0.0, (bounds.height - h).clamp(0.0, double.infinity));
    return Rect.fromLTWH(left, top, w, h);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wn = ref.read(workspaceProvider.notifier);
    final active = ref.watch(activePanelProvider.select((p) => p == id));
    final keys = ref.watch(shortcutsProvider);
    final l = L10n.of(context);
    final c = context.colors;
    final r = _clamp(rect);
    return Positioned.fromRect(
      rect: r,
      child: PanelFocus(
        id: id,
        child: SpokenGroup(
          label: panelTitle(l, id),
          child: Listener(
            onPointerDown: (_) => wn.front(id),
            child: TourSpot(
              spot: id,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: Radii.panelBr,
                  // A second hairline ring separates the window from what it
                  // overlaps — no drop shadow.
                  border: Border.all(color: c.bg, width: 2),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Mm6Panel(
                        highlighted: true,
                        header: MouseRegion(
                          cursor: SystemMouseCursors.move,
                          child: GestureDetector(
                            excludeFromSemantics: true,
                            onPanUpdate: (d) => wn.moveFloating(id, (r) => _clamp(r.shift(d.delta))),
                            child: PanelHeader(
                              number: id.number,
                              title: panelTitle(l, id),
                              dragHandle: true,
                              active: active,
                              actions: [
                                HeaderAction(icon: Mm6Icons.dock, label: l.panelDock, onPressed: () => wn.dock(id)),
                                HeaderAction(
                                  icon: Mm6Icons.close,
                                  label: l.panelClose,
                                  hint: keys.hint(l, l.panelClose, [panelCommand(id)]),
                                  onPressed: () => wn.close(id),
                                ),
                              ],
                            ),
                          ),
                        ),
                        child: PanelBody(id: id),
                      ),
                    ),
                    ResizeGrip(
                      onDrag: (d) => wn.moveFloating(
                        id,
                        (r) => _clamp(Rect.fromLTWH(r.left, r.top, r.width + d.dx, r.height + d.dy)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Panel contents.
class PanelBody extends StatelessWidget {
  const PanelBody({super.key, required this.id});
  final PanelId id;

  @override
  Widget build(BuildContext context) => switch (id) {
    PanelId.channelRack => const ChannelRack(),
    PanelId.pianoRoll => const PianoRoll(),
    PanelId.playlist => const Playlist(),
    PanelId.mixer => const MixerPanel(),
    PanelId.browser => const BrowserPanel(),
    PanelId.narration => const NarrationPanel(),
    PanelId.assistant => const AssistantPanel(),
  };
}
