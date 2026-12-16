import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../design/still.dart';
import '../../l10n/app_localizations.dart';
import '../automation/automation_state.dart' show midiLearnProvider;
import 'panel_focus.dart';
import 'windows_state.dart';

/// Where a window is, for the editor in it to pass on to [WindowFrame].
@immutable
class WindowPlace {
  const WindowPlace(this.window, {required this.bounds, required this.front});

  final OpenWindow window;

  /// The workspace.
  final Size bounds;

  /// No other window is above it.
  final bool front;
}

/// A movable, resizable window over the panels. A click anywhere in it
/// brings it to the front; Esc closes it.
class WindowFrame extends ConsumerWidget {
  const WindowFrame({
    super.key,
    required this.place,
    required this.min,
    required this.label,
    required this.header,
    required this.child,
    this.onUsed,
  });

  final WindowPlace place;

  /// The window gets no smaller than this, unless the workspace is.
  final Size min;

  /// Its name for screen readers.
  final String label;

  /// The title row, between the grip and the close button.
  final List<Widget> header;
  final Widget child;

  /// A click somewhere in the window.
  final VoidCallback? onUsed;

  Rect _clamp(Rect r) {
    final Size(width: roomW, height: roomH) = place.bounds;
    final w = math.min(math.max(r.width, min.width), roomW);
    final h = math.min(math.max(r.height, min.height), roomH);
    final left = r.left.clamp(0.0, roomW - w).toDouble();
    final top = r.top.clamp(0.0, roomH - h).toDouble();
    return Rect.fromLTWH(left, top, w, h);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final id = place.window.id;
    final wn = ref.read(windowsProvider.notifier);

    KeyEventResult onKey(FocusNode _, KeyEvent e) {
      if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      if (ref.read(midiLearnProvider) != null) return KeyEventResult.ignored;
      wn.close(id);
      return KeyEventResult.handled;
    }

    return Positioned.fromRect(
      rect: _clamp(place.window.rect),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: onKey,
        child: PanelFocus(
          id: null,
          label: label,
          child: Listener(
            onPointerDown: (_) {
              wn.front(id);
              onUsed?.call();
            },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: Radii.panelBr,
                // Hairline rings instead of a drop shadow.
                border: Border.all(color: c.bg, width: 2),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: c.surface1,
                        borderRadius: Radii.panelBr,
                        border: Border.all(color: place.front ? c.accent : c.hairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Still(
                            child: MouseRegion(
                              cursor: SystemMouseCursors.move,
                              child: GestureDetector(
                                excludeFromSemantics: true,
                                onPanUpdate: (d) => wn.reshape(id, (r) => _clamp(r.shift(d.delta))),
                                child: Container(
                                  height: 30,
                                  padding: const EdgeInsetsDirectional.only(start: Sp.x2, end: Sp.x1),
                                  decoration: BoxDecoration(
                                    color: c.surface2,
                                    border: Border(bottom: BorderSide(color: c.hairline)),
                                  ),
                                  child: Row(
                                    children: [
                                      Mm6Icon(Mm6Icons.grip, size: 14, color: c.text3),
                                      const SizedBox(width: Sp.x1),
                                      ...header,
                                      const SizedBox(width: Sp.x1),
                                      Mm6Button(
                                        icon: Mm6Icons.close,
                                        iconSize: 13,
                                        hint: l.windowCloseHint,
                                        semanticLabel: l.windowClose,
                                        height: 22,
                                        minWidth: 22,
                                        onPressed: () => wn.close(id),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: Still(child: child)),
                        ],
                      ),
                    ),
                  ),
                  ResizeGrip(
                    onDrag: (d) =>
                        wn.reshape(id, (r) => _clamp(Rect.fromLTWH(r.left, r.top, r.width + d.dx, r.height + d.dy))),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a window and, quieter, what it belongs to. It takes the free
/// room of the title row, so the controls after it sit at the end.
class WindowTitle extends StatelessWidget {
  const WindowTitle(this.name, {super.key, this.detail, this.dim = false});

  final String name;
  final String? detail;

  /// What the window edits is switched off.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    Widget part(String text, TextStyle style) => Flexible(
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    );
    return Expanded(
      // The window around it is called by it.
      child: ExcludeSemantics(
        child: Row(
          children: [
            part(name, t.sm.copyWith(color: dim ? c.text3 : c.text1, fontWeight: FontWeight.w600)),
            if (detail case final d?) ...[const SizedBox(width: Sp.x2), part(d, t.xs.copyWith(color: c.text3))],
          ],
        ),
      ),
    );
  }
}

/// The content of a window that is made for a [width]: it scrolls when it
/// does not fit.
class WindowScroll extends StatelessWidget {
  const WindowScroll({super.key, required this.width, this.padding, required this.child});

  final double width;
  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: math.max(box.maxWidth, width),
        height: box.maxHeight,
        child: SingleChildScrollView(
          padding: padding,
          child: Still(child: child),
        ),
      ),
    ),
  );
}

/// The corner of a window that resizes it: bottom right, whatever the
/// direction of the text.
class ResizeGrip extends StatelessWidget {
  const ResizeGrip({super.key, required this.onDrag});

  final ValueChanged<Offset> onDrag;

  @override
  Widget build(BuildContext context) => Positioned(
    right: 0,
    bottom: 0,
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeDownRight,
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => onDrag(d.delta),
        child: CustomPaint(size: const Size(14, 14), painter: _GripPainter(context.colors.text3)),
      ),
    ),
  );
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
