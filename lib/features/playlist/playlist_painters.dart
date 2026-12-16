import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../core/theme/theme.dart';
import '../../core/values.dart';
import '../../design/label_cache.dart';
import '../../design/shape_batch.dart';
import '../../engine/engine_sync.dart' show rendersAudio;
import '../../model/project.dart';
import '../workspace/spoken_names.dart';
import 'playlist_state.dart';
import 'waveform_cache.dart';

/// Height of the marker row at the bottom of the ruler.
const double markerRowHeight = 13;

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
    this.pixel = 1,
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
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final g = PlaylistGeometry(view);
    final c = colors;
    final Size(width: w, height: h) = size;
    final batch = ShapeBatch(canvas, shapes: 256, pixel: pixel)..rect(0, 0, w, h, argb(c.bg));
    final row = view.trackHeight;
    final first = math.max(0, g.rowAt(0));
    final last = g.rowAt(h);
    final alt = argb(c.surface1, 0.35);
    final spare = argb(c.surface1, 0.75);
    final line = argb(c.hairline, c.gridAlpha);
    for (var r = first; r <= last; r++) {
      final y = g.y(r);
      if (r >= rows) {
        batch.rect(0, y, w, y + row, spare);
      } else if (r.isOdd) {
        batch.rect(0, y, w, y + row, alt);
      }
      batch.horizontal(0, w, y + row - 1, line);
    }
    // Loop range.
    if (loopEnd > loopStart) {
      final x0 = g.x(loopStart);
      final x1 = g.x(loopEnd);
      if (x1 > 0 && x0 < w) {
        final edge = argb(c.accent, 0.45);
        batch
          ..rect(x0, 0, x1, h, argb(c.accent, 0.05))
          ..vertical(x0, 0, h, edge)
          ..vertical(x1 - 1, 0, h, edge);
      }
    }
    void vertical(num tick, double width, int color) {
      final x = g.x(tick);
      if (x > -width && x < w) batch.vertical(x, 0, h, color, width: width);
    }

    // Vertical lines: beats when wide enough, else bars (every n bars when
    // zoomed far out).
    final barPx = barTicks * view.pxPerTick;
    final beatPx = beatTicks * view.pxPerTick;
    final t0 = math.max(0, g.tickAt(0));
    final t1 = g.tickAt(w) + 1;
    final bar = argb(c.text3, 0.5);
    if (beatPx >= 14) {
      for (var t = (t0 ~/ beatTicks) * beatTicks; t <= t1; t += beatTicks) {
        vertical(t, 1, t % barTicks == 0 ? bar : line);
      }
    } else {
      var every = 1;
      while (barPx * every < 12) {
        every *= 2;
      }
      final span = barTicks * every;
      for (var t = (t0 ~/ span) * span; t <= t1; t += span) {
        vertical(t, 1, (t ~/ span) % 4 == 0 ? bar : line);
      }
    }
    for (final m in markers) {
      vertical(m.tick, 1, argb(c.text2, 0.22));
    }
    if (songEnd > 0) vertical(songEnd, 2, argb(c.text3));
    batch.flush();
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
      old.colors != colors ||
      old.pixel != pixel;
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
    this.pixel = 1,
    this.nameOf,
    this.onPick,
  }) : super(repaint: waves);

  final PlaylistView view;
  final List<Track> tracks;
  final List<Clip> clips;
  final List<Pattern> patterns;

  /// Channel ids in the order of the rack.
  final Values<int> channels;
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
  final double pixel;

  /// What screen readers call a clip, and what their press does.
  final String Function(Clip c)? nameOf;
  final ValueChanged<Clip>? onPick;

  @override
  SemanticsBuilderCallback? get semanticsBuilder => switch (nameOf) {
    null => null,
    final nameOf => (size) {
      final g = PlaylistGeometry(view);
      final rowOf = {for (var i = 0; i < tracks.length; i++) tracks[i].id: i};
      final out = <CustomPainterSemantics>[];
      for (final c in clips) {
        if (out.length == SpokenNames.most || g.x(c.start) >= size.width) break;
        final row = rowOf[c.trackId];
        if (row == null) continue;
        final r = g.clipRect(c, row).intersect(Offset.zero & size);
        if (r.width <= 0 || r.height <= 0) continue;
        out.add(
          CustomPainterSemantics(
            key: ValueKey(c.id),
            rect: r,
            properties: SemanticsProperties(
              label: nameOf(c),
              selected: view.selection.contains(c.id),
              textDirection: TextDirection.ltr,
              onTap: () => onPick?.call(c),
            ),
          ),
        );
      }
      return out;
    },
  };

  @override
  void paint(Canvas canvas, Size size) {
    final g = PlaylistGeometry(view);
    final rowOf = {for (var i = 0; i < tracks.length; i++) tracks[i].id: i};
    final patternById = {for (final p in patterns) p.id: p};
    final order = ChannelOrder(channels.items);
    final t0 = g.tickAtD(0);
    final t1 = g.tickAtD(size.width);
    final r0 = math.max(0, g.rowAt(0));
    final r1 = g.rowAt(size.height);
    final anySolo = tracks.any((t) => t.solo);
    final sheet = _ClipSheet(canvas, pixel);
    // Where the clips collected so far end, by row. One that lies over
    // another is drawn after it, so that it also covers its name.
    final ends = <int, int>{};
    for (final clip in clips) {
      if (clip.start > t1) break; // sorted by start
      if (clip.end < t0) continue;
      final row = rowOf[clip.trackId];
      if (row == null || row < r0 || row > r1) continue;
      final end = ends[row] ?? 0;
      if (clip.start < end) {
        sheet.flush();
        ends.clear();
      }
      ends[row] = math.max(clip.end, end);
      final track = tracks[row];
      final audible = !clip.muted && !track.mute && (!anySolo || track.solo);
      _paintClip(sheet, size, g, clip, row, track, audible ? 1.0 : 0.4, patternById, order);
    }
    sheet.flush();
    final top = ShapeBatch(canvas, shapes: 4, pixel: pixel);
    if (marquee case final m?) {
      top
        ..rect(m.left, m.top, m.right, m.bottom, argb(colors.accent, 0.12))
        ..frame(m.left, m.top, m.right, m.bottom, argb(colors.accent));
    }
    if (slice case final s?) {
      top.vertical(
        g.x(s.tick) - 0.75,
        g.y(math.min(s.row0, s.row1)),
        g.y(math.max(s.row0, s.row1) + 1),
        argb(colors.accent),
        width: 1.5,
      );
    }
    top.flush();
  }

  void _paintClip(
    _ClipSheet sheet,
    Size size,
    PlaylistGeometry g,
    Clip clip,
    int row,
    Track track,
    double a,
    Map<int, Pattern> patternById,
    ChannelOrder order,
  ) {
    final c = colors;
    final full = g.clipRect(clip, row);
    final (left, top, bottom) = (full.left, full.top + 1, full.bottom - 1);
    final right = math.max(left + 2, full.right - 1);
    final color = clipColor(c, clip, track);
    final flat = sheet.flat;
    final low = bottom - top < 28;
    final headerH = low ? bottom - top : 13.0;
    final selected = view.selection.contains(clip.id);
    sheet.body(
      RRect.fromLTRBR(left, top, right, bottom, const Radius.circular(2)),
      headerH,
      body: color.withValues(alpha: 0.2 * a + 0.04),
      header: color.withValues(alpha: 0.85 * a),
      edge: selected ? c.text1 : color.withValues(alpha: 0.55 * a),
      edgeWidth: selected ? 1.5 : 1,
    );
    // Name, kept in view when the clip start is scrolled off.
    final pattern = clip.isPattern ? patternById[clip.patternId] : null;
    final name = clip.isPattern ? (pattern?.name ?? '') : clip.name;
    final nameX = math.max(left, 0.0) + 3;
    final room = right - 3 - nameX;
    if (name.isNotEmpty && room >= _leastName) {
      final tp = labelPainter(name, labelStyle.copyWith(color: c.bg), maxWidth: room);
      sheet.names.add((tp, Offset(nameX, top + (headerH - tp.height) / 2)));
    }
    if (!low) {
      final content = Rect.fromLTRB(left, top + headerH + 2, right, bottom - 2);
      final vis = content.intersect(Offset.zero & size);
      if (vis.width > 0 && vis.height > 0) {
        if (pattern != null) {
          _paintPattern(flat, g, content, vis, clip, pattern, order, color, a);
        } else if (clip.isAudio) {
          _paintAudio(sheet, g, content, vis, clip, color, a);
        } else if (clip.isAutomation) {
          _paintAutomation(sheet, g, content, vis, clip, color, a);
        }
      }
      if (clip.isAudio) _paintFades(sheet, left, right, top + headerH, bottom, clip, a);
    }
    if (clip.isAudio && rendersAudio(rendering, clip.sampleId)) {
      flat.rect(left + 1, bottom - 2, right - 1, bottom, argb(c.accent));
    }
  }

  /// Less room than this does not show enough of a name to know it.
  static const double _leastName = 20;

  /// An automation clip's curve, sampled per pixel like the lane plays it.
  void _paintAutomation(
    _ClipSheet sheet,
    PlaylistGeometry g,
    Rect content,
    Rect vis,
    Clip clip,
    Color color,
    double a,
  ) {
    final pts = clip.points;
    if (pts.isEmpty || content.height < 3) return;
    final origin = (clip.start - clip.offset).toDouble();
    final line = sheet.line(argb(color, a), 1.5);
    final area = sheet.area(argb(color, a * 0.25))..moveTo(vis.left, content.bottom);
    for (var x = vis.left; ; x = math.min(x.floorToDouble() + 1, vis.right)) {
      final y = content.bottom - curveAt(pts, g.tickAtD(x) - origin) * content.height;
      x == vis.left ? line.moveTo(x, y) : line.lineTo(x, y);
      area.lineTo(x, y);
      if (x >= vis.right) break;
    }
    area
      ..lineTo(vis.right, content.bottom)
      ..close();
  }

  /// The pattern's notes, repeated over the clip (hard cut at the clip end
  /// and at each repeat, like the engine plays them).
  void _paintPattern(
    ShapeBatch flat,
    PlaylistGeometry g,
    Rect content,
    Rect vis,
    Clip clip,
    Pattern pattern,
    ChannelOrder order,
    Color color,
    double a,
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
    final fill = argb(color, a);
    final repeat = argb(color, a * 0.45);
    for (var k = kFrom; k <= kTo; k++) {
      final rep = base + k * len;
      if (rep > clip.start && rep < clip.end) {
        flat.vertical(g.x(rep), content.top - 2, content.bottom + 2, repeat);
      }
      final lo = math.max(clip.start, rep);
      final hi = math.min(clip.end, rep + len);
      for (var i = 0; i < preview.length; i++) {
        final s = math.max(lo, rep + preview.starts[i]);
        final e = math.min(hi, rep + preview.starts[i] + preview.lengths[i]);
        if (e <= s || e < visT0 || s > visT1) continue;
        final x = g.x(s);
        final y = content.top + preview.tops[i] * h + (laneH - noteH) / 2;
        flat.rect(x, y, math.min(math.max(x + 1, g.x(e) - 1), content.right), y + noteH, fill);
      }
    }
  }

  /// The waveform of the clip's part of the recording, shaped by gain and
  /// fades. Missing files are hatched.
  void _paintAudio(_ClipSheet sheet, PlaylistGeometry g, Rect content, Rect vis, Clip clip, Color color, double a) {
    final id = clip.sampleId;
    if (id == null) return;
    if (missing.contains(id)) {
      final hatch = sheet.line(argb(colors.record, 0.55), 1);
      final h = content.height;
      for (var x = vis.left - h; x < vis.right; x += 6) {
        // From the bottom at x up to the right, as far as it is in view.
        final from = math.max(0.0, vis.left - x);
        final to = math.min(h, vis.right - x);
        hatch
          ..moveTo(x + from, content.bottom - from)
          ..lineTo(x + to, content.bottom - to);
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
    final fill = argb(color, 0.95 * a);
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
      sheet.flat.rect(
        math.max(x.toDouble(), vis.left),
        top,
        math.min(x + 1.0, vis.right),
        math.max(bottom, top + 1),
        fill,
      );
    }
  }

  /// Fade ramps and the two fade handles at the top corners.
  void _paintFades(_ClipSheet sheet, double left, double right, double top, double bottom, Clip clip, double a) {
    final c = colors;
    final px = view.pxPerTick;
    final fi = left + clip.fadeIn * px;
    final fo = right - clip.fadeOut * px;
    if (clip.fadeIn > 0 || clip.fadeOut > 0) {
      final ramp = sheet.line(argb(c.text1, 0.55 * a), 1);
      if (clip.fadeIn > 0) {
        ramp
          ..moveTo(left, bottom)
          ..lineTo(fi, top);
      }
      if (clip.fadeOut > 0) {
        ramp
          ..moveTo(fo, top)
          ..lineTo(right, bottom);
      }
    }
    if (right - left < 24) return;
    for (final x in [math.max(fi, left + 3), math.min(fo, right - 3)]) {
      sheet.handles
        ..rect(x - 3, top, x + 3, top + 6, argb(c.bg))
        ..frame(x - 3, top, x + 3, top + 6, argb(c.text1));
    }
  }

  @override
  bool shouldRepaint(PlaylistClipsPainter old) =>
      !identical(old.view, view) ||
      !identical(old.tracks, tracks) ||
      !identical(old.clips, clips) ||
      !identical(old.patterns, patterns) ||
      old.channels != channels ||
      old.tempo != tempo ||
      old.colors != colors ||
      old.labelStyle != labelStyle ||
      !identical(old.rendering, rendering) ||
      !identical(old.missing, missing) ||
      old.marquee != marquee ||
      old.slice != slice ||
      old.pixel != pixel;
}

/// What the clips in view are made of. Their bodies are drawn at once, the
/// rest is collected to be drawn with few operations: flat shapes, then areas
/// and lines by color, then the edges, the handles and the names over them.
class _ClipSheet {
  _ClipSheet(this.canvas, double pixel)
    : _small = ShapeBatch(canvas, shapes: 64, pixel: pixel),
      flat = ShapeBatch(canvas, shapes: 1024, pixel: pixel),
      handles = ShapeBatch(canvas, shapes: 8, pixel: pixel);

  final Canvas canvas;
  final ShapeBatch flat;
  final ShapeBatch handles;
  final List<(TextPainter, Offset)> names = [];

  /// Bodies without round corners, and their edges.
  final ShapeBatch _small;
  final List<(RRect, Color, double)> _edges = [];
  final Paint _fill = Paint();
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;

  /// Below this width nobody sees round corners.
  static const double _roundFrom = 8;

  /// A clip: its box, the strip with its name at the top, and its edge.
  void body(
    RRect box,
    double headerH, {
    required Color body,
    required Color header,
    required Color edge,
    required double edgeWidth,
  }) {
    final (l, t, r, b) = (box.left, box.top, box.right, box.bottom);
    if (box.width < _roundFrom) {
      _small
        ..rect(l, t, r, b, argb(body))
        ..rect(l, t, r, t + headerH, argb(header))
        ..frame(l, t, r, b, argb(edge), width: edgeWidth);
      return;
    }
    canvas.drawRRect(box, _fill..color = body);
    canvas.drawRRect(
      t + headerH >= b
          ? box
          : RRect.fromLTRBAndCorners(l, t, r, t + headerH, topLeft: box.tlRadius, topRight: box.trRadius),
      _fill..color = header,
    );
    _edges.add((box.deflate(edgeWidth / 2), edge, edgeWidth));
  }

  final Map<int, Path> _areas = {};
  final Map<(int, double), Path> _lines = {};

  /// The filled shape of [color] to add to.
  Path area(int color) => _areas.putIfAbsent(color, Path.new);

  /// The lines of [color], [width] wide, to add to.
  Path line(int color, double width) => _lines.putIfAbsent((color, width), Path.new);

  void flush() {
    _small.flush();
    flat.flush();
    for (final e in _areas.entries) {
      canvas.drawPath(e.value, Paint()..color = Color(e.key));
    }
    for (final e in _lines.entries) {
      canvas.drawPath(
        e.value,
        Paint()
          ..color = Color(e.key.$1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = e.key.$2,
      );
    }
    _areas.clear();
    _lines.clear();
    for (final (box, color, width) in _edges) {
      canvas.drawRRect(
        box,
        _stroke
          ..color = color
          ..strokeWidth = width,
      );
    }
    _edges.clear();
    handles.flush();
    for (final (name, at) in names) {
      name.paint(canvas, at);
    }
    names.clear();
  }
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
    this.pixel = 1,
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
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final g = PlaylistGeometry(view);
    final Size(width: w, height: h) = size;
    final batch = ShapeBatch(canvas, shapes: 256, pixel: pixel)..rect(0, 0, w, h, argb(c.surface1));
    final numbersH = h - markerRowHeight;
    // Loop range band.
    if (loopEnd > loopStart) {
      final x0 = g.x(loopStart);
      final x1 = g.x(loopEnd);
      batch
        ..rect(x0, 0, x1, numbersH, argb(c.accent, 0.12))
        ..horizontal(x0, x1, 0, argb(c.accent), width: 2);
    }
    final faint = argb(c.hairline);
    batch
      ..horizontal(0, w, numbersH, faint)
      ..horizontal(0, w, h - 1, faint);
    final barPx = barTicks * view.pxPerTick;
    var every = 1;
    while (barPx * every < 36) {
      every *= 2;
    }
    final tick = argb(c.text2);
    final first = math.max(0, g.tickAt(0) ~/ barTicks);
    final last = g.tickAt(w) ~/ barTicks + 1;
    final beatPx = beatTicks * view.pxPerTick;
    final labels = <(TextPainter, Offset)>[];
    for (var b = first; b <= last; b++) {
      final x = g.x(b * barTicks);
      if (b % every == 0) {
        batch.vertical(x, numbersH - 8, numbersH, tick);
        labels.add((labelPainter(digits('${b + 1}'), numberStyle), Offset(x + 3, 2)));
      } else if (barPx >= 6) {
        batch.vertical(x, numbersH - 4, numbersH, faint);
      }
      if (beatPx >= 10) {
        for (var k = beatTicks; k < barTicks; k += beatTicks) {
          batch.vertical(x + k * view.pxPerTick, numbersH - 3, numbersH, faint);
        }
      }
    }
    // Marker flags, the later ones over the earlier ones.
    void flush() {
      batch.flush();
      for (final (tp, at) in labels) {
        tp.paint(canvas, at);
      }
      labels.clear();
    }

    final (flag, pole) = (argb(c.surface3), argb(c.accentText));
    final top = numbersH + 1;
    final bottom = top + markerRowHeight - 2;
    var end = double.negativeInfinity;
    for (final m in markers) {
      final x = batch.snap(g.x(m.tick));
      final tp = labelPainter(m.name, markerStyle);
      final right = x + tp.width + 7;
      if (right + 1 < 0 || x > w) continue;
      if (x < end) flush();
      end = math.max(end, right);
      batch
        ..rect(x, top, right, bottom, flag)
        ..vertical(x, top, bottom, pole, width: 2);
      labels.add((tp, Offset(x + 4, top + (bottom - top - tp.height) / 2)));
    }
    flush();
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
      old.markerStyle != markerStyle ||
      old.digits != digits ||
      old.pixel != pixel;
}
