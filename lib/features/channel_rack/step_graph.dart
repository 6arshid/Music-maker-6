import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../design/label_cache.dart';
import '../../design/shape_batch.dart';
import '../../design/still.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import 'channel_rack.dart';
import 'rack_state.dart';

/// Per-step value editor under the rack: velocity, pan or pitch of the
/// target channel's steps. Drag across the bars to draw values.
class StepGraph extends ConsumerStatefulWidget {
  const StepGraph({
    super.key,
    required this.lane,
    required this.channel,
    required this.notes,
    required this.steps,
    required this.cellWidth,
  });

  final StepLane lane;
  final Channel channel;
  final List<Note> notes;
  final int steps;
  final double cellWidth;

  static const double height = 96;

  @override
  ConsumerState<StepGraph> createState() => _StepGraphState();
}

class _StepGraphState extends ConsumerState<StepGraph> {
  int _stroke = 0;
  bool _drawing = false;

  /// Maps a y position to the lane's value range.
  double _valueAt(double y) {
    final t = (1 - (y - 6) / (StepGraph.height - 12)).clamp(0.0, 1.0);
    return switch (widget.lane) {
      StepLane.velocity => t,
      StepLane.pan => t * 2 - 1,
      StepLane.pitch => (t * 48 - 24).roundToDouble(),
    };
  }

  void _apply(Offset p) {
    final step = (p.dx / widget.cellWidth).floor();
    if (step < 0 || step >= widget.steps) return;
    ref
        .read(projectProvider.notifier)
        .setStepValue(widget.channel.id, step, widget.lane, _valueAt(p.dy), mergeKey: 'graph:$_stroke');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final laneName = switch (widget.lane) {
      StepLane.velocity => l.graphVelocity,
      StepLane.pan => l.graphPan,
      StepLane.pitch => l.graphPitch,
    };
    return SizedBox(
      height: StepGraph.height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
        child: Row(
          children: [
            SizedBox(
              width: RackGeometry.headerWidth,
              child: Padding(
                padding: const EdgeInsets.only(right: Sp.x2, top: Sp.x2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.isPersian ? laneName : laneName.toUpperCase(),
                            style: t.label.copyWith(color: c.accentText, fontSize: 11),
                          ),
                        ),
                        Mm6Button(
                          icon: Mm6Icons.close,
                          iconSize: 12,
                          minWidth: 22,
                          height: 22,
                          semanticLabel: l.panelClose,
                          onPressed: () => ref.read(rackViewProvider.notifier).showGraph(null),
                        ),
                      ],
                    ),
                    const SizedBox(height: Sp.x1),
                    Text(
                      widget.channel.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.sm.copyWith(color: c.text1),
                    ),
                    const SizedBox(height: Sp.x1),
                    Text(
                      l.graphHint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.xs.copyWith(color: c.text3),
                    ),
                  ],
                ),
              ),
            ),
            Listener(
              onPointerDown: (e) {
                if (e.buttons != kPrimaryButton) return;
                _stroke++;
                _drawing = true;
                _apply(e.localPosition);
              },
              onPointerMove: (e) {
                if (_drawing) _apply(e.localPosition);
              },
              onPointerUp: (_) {
                _drawing = false;
                ref.read(projectProvider.notifier).seal();
              },
              onPointerCancel: (_) => _drawing = false,
              child: MouseRegion(
                cursor: SystemMouseCursors.precise,
                child: Semantics(
                  label: '$laneName — ${widget.channel.name}',
                  child: Still(
                    child: CustomPaint(
                      size: Size(widget.cellWidth * widget.steps, StepGraph.height),
                      painter: StepGraphPainter(
                        lane: widget.lane,
                        notes: widget.notes,
                        steps: widget.steps,
                        cellWidth: widget.cellWidth,
                        bar: c.paletteAt(widget.channel.color),
                        grid: c.surface2,
                        gridAlt: c.surface3,
                        zero: c.text3,
                        label: c.text3,
                        labelStyle: t.mono(9),
                        digits: s.uiDigits,
                        pixel: pixelOf(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StepGraphPainter extends CustomPainter {
  StepGraphPainter({
    required this.lane,
    required this.notes,
    required this.steps,
    required this.cellWidth,
    required this.bar,
    required this.grid,
    required this.gridAlt,
    required this.zero,
    required this.label,
    required this.labelStyle,
    required this.digits,
    this.pixel = 1,
  });

  final StepLane lane;
  final List<Note> notes;
  final int steps;
  final double cellWidth;
  final Color bar;
  final Color grid;
  final Color gridAlt;
  final Color zero;
  final Color label;
  final TextStyle labelStyle;
  final String Function(String) digits;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 6.0;
    final h = size.height - pad * 2;
    final batch = ShapeBatch(canvas, shapes: steps * 3, pixel: pixel);
    for (var s = 0; s < steps; s += 4) {
      batch.rect(s * cellWidth, pad, (s + 4) * cellWidth, pad + h, argb((s ~/ 4).isEven ? grid : gridAlt));
    }
    final bipolar = lane != StepLane.velocity;
    final mid = pad + h / 2;
    if (bipolar) batch.horizontal(0, size.width, mid, argb(zero, 0.5));
    final fill = argb(bar);
    final labels = <(TextPainter, Offset)>[];
    for (final n in notes) {
      if (n.start % stepTicks != 0) continue;
      final s = n.start ~/ stepTicks;
      if (s >= steps) continue;
      final x = s * cellWidth + cellWidth * 0.2;
      final w = cellWidth * 0.6;
      final double v = switch (lane) {
        StepLane.velocity => n.velocity,
        StepLane.pan => n.pan,
        StepLane.pitch => (n.key - defaultStepKey) / 24,
      };
      if (bipolar) {
        final y = mid - v * h / 2;
        batch.rect(x - 0.5, (v >= 0 ? y : mid) - 0.5, x + w + 0.5, (v >= 0 ? mid : y) + 0.5, fill);
        batch.rect(x - 1, y - 1, x + w + 1, y + 1, fill);
      } else {
        batch.rect(x, pad + h * (1 - v), x + w, pad + h, fill);
      }
      if (lane == StepLane.pitch && n.key != defaultStepKey && cellWidth >= 18) {
        final d = n.key - defaultStepKey;
        final tp = labelPainter(digits('${d > 0 ? '+' : ''}$d'), labelStyle.copyWith(color: label));
        labels.add((
          tp,
          Offset(s * cellWidth + (cellWidth - tp.width) / 2, d > 0 ? size.height - pad - tp.height : pad),
        ));
      }
    }
    batch.flush();
    for (final (tp, at) in labels) {
      tp.paint(canvas, at);
    }
  }

  @override
  bool shouldRepaint(StepGraphPainter old) =>
      !identical(old.notes, notes) ||
      old.lane != lane ||
      old.steps != steps ||
      old.cellWidth != cellWidth ||
      old.bar != bar ||
      old.grid != grid ||
      old.pixel != pixel;
}
