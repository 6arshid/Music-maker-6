import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../automation/automation_editor.dart';
import '../channel_rack/channel_rack.dart';
import '../mixer/fx_window.dart';
import '../mixer/mixer_panel.dart';
import '../mixer/mixer_state.dart';
import '../piano_roll/piano_roll.dart';
import '../playlist/playlist.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../design/ltr_editor.dart';
import '../../design/panel.dart';
import '../../l10n/app_localizations.dart';
import 'workspace_state.dart';

String panelTitle(L10n l, PanelId p) => switch (p) {
  PanelId.channelRack => l.panelChannelRack,
  PanelId.pianoRoll => l.panelPianoRoll,
  PanelId.playlist => l.panelPlaylist,
  PanelId.mixer => l.panelMixer,
  PanelId.browser => l.panelBrowser,
};

Mm6Icons panelIcon(PanelId p) => switch (p) {
  PanelId.channelRack => Mm6Icons.channelRack,
  PanelId.pianoRoll => Mm6Icons.pianoRoll,
  PanelId.playlist => Mm6Icons.playlist,
  PanelId.mixer => Mm6Icons.mixer,
  PanelId.browser => Mm6Icons.browser,
};

/// Time-based editors must stay LTR in the Persian UI.
bool isTimeEditor(PanelId p) => p == PanelId.channelRack || p == PanelId.pianoRoll || p == PanelId.playlist;

/// Central workspace: docked panels with draggable splits, a tab area for
/// Playlist / Piano Roll, maximize, and floating panel windows.
class WorkspaceView extends ConsumerWidget {
  const WorkspaceView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ws = ref.watch(workspaceProvider);
    final fxWindows = ref.watch(fxWindowsProvider);
    final autoEditor = ref.watch(automationEditorProvider);
    return LayoutBuilder(
      builder: (context, box) {
        final docked = ws.maximized != null && ws.isDocked(ws.maximized!)
            ? _DockedPanel(id: ws.maximized!)
            : _DockLayout(ws: ws);
        return Stack(
          children: [
            Positioned.fill(child: docked),
            for (final e in ws.floating.entries)
              if (ws.isOpen(e.key)) _FloatingPanel(id: e.key, rect: e.value, bounds: box.biggest),
            // Effect editors float above the panels.
            for (var i = 0; i < fxWindows.length; i++)
              FxWindowFrame(
                key: ValueKey('fx-${fxWindows[i].effectId}'),
                window: fxWindows[i],
                bounds: box.biggest,
                front: i == fxWindows.length - 1,
              ),
            if (autoEditor != null)
              AutomationEditorFrame(
                key: ValueKey('auto-${autoEditor.clipId}'),
                window: autoEditor,
                bounds: box.biggest,
              ),
          ],
        );
      },
    );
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
    final rack = ws.isDocked(PanelId.channelRack);

    Widget upper;
    if (rack && tabs.isNotEmpty) {
      upper = LayoutBuilder(
        builder: (context, box) {
          final w = (box.maxWidth - Sp.x1) * ws.rackFraction;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: w,
                child: const _DockedPanel(id: PanelId.channelRack),
              ),
              _Splitter(
                axis: Axis.horizontal,
                onDrag: (d) => wn.setRackFraction(ws.rackFraction + (rtl ? -d : d) / box.maxWidth),
              ),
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

    final center = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: upper),
        if (ws.isDocked(PanelId.mixer)) ...[
          _Splitter(axis: Axis.vertical, onDrag: (d) => wn.setMixerHeight(ws.mixerHeight - d)),
          SizedBox(
            height: ws.mixerHeight,
            child: const _DockedPanel(id: PanelId.mixer),
          ),
        ],
      ],
    );

    // Row follows the shell direction, so the browser sits on the right in
    // the Persian UI.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ws.isDocked(PanelId.browser)) ...[
          SizedBox(
            width: ws.browserWidth,
            child: const _DockedPanel(id: PanelId.browser),
          ),
          _Splitter(axis: Axis.horizontal, onDrag: (d) => wn.setBrowserWidth(ws.browserWidth + (rtl ? -d : d))),
        ],
        Expanded(child: center),
      ],
    );
  }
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
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: h ? (d) => widget.onDrag(d.delta.dx) : null,
        onVerticalDragUpdate: h ? null : (d) => widget.onDrag(d.delta.dy),
        child: SizedBox(
          width: h ? Sp.x1 : null,
          height: h ? null : Sp.x1,
          child: Center(
            child: AnimatedContainer(
              duration: Motion.fast,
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
    final ws = ref.watch(workspaceProvider);
    final wn = ref.read(workspaceProvider.notifier);
    final l = L10n.of(context);
    final maximized = ws.maximized == id;
    return Mm6Panel(
      header: PanelHeader(
        number: id.number,
        title: panelTitle(l, id),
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
            onPressed: () => wn.toggleMaximize(id),
          ),
          HeaderAction(icon: Mm6Icons.close, label: l.panelClose, onPressed: () => wn.close(id)),
        ],
      ),
      child: PanelBody(id: id),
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
                hint: l.panelToggleHint(panelTitle(l, t), t.keyLabel),
                onPressed: () => ref.read(workspaceProvider.notifier).activateTab(t),
              ),
            ),
      ],
    );
  }
}

class _FloatingPanel extends ConsumerWidget {
  const _FloatingPanel({required this.id, required this.rect, required this.bounds});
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
    final l = L10n.of(context);
    final c = context.colors;
    final r = _clamp(rect);
    return Positioned.fromRect(
      rect: r,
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
                    onPanUpdate: (d) => wn.moveFloating(id, _clamp(rect.shift(d.delta))),
                    child: PanelHeader(
                      number: id.number,
                      title: panelTitle(l, id),
                      dragHandle: true,
                      actions: [
                        HeaderAction(icon: Mm6Icons.dock, label: l.panelDock, onPressed: () => wn.dock(id)),
                        HeaderAction(icon: Mm6Icons.close, label: l.panelClose, onPressed: () => wn.close(id)),
                      ],
                    ),
                  ),
                ),
                child: PanelBody(id: id),
              ),
            ),
            // Resize grip, bottom-right in screen space.
            Positioned(
              right: 0,
              bottom: 0,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeDownRight,
                child: GestureDetector(
                  onPanUpdate: (d) => wn.moveFloating(
                    id,
                    _clamp(Rect.fromLTWH(rect.left, rect.top, rect.width + d.delta.dx, rect.height + d.delta.dy)),
                  ),
                  child: SizedBox(width: 14, height: 14, child: CustomPaint(painter: _GripPainter(c.text3))),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GripPainter extends CustomPainter {
  _GripPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var i = 1; i <= 3; i++) {
      final o = i * 3.5;
      canvas.drawLine(Offset(size.width - o, size.height - 2), Offset(size.width - 2, size.height - o), p);
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.color != color;
}

/// Panel contents. Editors not built yet say so plainly (with their
/// roadmap stage) instead of showing fake content.
class PanelBody extends ConsumerWidget {
  const PanelBody({super.key, required this.id});
  final PanelId id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id == PanelId.channelRack) return const ChannelRack();
    if (id == PanelId.pianoRoll) return const PianoRoll();
    if (id == PanelId.playlist) return const Playlist();
    if (id == PanelId.mixer) return const MixerPanel();
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    Widget body = Center(
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Mm6Icon(panelIcon(id), size: 28, color: c.text3),
            const SizedBox(height: Sp.x3),
            Text(
              l.panelBuiltInStage(s.uiDigits(id.buildStage.toString())),
              textAlign: TextAlign.center,
              style: context.type.sm.copyWith(color: c.text3),
            ),
            const SizedBox(height: Sp.x2),
            KeyCap(id.keyLabel),
          ],
        ),
      ),
    );
    // Editors keep LTR even in the Persian UI (the message itself is shell
    // text, so it keeps the shell direction).
    if (isTimeEditor(id)) {
      body = LtrEditor(
        child: Directionality(textDirection: s.shellDirection, child: body),
      );
    }
    return body;
  }
}
