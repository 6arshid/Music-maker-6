import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show MenuAnchor, MenuController;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/units.dart';
import '../../design/buttons.dart' show Mm6Button, isShiftHeld;
import '../../design/dropdown.dart';
import '../../design/icon.dart';
import '../../design/ltr_editor.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../transport/transport_state.dart';

/// The automation editor window: which clip, and where (null = not
/// placed yet: centred in the workspace when first shown).
@immutable
class AutoEditorWindow {
  const AutoEditorWindow({required this.clipId, this.rect});
  final int clipId;
  final Rect? rect;
}

final automationEditorProvider = NotifierProvider<AutomationEditorNotifier, AutoEditorWindow?>(
  AutomationEditorNotifier.new,
);

class AutomationEditorNotifier extends Notifier<AutoEditorWindow?> {
  int _generation = 0;

  @override
  AutoEditorWindow? build() {
    // Closes when its clip goes (deleted, undone) or another project opens.
    ref.listen<Project>(projectProvider, (_, p) {
      final w = state;
      final g = ref.read(projectProvider.notifier).generation;
      if (g != _generation) {
        _generation = g;
        if (w != null) state = null;
        return;
      }
      if (w != null && p.arrangement.clipById(w.clipId)?.isAutomation != true) state = null;
    });
    return null;
  }

  void open(int clipId) => state = AutoEditorWindow(clipId: clipId, rect: state?.rect);

  void close() => state = null;

  /// Changes the window's rectangle from its current one (drags build on
  /// the last move even within one frame).
  void reshape(Rect Function(Rect current) f, Rect current) {
    final w = state;
    if (w != null) state = AutoEditorWindow(clipId: w.clipId, rect: f(w.rect ?? current));
  }
}

/// The automation editor over the workspace.
class AutomationEditorFrame extends ConsumerWidget {
  const AutomationEditorFrame({super.key, required this.window, required this.bounds});

  final AutoEditorWindow window;
  final Size bounds;

  static const minSize = Size(360, 200);

  Rect _defaultRect() {
    final w = math.min(760.0, bounds.width - 16);
    final h = math.min(320.0, bounds.height - 16);
    return Rect.fromLTWH((bounds.width - w) / 2, (bounds.height - h) / 4, w, h);
  }

  Rect _clamp(Rect r) {
    final w = r.width.clamp(math.min(minSize.width, bounds.width), math.max(minSize.width, bounds.width)).toDouble();
    final h = r.height
        .clamp(math.min(minSize.height, bounds.height), math.max(minSize.height, bounds.height))
        .toDouble();
    final fw = math.min(w, bounds.width), fh = math.min(h, bounds.height);
    final left = r.left.clamp(0.0, math.max(0.0, bounds.width - fw)).toDouble();
    final top = r.top.clamp(0.0, math.max(0.0, bounds.height - fh)).toDouble();
    return Rect.fromLTWH(left, top, fw, fh);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = window.clipId;
    final clip = ref.watch(projectProvider.select((p) => p.arrangement.clipById(id)));
    final wn = ref.read(automationEditorProvider.notifier);
    if (clip == null || !clip.isAutomation) return const SizedBox.shrink();
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final r = _clamp(window.rect ?? _defaultRect());
    final title = l.autoEditorTitle(s.uiDigits(clip.name));

    final header = MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        onPanUpdate: (d) => wn.reshape((x) => _clamp(x.shift(d.delta)), r),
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
              const SizedBox(width: Sp.x2),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.sm.copyWith(color: c.text1, fontWeight: FontWeight.w600),
                ),
              ),
              const Spacer(),
              Mm6Button(
                icon: Mm6Icons.close,
                iconSize: 13,
                hint: l.fxClose,
                semanticLabel: l.fxClose,
                height: 22,
                minWidth: 22,
                onPressed: wn.close,
              ),
            ],
          ),
        ),
      ),
    );

    return Positioned.fromRect(
      rect: r,
      child: Semantics(
        container: true,
        label: title,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: Radii.panelBr,
            border: Border.all(color: c.bg, width: 2),
          ),
          child: Container(
            clipBehavior: ui.Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.surface1,
              borderRadius: Radii.panelBr,
              border: Border.all(color: c.accent),
            ),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    Expanded(
                      child: LtrEditor(child: AutomationCurveEditor(clipId: id)),
                    ),
                    Container(
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
                      alignment: AlignmentDirectional.centerStart,
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: c.hairline)),
                      ),
                      child: Text(
                        l.autoEditorHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.xs.copyWith(color: c.text3),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: GestureDetector(
                      onPanUpdate: (d) => wn.reshape(
                        (x) => _clamp(Rect.fromLTWH(x.left, x.top, x.width + d.delta.dx, x.height + d.delta.dy)),
                        r,
                      ),
                      child: const SizedBox(width: 14, height: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Short value text for the editor's scale and readout.
String autoValueText(double v, ValueMap map) {
  if (map.step >= 1) return '${v.round()}';
  int places(double size) => size < 10 ? 2 : (size < 100 ? 1 : 0);
  if (roundedTo(v, places(v.abs())).abs() < 1000) return fixedBy(v, places);
  return '${fixedBy(v / 1000, (size) => size < 10 ? 2 : 1)}k';
}

/// Curve editor of one automation clip. Points live in the clip's curve
/// coordinates (ticks from the curve origin); the view spans the clip.
class AutomationCurveEditor extends ConsumerStatefulWidget {
  const AutomationCurveEditor({super.key, required this.clipId});
  final int clipId;

  @override
  ConsumerState<AutomationCurveEditor> createState() => _AutomationCurveEditorState();
}

class _AutomationCurveEditorState extends ConsumerState<AutomationCurveEditor> {
  static const gutter = 48.0;
  static const ruler = 16.0;
  static const pad = 8.0;
  static const hitRadius = 7.0;

  final _focus = FocusNode();
  final _menu = MenuController();
  List<Mm6MenuEntry> _menuEntries = const [];
  int? _selected;
  int? _hover;
  int? _drag;
  int _dragSerial = 0;
  Offset? _pointer;
  Size _size = Size.zero;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Clip? get _clip {
    final c = ref.read(projectProvider).arrangement.clipById(widget.clipId);
    return c != null && c.isAutomation ? c : null;
  }

  // Geometry: curve ticks [offset, offset + length] across the plot.
  double _x(Clip c, double tick) => gutter + (tick - c.offset) / math.max(1, c.length) * (_size.width - gutter - pad);
  double _tickAt(Clip c, double x) => c.offset + (x - gutter) / math.max(1, _size.width - gutter - pad) * c.length;
  double _y(double v) => ruler + pad + (1 - v) * math.max(1, _size.height - ruler - 2 * pad);
  double _valueAt(double y) => (1 - (y - ruler - pad) / math.max(1, _size.height - ruler - 2 * pad)).clamp(0.0, 1.0);

  /// Ticks of the snap grid: a sixteenth note (Shift: free).
  int _snap(double tick) {
    if (isShiftHeld) return tick.round();
    const g = ppq ~/ 4;
    return (tick / g).round() * g;
  }

  int? _hit(Clip c, Offset p) {
    int? best;
    var bestD = hitRadius;
    for (var i = 0; i < c.points.length; i++) {
      final pt = c.points[i];
      final d = (Offset(_x(c, pt.tick.toDouble()), _y(pt.value)) - p).distance;
      if (d <= bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _setPoints(Clip c, List<AutoPoint> points, {Object? mergeKey}) =>
      ref.read(projectProvider.notifier).setAutomationPoints(c.id, points, mergeKey: mergeKey);

  void _addPoint(Offset p) {
    final c = _clip;
    if (c == null) return;
    final hit = _hit(c, p);
    if (hit != null) {
      _deletePoint(hit);
      return;
    }
    final tick = _snap(_tickAt(c, p.dx)).clamp(c.offset, c.offset + c.length).toInt();
    final v = _valueAt(p.dy);
    final points = [...c.points, AutoPoint(tick, v)];
    final sorted = sortPoints(points);
    _setPoints(c, sorted);
    setState(() => _selected = sorted.indexWhere((x) => x.tick == tick && x.value == v));
  }

  void _deletePoint(int i) {
    final c = _clip;
    if (c == null || i < 0 || i >= c.points.length) return;
    _setPoints(c, [...c.points]..removeAt(i));
    setState(() => _selected = null);
  }

  void _setCurve(int i, AutoCurve curve) {
    final c = _clip;
    if (c == null || i < 0 || i >= c.points.length) return;
    _setPoints(c, [
      for (var k = 0; k < c.points.length; k++) k == i ? c.points[k].copyWith(curve: curve) : c.points[k],
    ]);
  }

  void _dragStart(DragStartDetails d) {
    final c = _clip;
    if (c == null) return;
    _drag = _hit(c, d.localPosition);
    _dragSerial++;
    if (_drag != null) setState(() => _selected = _drag);
  }

  void _dragUpdate(DragUpdateDetails d) {
    final c = _clip;
    final i = _drag;
    if (c == null || i == null || i >= c.points.length) return;
    final pts = c.points;
    final lo = i > 0 ? pts[i - 1].tick : c.offset;
    final hi = i < pts.length - 1 ? pts[i + 1].tick : c.offset + c.length;
    final tick = _snap(_tickAt(c, d.localPosition.dx)).clamp(math.min(lo, hi), math.max(lo, hi)).toInt();
    final v = _valueAt(d.localPosition.dy);
    _setPoints(c, [
      for (var k = 0; k < pts.length; k++) k == i ? pts[k].copyWith(tick: tick, value: v) : pts[k],
    ], mergeKey: 'auto-pts:${c.id}:$_dragSerial');
    setState(() => _pointer = d.localPosition);
  }

  void _dragEnd() {
    if (_drag != null) ref.read(projectProvider.notifier).seal();
    _drag = null;
  }

  void _openMenu(Offset p) {
    final c = _clip;
    if (c == null || c.points.isEmpty) return;
    final l = L10n.of(context);
    var i = _hit(c, p);
    if (i == null) {
      // A segment: the point it starts from.
      final tick = _tickAt(c, p.dx);
      i = 0;
      for (var k = 0; k < c.points.length; k++) {
        if (c.points[k].tick <= tick) i = k;
      }
    }
    final at = i!;
    final curve = c.points[at].curve;
    setState(() {
      _selected = at;
      _menuEntries = [
        Mm6MenuEntry(
          label: l.autoCurveLinear,
          checked: curve == AutoCurve.linear,
          onSelected: () => _setCurve(at, AutoCurve.linear),
        ),
        Mm6MenuEntry(
          label: l.autoCurveStep,
          checked: curve == AutoCurve.step,
          onSelected: () => _setCurve(at, AutoCurve.step),
        ),
        Mm6MenuEntry(
          label: l.autoCurveSmooth,
          checked: curve == AutoCurve.smooth,
          onSelected: () => _setCurve(at, AutoCurve.smooth),
        ),
        Mm6MenuEntry(label: l.autoDeletePoint, onSelected: () => _deletePoint(at)),
      ];
    });
    _menu.open(position: p);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if ((e.logicalKey == LogicalKeyboardKey.delete || e.logicalKey == LogicalKeyboardKey.backspace) &&
        _selected != null) {
      _deletePoint(_selected!);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final clip = ref.watch(projectProvider.select((p) => p.arrangement.clipById(widget.clipId)));
    if (clip == null || !clip.isAutomation) return const SizedBox.shrink();
    final target = ref.watch(projectProvider.select((p) => AutoTarget.resolve(clip.target ?? '', p)));
    final ts = ref.watch(transportProvider);
    final s = ref.watch(settingsProvider);
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final playing = ts.playing && ts.songMode;
    final playhead = playing ? ref.watch(playheadProvider) : null;
    final map = target?.map ?? const ValueMap(0, 1);
    final sel = _selected != null && _selected! < clip.points.length ? _selected : null;

    String? readout;
    final shown = _drag ?? _hover ?? sel;
    if (shown != null && shown < clip.points.length) {
      final pt = clip.points[shown];
      readout = _pointText(ts, clip, pt.tick.toDouble(), pt.value, map);
    } else if (_pointer case final p?) {
      readout = _pointText(ts, clip, _tickAt(clip, p.dx), _valueAt(p.dy), map);
    }

    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        return MenuAnchor(
          controller: _menu,
          menuChildren: buildMenuEntries(context, _menuEntries),
          child: Focus(
            focusNode: _focus,
            onKeyEvent: _key,
            child: MouseRegion(
              cursor: _hover != null ? SystemMouseCursors.move : SystemMouseCursors.precise,
              onHover: (e) {
                final h = _hit(clip, e.localPosition);
                setState(() {
                  _hover = h;
                  _pointer = e.localPosition;
                });
              },
              onExit: (_) => setState(() {
                _hover = null;
                _pointer = null;
              }),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  _focus.requestFocus();
                  setState(() => _selected = _hit(clip, d.localPosition));
                },
                onDoubleTapDown: (d) => _addPoint(d.localPosition),
                onDoubleTap: () {},
                onSecondaryTapUp: (d) => _openMenu(d.localPosition),
                onPanStart: _dragStart,
                onPanUpdate: _dragUpdate,
                onPanEnd: (_) => _dragEnd(),
                onPanCancel: _dragEnd,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: AutomationCurvePainter(
                            clip: clip,
                            map: map,
                            ticksPerBeat: ts.ticksPerBeat,
                            beatsPerBar: ts.beatsPerBar,
                            selected: sel,
                            hover: _hover,
                            playhead: playhead,
                            digits: s.uiDigits,
                            labelStyle: t.mono(9).copyWith(color: c.text3),
                            grid: c.hairline,
                            gridStrong: c.text3.withValues(alpha: 0.5),
                            curve: c.accent,
                            fill: c.accent.withValues(alpha: 0.12),
                            point: c.text1,
                            pointFill: c.surface1,
                            playheadColor: c.text1,
                            background: c.bg,
                          ),
                        ),
                      ),
                    ),
                    if (target == null)
                      Positioned(
                        left: gutter + Sp.x2,
                        top: ruler + Sp.x2,
                        child: Text(l.autoTargetMissing, style: t.xs.copyWith(color: c.recordText)),
                      ),
                    if (readout != null)
                      Positioned(
                        right: pad + Sp.x1,
                        top: ruler + Sp.x1,
                        child: Text(s.uiDigits(readout), style: t.mono(10).copyWith(color: c.text2)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// "3.2 · 640 Hz-style value · 42%" for a curve tick and knob position.
  String _pointText(TransportState ts, Clip clip, double tick, double v, ValueMap map) {
    final abs = clip.start - clip.offset + tick;
    final beat = ts.ticksPerBeat;
    final bar = abs ~/ (beat * ts.beatsPerBar) + 1;
    final b = (abs % (beat * ts.beatsPerBar)) ~/ beat + 1;
    return '$bar.$b · ${autoValueText(map.value(v), map)} · ${(v * 100).round()}%';
  }
}

/// Grid, scale, curve and points of an automation clip.
class AutomationCurvePainter extends CustomPainter {
  AutomationCurvePainter({
    required this.clip,
    required this.map,
    required this.ticksPerBeat,
    required this.beatsPerBar,
    required this.selected,
    required this.hover,
    required this.playhead,
    required this.digits,
    required this.labelStyle,
    required this.grid,
    required this.gridStrong,
    required this.curve,
    required this.fill,
    required this.point,
    required this.pointFill,
    required this.playheadColor,
    required this.background,
  });

  final Clip clip;
  final ValueMap map;
  final int ticksPerBeat;
  final int beatsPerBar;
  final int? selected;
  final int? hover;
  final double? playhead;
  final String Function(String) digits;
  final TextStyle labelStyle;
  final Color grid, gridStrong, curve, fill, point, pointFill, playheadColor, background;

  static const gutter = _AutomationCurveEditorState.gutter;
  static const ruler = _AutomationCurveEditorState.ruler;
  static const pad = _AutomationCurveEditorState.pad;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - gutter - pad;
    final h = size.height - ruler - 2 * pad;
    if (w <= 4 || h <= 4) return;
    final len = math.max(1, clip.length);
    double x(double tick) => gutter + (tick - clip.offset) / len * w;
    double y(double v) => ruler + pad + (1 - v) * h;
    final plot = Rect.fromLTWH(gutter, ruler + pad, w, h);
    canvas.drawRect(Rect.fromLTRB(gutter, ruler, size.width - pad, size.height), Paint()..color = background);

    // Beats and bars, in song positions (the grid follows the timeline).
    final origin = clip.start - clip.offset;
    final barTicks = ticksPerBeat * beatsPerBar;
    final pxPerBeat = ticksPerBeat / len * w;
    final step = pxPerBeat >= 12 ? ticksPerBeat : barTicks * math.max(1, (24 / (barTicks / len * w)).ceil());
    final thin = Paint()..color = grid;
    final strong = Paint()..color = gridStrong;
    final first = ((origin + clip.offset) / step).ceil() * step;
    for (var a = first; a <= origin + clip.offset + len; a += step) {
      final xx = x((a - origin).toDouble()).roundToDouble() + 0.5;
      final isBar = a % barTicks == 0;
      canvas.drawLine(Offset(xx, ruler), Offset(xx, size.height), isBar ? strong : thin);
      if (isBar) {
        final tp = TextPainter(
          text: TextSpan(text: digits('${a ~/ barTicks + 1}'), style: labelStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        if (xx + 2 + tp.width < size.width) tp.paint(canvas, Offset(xx + 2, (ruler - tp.height) / 2));
        tp.dispose();
      }
    }

    // Value scale: quarters of the knob travel.
    for (var k = 0; k <= 4; k++) {
      final v = k / 4;
      final yy = y(v).roundToDouble() + 0.5;
      canvas.drawLine(Offset(gutter, yy), Offset(size.width - pad, yy), k == 0 || k == 4 ? strong : thin);
      final tp = TextPainter(
        text: TextSpan(text: digits(autoValueText(map.value(v), map)), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: gutter - 6);
      tp.paint(canvas, Offset(gutter - 4 - tp.width, yy - tp.height / 2));
      tp.dispose();
    }

    final pts = clip.points;
    if (pts.isNotEmpty) {
      // The curve, sampled per pixel exactly as the lane evaluates it.
      final path = Path();
      final area = Path()..moveTo(plot.left, plot.bottom);
      for (var px = 0.0; px <= w; px += 1) {
        final tick = clip.offset + px / w * len;
        final yy = y(curveAt(pts, tick));
        if (px == 0) {
          path.moveTo(plot.left + px, yy);
        } else {
          path.lineTo(plot.left + px, yy);
        }
        area.lineTo(plot.left + px, yy);
      }
      area
        ..lineTo(plot.right, plot.bottom)
        ..close();
      canvas.save();
      canvas.clipRect(plot.inflate(1));
      canvas.drawPath(area, Paint()..color = fill);
      canvas.drawPath(
        path,
        Paint()
          ..color = curve
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      canvas.restore();

      // Points: square handles; the selected one filled.
      for (var i = 0; i < pts.length; i++) {
        final c = Offset(x(pts[i].tick.toDouble()), y(pts[i].value));
        if (c.dx < gutter - 4 || c.dx > size.width - pad + 4) continue;
        final r = Rect.fromCenter(center: c, width: i == hover ? 9 : 7, height: i == hover ? 9 : 7);
        canvas.drawRect(r, Paint()..color = i == selected ? curve : pointFill);
        canvas.drawRect(
          r.deflate(0.5),
          Paint()
            ..color = i == selected ? curve : point
            ..style = PaintingStyle.stroke,
        );
      }
    }

    // Playhead inside the clip.
    if (playhead case final ph?) {
      final tick = ph - origin;
      if (tick >= clip.offset && tick <= clip.offset + len) {
        final xx = x(tick).roundToDouble() + 0.5;
        canvas.drawLine(
          Offset(xx, ruler),
          Offset(xx, size.height),
          Paint()
            ..color = playheadColor
            ..strokeWidth = 1,
        );
      }
    }
  }

  @override
  bool shouldRepaint(AutomationCurvePainter old) =>
      old.clip != clip ||
      old.map != map ||
      old.selected != selected ||
      old.hover != hover ||
      old.playhead != playhead ||
      old.ticksPerBeat != ticksPerBeat ||
      old.beatsPerBar != beatsPerBar ||
      old.curve != curve ||
      old.background != background;
}
