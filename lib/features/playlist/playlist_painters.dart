import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/theme/theme.dart';
import '../../engine/engine_sync.dart' show rendersAudio;
import '../../model/project.dart';
import 'playlist_state.dart';
import 'waveform_cache.dart';

/// Height of the marker row at the bottom of the ruler.
const double markerRowHeight = 13;

/// Shared cache of laid-out labels (clip names, marker names, bar
/// numbers); painters are rebuilt often, the labels rarely change.
final Map<String, TextPainter> _labels = {};

TextPainter labelPainter(String text, TextStyle style) {
  final key = '$text\u0000${style.color?.toARGB32()}\u0000${style.fontSize}\u0000${style.fontFamily}';
  final cached = _labels[key];
  if (cached != null) return cached;
  if (_labels.length > 800) {
    for (final p in _labels.values) {
      p.dispose();
    }
    _labels.clear();
  }
  return _labels[key] = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
}

/// Width of a marker flag in the ruler (hit area included).
double markerFlagWidth(String name, TextStyle style) => labelPainter(name, style).width + 8;

/// Lanes, bar and beat lines, the loop range, markers and the song end.
class PlaylistGridPainter extends CustomPainter {
  PlaylistGridPainter({
    required this.view,
    required this.rows,
    required this.barTicks,
    required this.beatTicks,
    required this.loopStart,
    required this.loopEnd,
    required this.songEnd,
    required this.markers,
    required this.colors,
  });

  final PlaylistView view;

  /// Number of tracks (rows past it are spare rows).
  final int rows;
  final int barTicks;
  final int beatTicks;
  final int loopStart;
  final int loopEnd;

  /// End of the song rounded up to a bar (0 = empty).
  final int songEnd;
  final List<Marker> markers;
  final Mm6Colors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final g = PlaylistGeometry(view);
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    final h = view.trackHeight;
    final first = math.max(0, g.rowAt(0));
    final last = g.rowAt(size.height);
    final alt = Paint()..color = c.surface1.withValues(alpha: 0.35);
    final spare = Paint()..color = c.surface1.withValues(alpha: 0.75);
    final line = Paint()..color = c.hairline;
    for (var r = first; r <= last; r++) {
      final y = g.y(r);
      if (r >= rows) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, h), spare);
      } else if (r.isOdd) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, h), alt);
      }
      canvas.drawRect(Rect.fromLTWH(0, y + h - 1, size.width, 1), line);
    }
    // Loop range.
    if (loopEnd > loopStart) {
      final x0 = g.x(loopStart);
      final x1 = g.x(loopEnd);
      if (x1 > 0 && x0 < size.width) {
        canvas.drawRect(Rect.fromLTRB(x0, 0, x1, size.height), Paint()..color = c.accent.withValues(alpha: 0.05));
        final edge = Paint()..color = c.accent.withValues(alpha: 0.45);
        canvas.drawRect(Rect.fromLTWH(x0, 0, 1, size.height), edge);
        canvas.drawRect(Rect.fromLTWH(x1 - 1, 0, 1, size.height), edge);
      }
    }
    // Vertical lines: beats when wide enough, else bars (every n bars when
    // zoomed far out).
    final barPx = barTicks * view.pxPerTick;
    final beatPx = beatTicks * view.pxPerTick;
    final t0 = math.max(0, g.tickAt(0));
    final t1 = g.tickAt(size.width) + 1;
    final barPaint = Paint()..color = c.text3.withValues(alpha: 0.5);
    final beatPaint = Paint()..color = c.hairline;
    if (beatPx >= 14) {
      for (var t = (t0 ~/ beatTicks) * beatTicks; t <= t1; t += beatTicks) {
        canvas.drawRect(
          Rect.fromLTWH(g.x(t).floorToDouble(), 0, 1, size.height),
          t % barTicks == 0 ? barPaint : beatPaint,
        );
      }
    } else {
      var every = 1;
      while (barPx * every < 12) {
        every *= 2;
      }
      final span = barTicks * every;
      for (var t = (t0 ~/ span) * span; t <= t1; t += span) {
        final strong = (t ~/ span) % 4 == 0;
        canvas.drawRect(Rect.fromLTWH(g.x(t).floorToDouble(), 0, 1, size.height), strong ? barPaint : beatPaint);
      }
    }
    // Markers.
    final markerPaint = Paint()..color = c.text2.withValues(alpha: 0.22);
    for (final m in markers) {
      final x = g.x(m.tick);
      if (x >= 0 && x <= size.width) canvas.drawRect(Rect.fromLTWH(x.floorToDouble(), 0, 1, size.height), markerPaint);
    }
    // Song end.
    if (songEnd > 0) {
      final x = g.x(songEnd);
      if (x >= 0 && x <= size.width) {
        canvas.drawRect(Rect.fromLTWH(x.floorToDouble(), 0, 2, size.height), Paint()..color = c.text3);
      }
    }
  }

  @override
  bool shouldRepaint(PlaylistGridPainter old) =>
      old.view.pxPerTick != view.pxPerTick ||
      old.view.trackHeight != view.trackHeight ||
      old.view.scrollX != view.scrollX ||
      old.view.scrollY != view.scrollY ||
      old.rows != rows ||
      old.barTicks != barTicks ||
      old.beatTicks != beatTicks ||
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd ||
      old.songEnd != songEnd ||
      !identical(old.markers, markers) ||
      old.colors != colors;
}

/// A vertical cut line drawn while the slice tool is dragged.
typedef SliceLine = ({int tick, int row0, int row1});

/// Pattern and audio clips: bodies, names, pattern previews, waveforms,
/// fades, selection, the marquee and the slice line. Only the visible
/// clips are drawn.
class PlaylistClipsPainter extends CustomPainter {
  PlaylistClipsPainter({
    required this.view,
    required this.tracks,
    required this.clips,
    required this.patterns,
    required this.channels,
    required this.tempo,
    required this.colors,
    required this.labelStyle,
    required this.waves,
    required this.rendering,
    required this.missing,
    this.marquee,
    this.slice,
  }) : super(repaint: waves);

  final PlaylistView view;
  final List<Track> tracks;
  final List<Clip> clips;
  final List<Pattern> patterns;
  final List<Channel> channels;
  final double tempo;
  final Mm6Colors colors;
  final TextStyle labelStyle;
  final WaveformCache waves;

  /// Stretched copies being rendered (`fx:…` ids).
  final Set<String> rendering;

  /// Sample ids the engine could not find.
  final List<String> missing;
  final Rect? marquee;
  final SliceLine? slice;

  @override
  void paint(Canvas canvas, Size size) {
    final g = PlaylistGeometry(view);
    final rowOf = {for (var i = 0; i < tracks.length; i++) tracks[i].id: i};
    final patternById = {for (final p in patterns) p.id: p};
    final order = [for (final ch in channels) ch.id];
    final t0 = g.tickAtD(0);
    final t1 = g.tickAtD(size.width);
    final r0 = math.max(0, g.rowAt(0));
    final r1 = g.rowAt(size.height);
    final anySolo = tracks.any((t) => t.solo);
    for (final clip in clips) {
      if (clip.start > t1) break; // sorted by start
      if (clip.end < t0) continue;
      final row = rowOf[clip.trackId];
      if (row == null || row < r0 || row > r1) continue;
      final track = tracks[row];
      final audible = !clip.muted && !track.mute && (!anySolo || track.solo);
      _paintClip(canvas, size, g, clip, row, track, audible, patternById, order);
    }
    final m = marquee;
    if (m != null) {
      canvas.drawRect(m, Paint()..color = colors.accent.withValues(alpha: 0.12));
      canvas.drawRect(
        m,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.stroke,
      );
    }
    final s = slice;
    if (s != null) {
      final x = g.x(s.tick);
      final top = g.y(math.min(s.row0, s.row1));
      final bottom = g.y(math.max(s.row0, s.row1) + 1);
      canvas.drawRect(Rect.fromLTRB(x - 0.75, top, x + 0.75, bottom), Paint()..color = colors.accent);
    }
  }

  void _paintClip(
    Canvas canvas,
    Size size,
    PlaylistGeometry g,
    Clip clip,
    int row,
    Track track,
    bool audible,
    Map<int, Pattern> patternById,
    List<int> order,
  ) {
    final c = colors;
    final full = g.clipRect(clip, row);
    final r = Rect.fromLTRB(full.left, full.top + 1, math.max(full.left + 2, full.right - 1), full.bottom - 1);
    final color = clipColor(c, clip, track);
    final a = audible ? 1.0 : 0.4;
    final selected = view.selection.contains(clip.id);
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(2));
    final screen = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(r, Paint()..color = color.withValues(alpha: 0.2 * a + 0.04));
    final headerH = r.height >= 28 ? 13.0 : r.height;
    final header = Rect.fromLTWH(r.left, r.top, r.width, headerH);
    canvas.drawRect(header, Paint()..color = color.withValues(alpha: 0.85 * a));
    // Name, kept in view when the clip start is scrolled off.
    final pattern = clip.isPattern ? patternById[clip.patternId] : null;
    final name = clip.isPattern ? (pattern?.name ?? '') : clip.name;
    if (name.isNotEmpty && r.width > 12) {
      final tp = labelPainter(name, labelStyle.copyWith(color: c.bg));
      final x = math.max(r.left, 0.0) + 3;
      if (x < r.right - 4) tp.paint(canvas, Offset(x, header.top + (headerH - tp.height) / 2));
    }
    if (headerH < r.height) {
      final content = Rect.fromLTRB(r.left, header.bottom + 2, r.right, r.bottom - 2);
      final vis = content.intersect(screen);
      if (vis.width > 0 && vis.height > 0) {
        if (pattern != null) {
          _paintPattern(canvas, g, content, vis, clip, pattern, order, color.withValues(alpha: a));
        } else if (clip.isAudio) {
          _paintAudio(canvas, g, content, vis, clip, color.withValues(alpha: 0.95 * a));
        } else if (clip.isAutomation) {
          _paintAutomation(canvas, g, content, vis, clip, color.withValues(alpha: a));
        }
      }
      if (clip.isAudio) _paintFades(canvas, r, header, clip, a);
    }
    if (clip.isAudio && rendersAudio(rendering, clip.sampleId)) {
      canvas.drawRect(Rect.fromLTRB(r.left, r.bottom - 2, r.right, r.bottom), Paint()..color = c.accent);
    }
    canvas.restore();
    if (selected) {
      canvas.drawRRect(
        rr.deflate(0.75),
        Paint()
          ..color = c.text1
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    } else {
      canvas.drawRRect(
        rr.deflate(0.5),
        Paint()
          ..color = color.withValues(alpha: 0.55 * a)
          ..style = PaintingStyle.stroke,
      );
    }
  }

  /// An automation clip's curve, sampled per pixel like the lane plays it.
  void _paintAutomation(Canvas canvas, PlaylistGeometry g, Rect content, Rect vis, Clip clip, Color color) {
    final pts = clip.points;
    if (pts.isEmpty || content.height < 3) return;
    final origin = (clip.start - clip.offset).toDouble();
    final x0 = vis.left.floorToDouble();
    final x1 = vis.right.ceilToDouble();
    final line = Path();
    final area = Path()..moveTo(x0, content.bottom);
    for (var x = x0; x <= x1; x += 1) {
      final v = curveAt(pts, g.tickAtD(x) - origin);
      final y = content.bottom - v * content.height;
      x == x0 ? line.moveTo(x, y) : line.lineTo(x, y);
      area.lineTo(x, y);
    }
    area
      ..lineTo(x1, content.bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: color.a * 0.25));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  /// The pattern's notes, repeated over the clip (hard cut at the clip end
  /// and at each repeat, like the engine plays them).
  void _paintPattern(
    Canvas canvas,
    PlaylistGeometry g,
    Rect content,
    Rect vis,
    Clip clip,
    Pattern pattern,
    List<int> order,
    Color color,
  ) {
    final len = pattern.lengthTicks;
    if (len <= 0) return;
    final preview = PatternPreview.of(pattern, order);
    final visT0 = g.tickAtD(vis.left);
    final visT1 = g.tickAtD(vis.right);
    final base = clip.start - clip.offset;
    final kFrom = math.max(0, ((math.max(visT0, clip.start.toDouble()) - base) / len).floor());
    final kTo = ((math.min(visT1, clip.end.toDouble()) - base) / len).floor();
    final h = content.height;
    final laneH = preview.height * h;
    final noteH = math.max(1.5, math.min(laneH - 1, 5.0));
    final repeat = Paint()..color = color.withValues(alpha: color.a * 0.45);
    final path = Path();
    for (var k = kFrom; k <= kTo; k++) {
      final rep = base + k * len;
      if (rep > clip.start) {
        canvas.drawRect(Rect.fromLTWH(g.x(rep).floorToDouble(), content.top - 2, 1, h + 4), repeat);
      }
      final lo = math.max(clip.start, rep);
      final hi = math.min(clip.end, rep + len);
      for (var i = 0; i < preview.length; i++) {
        final s = math.max(lo, rep + preview.starts[i]);
        final e = math.min(hi, rep + preview.starts[i] + preview.lengths[i]);
        if (e <= s || e < visT0 || s > visT1) continue;
        final x0 = g.x(s);
        final x1 = math.max(x0 + 1, g.x(e) - 1);
        final top = content.top + preview.tops[i] * h + (laneH - noteH) / 2;
        path.addRect(Rect.fromLTRB(x0, top, x1, top + noteH));
      }
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  /// The waveform of the clip's part of the recording, shaped by gain and
  /// fades. Missing files are hatched.
  void _paintAudio(Canvas canvas, PlaylistGeometry g, Rect content, Rect vis, Clip clip, Color color) {
    final id = clip.sampleId;
    if (id == null) return;
    if (missing.contains(id)) {
      final hatch = Paint()
        ..color = colors.record.withValues(alpha: 0.55)
        ..strokeWidth = 1;
      for (var x = vis.left - content.height; x < vis.right; x += 6) {
        canvas.drawLine(Offset(x, content.bottom), Offset(x + content.height, content.top), hatch);
      }
      return;
    }
    final info = waves.info(id);
    if (info == null || info.sampleRate <= 0) return;
    final sr = info.sampleRate.toDouble();
    final frames = info.frames.toDouble();
    final rate = clip.sourceRate(tempo);
    final secPerTick = 60 / tempo / ppq;
    final framesPerPx = rate * secPerTick / view.pxPerTick * sr;
    final peaks = waves.peaks(id, framesPerPx);
    if (peaks == null) return;
    final (level, data) = peaks;
    final per = waves.levelSizes[level].toDouble();
    final pairs = data.length ~/ 2;
    final mid = content.center.dy;
    final half = content.height / 2;
    final gain = math.min(4.0, math.pow(10, clip.gainDb / 20).toDouble());
    final path = Path();
    final xEnd = vis.right.ceil();
    for (var x = vis.left.floor(); x < xEnd; x++) {
      final tA = g.tickAtD(x.toDouble()) - clip.start;
      final tB = g.tickAtD(x + 1.0) - clip.start;
      if (tB <= 0 || tA >= clip.length) continue;
      final fA = (clip.sourceOffset + tA * secPerTick * rate) * sr;
      final fB = (clip.sourceOffset + tB * secPerTick * rate) * sr;
      if (fB <= 0 || fA >= frames) continue;
      final i0 = math.max(0, (fA / per).floor());
      final i1 = math.min(pairs, math.max(i0 + 1, (fB / per).ceil()));
      var lo = 0.0;
      var hi = 0.0;
      for (var i = i0; i < i1; i++) {
        lo = math.min(lo, data[2 * i]);
        hi = math.max(hi, data[2 * i + 1]);
      }
      final t = (tA + tB) / 2;
      var env = gain;
      if (clip.fadeIn > 0) env *= (t / clip.fadeIn).clamp(0.0, 1.0);
      if (clip.fadeOut > 0) env *= ((clip.length - t) / clip.fadeOut).clamp(0.0, 1.0);
      final top = mid - (hi * env).clamp(-1.0, 1.0) * half;
      final bottom = mid - (lo * env).clamp(-1.0, 1.0) * half;
      path.addRect(Rect.fromLTRB(x.toDouble(), top, x + 1.0, math.max(bottom, top + 1)));
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  /// Fade ramps and the two fade handles at the top corners.
  void _paintFades(Canvas canvas, Rect r, Rect header, Clip clip, double a) {
    final c = colors;
    final px = view.pxPerTick;
    final ramp = Paint()
      ..color = c.text1.withValues(alpha: 0.55 * a)
      ..strokeWidth = 1;
    final fi = r.left + clip.fadeIn * px;
    final fo = r.right - clip.fadeOut * px;
    if (clip.fadeIn > 0) canvas.drawLine(Offset(r.left, r.bottom), Offset(fi, header.bottom), ramp);
    if (clip.fadeOut > 0) canvas.drawLine(Offset(fo, header.bottom), Offset(r.right, r.bottom), ramp);
    if (r.width < 24) return;
    final fill = Paint()..color = c.bg;
    final edge = Paint()
      ..color = c.text1
      ..style = PaintingStyle.stroke;
    for (final x in [math.max(fi, r.left + 3), math.min(fo, r.right - 3)]) {
      final h = Rect.fromCenter(center: Offset(x, header.bottom + 3), width: 6, height: 6);
      canvas.drawRect(h, fill);
      canvas.drawRect(h.deflate(0.5), edge);
    }
  }

  @override
  bool shouldRepaint(PlaylistClipsPainter old) =>
      !identical(old.view, view) ||
      !identical(old.tracks, tracks) ||
      !identical(old.clips, clips) ||
      !identical(old.patterns, patterns) ||
      !identical(old.channels, channels) ||
      old.tempo != tempo ||
      old.colors != colors ||
      old.labelStyle != labelStyle ||
      !identical(old.rendering, rendering) ||
      !identical(old.missing, missing) ||
      old.marquee != marquee ||
      old.slice != slice;
}

/// Bar numbers, the loop range and marker flags.
class PlaylistRulerPainter extends CustomPainter {
  PlaylistRulerPainter({
    required this.view,
    required this.barTicks,
    required this.beatTicks,
    required this.loopStart,
    required this.loopEnd,
    required this.markers,
    required this.colors,
    required this.numberStyle,
    required this.markerStyle,
    required this.digits,
  });

  final PlaylistView view;
  final int barTicks;
  final int beatTicks;
  final int loopStart;
  final int loopEnd;
  final List<Marker> markers;
  final Mm6Colors colors;
  final TextStyle numberStyle;
  final TextStyle markerStyle;
  final String Function(String) digits;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final g = PlaylistGeometry(view);
    canvas.drawRect(Offset.zero & size, Paint()..color = c.surface1);
    final numbersH = size.height - markerRowHeight;
    // Loop range band.
    if (loopEnd > loopStart) {
      final x0 = g.x(loopStart);
      final x1 = g.x(loopEnd);
      canvas.drawRect(Rect.fromLTRB(x0, 0, x1, numbersH), Paint()..color = c.accent.withValues(alpha: 0.12));
      canvas.drawRect(Rect.fromLTRB(x0, 0, x1, 2), Paint()..color = c.accent);
    }
    canvas.drawRect(Rect.fromLTWH(0, numbersH, size.width, 1), Paint()..color = c.hairline);
    canvas.drawRect(Rect.fromLTWH(0, size.height - 1, size.width, 1), Paint()..color = c.hairline);
    final barPx = barTicks * view.pxPerTick;
    var every = 1;
    while (barPx * every < 36) {
      every *= 2;
    }
    final tick = Paint()..color = c.text2;
    final faint = Paint()..color = c.hairline;
    final first = math.max(0, g.tickAt(0) ~/ barTicks);
    final last = g.tickAt(size.width) ~/ barTicks + 1;
    final beatPx = beatTicks * view.pxPerTick;
    for (var b = first; b <= last; b++) {
      final x = g.x(b * barTicks).floorToDouble();
      if (b % every == 0) {
        canvas.drawRect(Rect.fromLTWH(x, numbersH - 8, 1, 8), tick);
        final tp = labelPainter(digits('${b + 1}'), numberStyle);
        tp.paint(canvas, Offset(x + 3, 2));
      } else if (barPx >= 6) {
        canvas.drawRect(Rect.fromLTWH(x, numbersH - 4, 1, 4), faint);
      }
      if (beatPx >= 10) {
        for (var k = beatTicks; k < barTicks; k += beatTicks) {
          canvas.drawRect(Rect.fromLTWH((x + k * view.pxPerTick).floorToDouble(), numbersH - 3, 1, 3), faint);
        }
      }
    }
    // Marker flags.
    final flag = Paint()..color = c.surface3;
    final pole = Paint()..color = c.accentText;
    for (final m in markers) {
      final x = g.x(m.tick).floorToDouble();
      final tp = labelPainter(m.name, markerStyle);
      if (x + tp.width + 8 < 0 || x > size.width) continue;
      canvas.drawRect(Rect.fromLTWH(x, numbersH + 1, tp.width + 7, markerRowHeight - 2), flag);
      canvas.drawRect(Rect.fromLTWH(x, numbersH + 1, 2, markerRowHeight - 2), pole);
      tp.paint(canvas, Offset(x + 4, numbersH + 1 + (markerRowHeight - 2 - tp.height) / 2));
    }
  }

  @override
  bool shouldRepaint(PlaylistRulerPainter old) =>
      old.view.pxPerTick != view.pxPerTick ||
      old.view.scrollX != view.scrollX ||
      old.barTicks != barTicks ||
      old.beatTicks != beatTicks ||
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd ||
      !identical(old.markers, markers) ||
      old.colors != colors ||
      old.numberStyle != numberStyle ||
      old.markerStyle != markerStyle;
}

/// The play position line.
class PlayheadPainter extends CustomPainter {
  PlayheadPainter(this.x, this.color);
  final double x;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (x < -2 || x > size.width + 2) return;
    canvas.drawRect(Rect.fromLTWH(x.floorToDouble(), 0, 1.5, size.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(PlayheadPainter old) => old.x != x || old.color != color;
}
