import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../model/project.dart';
import 'channel_rack.dart' show openPianoRoll;

/// Whether a channel's notes are plain steps (on the 16th grid, one step
/// long) that the step sequencer can show. Anything else — melodies,
/// long notes, off-grid timing — shows as a mini piano roll.
bool isStepLike(List<Note> notes) => notes.every((n) => n.start % stepTicks == 0 && n.length == stepTicks && !n.slide);

/// Read-only preview of a channel's piano-roll notes in the rack; a click
/// opens the piano roll for the channel.
class MiniRoll extends ConsumerWidget {
  const MiniRoll({super.key, required this.channel, required this.pattern, required this.width, this.dim = false});
  final Channel channel;
  final Pattern pattern;
  final double width;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openPianoRoll(ref, channel.id),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          width: width,
          height: 24,
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: Radii.controlBr,
            border: Border.all(color: c.hairline),
          ),
          child: CustomPaint(
            painter: MiniRollPainter(
              notes: pattern.notesOf(channel.id),
              lengthTicks: pattern.lengthTicks,
              color: c.paletteAt(channel.color).withValues(alpha: dim ? 0.35 : 1),
              grid: c.hairline,
            ),
          ),
        ),
      ),
    );
  }
}

class MiniRollPainter extends CustomPainter {
  MiniRollPainter({required this.notes, required this.lengthTicks, required this.color, required this.grid});
  final List<Note> notes;
  final int lengthTicks;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (lengthTicks <= 0) return;
    final sx = size.width / lengthTicks;
    final bar = ppq * 4;
    for (var t = bar; t < lengthTicks; t += bar) {
      canvas.drawRect(Rect.fromLTWH(t * sx, 0, 1, size.height), Paint()..color = grid);
    }
    if (notes.isEmpty) return;
    var lo = notes.map((n) => n.key).reduce(math.min);
    var hi = notes.map((n) => n.key).reduce(math.max);
    if (hi - lo < 12) {
      final mid = (hi + lo) ~/ 2;
      lo = mid - 6;
      hi = mid + 6;
    }
    final rowH = (size.height - 4) / (hi - lo + 1);
    final p = Paint()..color = color;
    for (final n in notes) {
      final y = 2 + (hi - n.key) * rowH;
      canvas.drawRect(Rect.fromLTWH(n.start * sx, y, math.max(1.5, n.length * sx - 0.5), math.max(1.5, rowH)), p);
    }
  }

  @override
  bool shouldRepaint(MiniRollPainter old) =>
      !identical(old.notes, notes) || old.lengthTicks != lengthTicks || old.color != color;
}
