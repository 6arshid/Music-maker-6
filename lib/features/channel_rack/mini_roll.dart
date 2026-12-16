import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/pressable.dart';
import '../../design/shape_batch.dart';
import '../../design/still.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import 'channel_rack.dart' show openPianoRoll;

/// Whether a channel's notes are plain steps (on the 16th grid, one step
/// long) that the step sequencer can show. Anything else — melodies,
/// long notes, off-grid timing — shows as a mini piano roll.
bool isStepLike(List<Note> notes) => notes.every((n) => n.start % stepTicks == 0 && n.length == stepTicks && !n.slide);

/// Read-only preview of a channel's piano-roll notes in the rack; a click
/// opens the piano roll for the channel.
class MiniRoll extends ConsumerWidget {
  const MiniRoll({
    super.key,
    required this.channel,
    required this.notes,
    required this.lengthTicks,
    required this.width,
    this.dim = false,
  });
  final Channel channel;
  final List<Note> notes;

  /// Length of the pattern.
  final int lengthTicks;
  final double width;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final count = ref.watch(settingsProvider).uiDigits('${notes.length}');
    return Pressable(
      label: l.spokenNotes(count),
      hint: l.rackMiniRollHint,
      onPressed: () => openPianoRoll(ref, channel.id),
      builder: (context, _, focused) => Still(
        child: Container(
          width: width,
          height: 24,
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: Radii.controlBr,
            border: Border.all(color: focused ? c.accent : c.hairline),
          ),
          child: CustomPaint(
            painter: MiniRollPainter(
              notes: notes,
              lengthTicks: lengthTicks,
              color: c.paletteAt(channel.color).withValues(alpha: dim ? 0.35 : 1),
              grid: c.hairline,
              pixel: pixelOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

class MiniRollPainter extends CustomPainter {
  MiniRollPainter({
    required this.notes,
    required this.lengthTicks,
    required this.color,
    required this.grid,
    this.pixel = 1,
  });
  final List<Note> notes;
  final int lengthTicks;
  final Color color;
  final Color grid;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    if (lengthTicks <= 0) return;
    final sx = size.width / lengthTicks;
    final batch = ShapeBatch(canvas, shapes: notes.length + 16, pixel: pixel);
    final bar = ppq * 4;
    final line = argb(grid);
    for (var t = bar; t < lengthTicks; t += bar) {
      batch.vertical(t * sx, 0, size.height, line);
    }
    if (notes.isNotEmpty) {
      var lo = notes.first.key;
      var hi = lo;
      for (final n in notes) {
        lo = math.min(lo, n.key);
        hi = math.max(hi, n.key);
      }
      if (hi - lo < 12) {
        final mid = (hi + lo) ~/ 2;
        lo = mid - 6;
        hi = mid + 6;
      }
      final rowH = (size.height - 4) / (hi - lo + 1);
      final h = math.max(1.5, rowH);
      final fill = argb(color);
      for (final n in notes) {
        final x = n.start * sx;
        final y = 2 + (hi - n.key) * rowH;
        batch.rect(x, y, x + math.max(1.5, n.length * sx - 0.5), y + h, fill);
      }
    }
    batch.flush();
  }

  @override
  bool shouldRepaint(MiniRollPainter old) =>
      !identical(old.notes, notes) ||
      old.lengthTicks != lengthTicks ||
      old.color != color ||
      old.grid != grid ||
      old.pixel != pixel;
}
