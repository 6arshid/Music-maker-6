import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/label_cache.dart';
import '../../design/ltr_editor.dart';
import '../../l10n/app_localizations.dart';
import '../../model/comping.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/import/samples.dart' show secondsOf;
import '../piano_roll/note_tools.dart';
import '../transport/transport_state.dart';
import 'playlist_state.dart';
import 'waveform_cache.dart';

/// Take lanes of one track: every recording over it is a lane, and the
/// comp row on top shows what is heard. Dragging across a lane makes that
/// take heard there (swipe comping); a click picks it for the part under
/// the mouse.
Future<void> showCompDialog(BuildContext context, int trackId) =>
    showMm6Dialog<void>(context, (_) => CompDialog(trackId: trackId));

class CompDialog extends ConsumerStatefulWidget {
  const CompDialog({super.key, required this.trackId});

  final int trackId;

  static const laneHeight = 44.0;
  static const nameWidth = 120.0;

  @override
  ConsumerState<CompDialog> createState() => _CompDialogState();
}

class _CompDialogState extends ConsumerState<CompDialog> {
  int? _dragLane;
  double _dragFrom = 0;
  double _dragTo = 0;
  int _gesture = 0;

  double get _tempo => ref.read(transportProvider).tempo;

  /// The time the lanes show: every clip of the track, plus a little air.
  (int, int) _range(List<Take> takes) {
    var a = 1 << 40, b = 0;
    for (final t in takes) {
      for (final c in t.clips) {
        a = math.min(a, c.start);
        b = math.max(b, c.end);
      }
    }
    final bar = ref.read(transportProvider).ticksPerBar;
    return (snapFloor(a, bar), math.max(snapCeil(b, bar), snapFloor(a, bar) + bar));
  }

  int _grid() {
    final ts = ref.read(transportProvider);
    final v = ref.read(playlistProvider);
    return v.snap == SnapMode.none ? 1 : math.max(1, playlistGrid(v.snap, ts));
  }

  void _apply(Take take, int from, int to) {
    ref
        .read(projectProvider.notifier)
        .compTake(
          widget.trackId,
          take.key,
          from,
          to,
          tempo: _tempo,
          secondsOfSample: secondsOf,
          mergeKey: 'comp:$_gesture',
        );
  }

  /// The comp's parts: where what is heard changes.
  List<int> _edges(Project p, int a, int b) {
    final out = <int>{a, b};
    for (final c in p.arrangement.clips) {
      if (c.trackId != widget.trackId || !c.isAudio || c.muted) continue;
      if (c.start > a && c.start < b) out.add(c.start);
      if (c.end > a && c.end < b) out.add(c.end);
    }
    return out.toList()..sort();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final p = ref.watch(projectProvider);
    final ts = ref.watch(transportProvider);
    final track = p.arrangement.trackById(widget.trackId);
    final takes = takesOf(p, widget.trackId, tempo: ts.tempo);
    final waves = ref.watch(waveformCacheProvider);
    return Mm6Dialog(
      title: l.compTitle(track?.name ?? ''),
      closeLabel: l.settingsClose,
      width: 900,
      top: Padding(
        padding: const EdgeInsets.only(bottom: Sp.x2),
        child: Text(takes.isEmpty ? l.compNone : l.compIntro, style: t.sm.copyWith(color: c.text2)),
      ),
      bottom: takes.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: Sp.x3),
              child: Row(
                children: [
                  Mm6Button(
                    label: ts.playing ? l.compStop : l.compPlay,
                    selected: ts.playing,
                    onPressed: () {
                      final tn = ref.read(transportProvider.notifier);
                      if (ts.playing) {
                        tn.stop();
                      } else {
                        tn.setSongMode(true);
                        tn.locateSong(_range(takes).$1);
                        tn.togglePlay();
                      }
                    },
                  ),
                ],
              ),
            ),
      child: takes.isEmpty
          ? const SizedBox(height: 80)
          : LtrEditor(
              child: LayoutBuilder(
                builder: (context, box) {
                  final (a, b) = _range(takes);
                  final width = box.maxWidth - CompDialog.nameWidth;
                  double xOf(num tick) => (tick - a) / (b - a) * width;
                  int tickOf(double x) => (a + x.clamp(0, width) / width * (b - a)).round();
                  final rows = takes.length + 1;
                  return SizedBox(
                    height: rows * CompDialog.laneHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: CompDialog.nameWidth,
                          child: Column(
                            children: [
                              for (final name in [l.compResult, for (final k in takes) k.name])
                                Container(
                                  height: CompDialog.laneHeight,
                                  alignment: AlignmentDirectional.centerStart,
                                  padding: const EdgeInsetsDirectional.only(end: Sp.x2),
                                  decoration: BoxDecoration(
                                    border: Border(bottom: BorderSide(color: c.hairline)),
                                  ),
                                  child: Text(
                                    name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.xs.copyWith(color: c.text2),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Listener(
                            onPointerDown: (e) {
                              if (e.buttons & kPrimaryMouseButton == 0) return;
                              final lane = (e.localPosition.dy / CompDialog.laneHeight).floor() - 1;
                              if (lane < 0 || lane >= takes.length) return;
                              _gesture++;
                              setState(() {
                                _dragLane = lane;
                                _dragFrom = _dragTo = e.localPosition.dx;
                              });
                            },
                            onPointerMove: (e) {
                              if (_dragLane == null) return;
                              setState(() => _dragTo = e.localPosition.dx);
                            },
                            onPointerUp: (e) {
                              final lane = _dragLane;
                              if (lane == null) return;
                              setState(() => _dragLane = null);
                              final take = takes[lane];
                              final grid = _grid();
                              if ((_dragTo - _dragFrom).abs() < 4) {
                                // A click: the comp part under the mouse.
                                final at = tickOf(_dragFrom);
                                final edges = _edges(p, a, b);
                                var lo = a, hi = b;
                                for (final e in edges) {
                                  if (e <= at) lo = e;
                                  if (e > at) {
                                    hi = e;
                                    break;
                                  }
                                }
                                _apply(take, lo, hi);
                              } else {
                                final x0 = math.min(_dragFrom, _dragTo), x1 = math.max(_dragFrom, _dragTo);
                                _apply(take, snapRound(tickOf(x0), grid), snapRound(tickOf(x1), grid));
                              }
                              ref.read(projectProvider.notifier).seal();
                            },
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _CompPainter(
                                takes: takes,
                                colors: c,
                                xOf: xOf,
                                waves: waves,
                                tempo: ts.tempo,
                                labelStyle: t.xs.copyWith(fontSize: 10, color: c.text1),
                                drag: _dragLane == null
                                    ? null
                                    : (
                                        lane: _dragLane!,
                                        from: math.min(_dragFrom, _dragTo),
                                        to: math.max(_dragFrom, _dragTo),
                                      ),
                                barTicks: ts.ticksPerBar,
                                start: a,
                                end: b,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _CompPainter extends CustomPainter {
  _CompPainter({
    required this.takes,
    required this.colors,
    required this.xOf,
    required this.waves,
    required this.tempo,
    required this.labelStyle,
    required this.drag,
    required this.barTicks,
    required this.start,
    required this.end,
  }) : super(repaint: waves);

  final List<Take> takes;
  final Mm6Colors colors;
  final double Function(num tick) xOf;
  final WaveformCache waves;
  final double tempo;
  final TextStyle labelStyle;
  final ({int lane, double from, double to})? drag;
  final int barTicks;
  final int start;
  final int end;

  static const h = CompDialog.laneHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final line = Paint()
      ..color = c.hairline
      ..strokeWidth = 1;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.surface1);
    for (var bar = start; bar <= end; bar += barTicks) {
      final x = xOf(bar);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var i = 1; i <= takes.length + 1; i++) {
      canvas.drawLine(Offset(0, i * h - 0.5), Offset(size.width, i * h - 0.5), line);
    }
    final heard = Paint()..color = c.accent.withValues(alpha: 0.85);
    final muted = Paint()..color = c.surface3;
    final wave = Paint()..color = c.text1.withValues(alpha: 0.75);
    final waveDim = Paint()..color = c.text3;
    for (var i = 0; i < takes.length; i++) {
      final top = (i + 1) * h + 3;
      final bottom = top + h - 7;
      for (final clip in takes[i].clips) {
        final r = Rect.fromLTRB(xOf(clip.start), top, xOf(clip.end), bottom);
        canvas.drawRect(r, clip.muted ? muted : Paint()..color = c.accent.withValues(alpha: 0.22));
        _wave(canvas, clip, r, clip.muted ? waveDim : wave);
        if (!clip.muted) {
          // The comp row: which take plays here.
          canvas.drawRect(Rect.fromLTRB(r.left, 4, r.right, h - 4), heard);
          final tp = labelPainter('${i + 1}', labelStyle.copyWith(color: c.onAccent), maxWidth: math.max(0, r.width - 4));
          if (r.width > 12) tp.paint(canvas, Offset(r.left + 4, (h - tp.height) / 2));
        }
      }
    }
    final d = drag;
    if (d != null) {
      final top = (d.lane + 1) * h;
      canvas.drawRect(
        Rect.fromLTRB(d.from, top, math.max(d.to, d.from + 2), top + h),
        Paint()..color = c.accent.withValues(alpha: 0.25),
      );
    }
  }

  void _wave(Canvas canvas, Clip clip, Rect r, Paint paint) {
    final id = clip.sampleId;
    if (id == null || r.width < 2) return;
    final info = waves.info(id);
    if (info == null) return;
    final seconds = clip.sourceSeconds(clip.length, tempo);
    final framesPerPixel = seconds * info.sampleRate / r.width;
    final got = waves.peaks(id, math.max(1, framesPerPixel));
    if (got == null) return;
    final (level, pairs) = got;
    final per = waves.levelSizes[level];
    final mid = r.center.dy;
    final half = r.height / 2 - 2;
    final gain = math.pow(10, clip.gainDb / 20).toDouble();
    for (var x = 0; x < r.width; x++) {
      final t0 = clip.sourceOffset + seconds * x / r.width;
      final t1 = clip.sourceOffset + seconds * (x + 1) / r.width;
      final b0 = (t0 * info.sampleRate / per).floor();
      final b1 = math.max(b0 + 1, (t1 * info.sampleRate / per).ceil());
      var lo = 0.0, hi = 0.0;
      for (var b = b0; b < b1 && b * 2 + 1 < pairs.length; b++) {
        if (b < 0) continue;
        lo = math.min(lo, pairs[b * 2]);
        hi = math.max(hi, pairs[b * 2 + 1]);
      }
      if (hi - lo <= 0) continue;
      canvas.drawRect(
        Rect.fromLTRB(r.left + x, mid - (hi * gain).clamp(0, 1) * half, r.left + x + 1, mid - (lo * gain).clamp(-1, 0) * half + 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CompPainter old) =>
      !identical(old.takes, takes) || old.drag != drag || old.colors != colors || old.start != start || old.end != end;
}
