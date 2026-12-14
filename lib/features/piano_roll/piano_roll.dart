import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dropdown.dart';
import '../../design/icons.g.dart';
import '../../design/ltr_editor.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../channel_rack/rack_state.dart';
import '../transport/transport_state.dart';
import 'note_tools.dart';
import 'piano_roll_state.dart';

const double _keysWidth = 64;
const double _rulerHeight = 22;
const double _laneHeight = 92;

/// Maps between ticks/keys and pixels for the current view.
class RollGeometry {
  const RollGeometry(this.v);
  final PianoRollView v;

  double x(num tick) => tick * v.pxPerTick - v.scrollX;
  double y(int key) => (127 - key) * v.keyHeight - v.scrollY;
  int tickAt(double px) => ((px + v.scrollX) / v.pxPerTick).floor();
  int keyAt(double py) => (127 - ((py + v.scrollY) / v.keyHeight).floor()).clamp(0, 127);
  Rect noteRect(Note n) => Rect.fromLTWH(x(n.start), y(n.key), math.max(3, n.length * v.pxPerTick), v.keyHeight);
}

/// The piano roll editor for the live target channel (selected in the
/// rack). Always left-to-right, also in the Persian UI.
class PianoRoll extends ConsumerWidget {
  const PianoRoll({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(liveTargetProvider);
    final l = L10n.of(context);
    if (target == null) {
      return Center(
        child: Text(l.prNoChannel, style: context.type.sm.copyWith(color: context.colors.text3)),
      );
    }
    return LtrEditor(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(channelId: target),
          Container(height: 1, color: context.colors.hairline),
          Expanded(child: _RollBody(channelId: target)),
        ],
      ),
    );
  }
}

class _Toolbar extends ConsumerWidget {
  const _Toolbar({required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final v = ref.watch(pianoRollProvider);
    final rn = ref.read(pianoRollProvider.notifier);
    final project = ref.watch(projectProvider);
    final piano = ref.watch(keyboardPianoProvider);
    Widget gap([double w = Sp.x2]) => SizedBox(width: w);
    return SizedBox(
      height: 34,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: 4),
        child: Row(
          children: [
            Mm6Dropdown<int>(
              width: 150,
              value: channelId,
              hint: l.prTargetHint,
              options: [for (final c in project.channels) (c.id, c.name)],
              onChanged: (id) => ref.read(rackViewProvider.notifier).select(id),
            ),
            gap(),
            Mm6Segmented<RollTool>(
              options: [
                (RollTool.draw, l.prToolDraw),
                (RollTool.paint, l.prToolPaint),
                (RollTool.select, l.prToolSelect),
                (RollTool.erase, l.prToolErase),
              ],
              value: v.tool,
              hint: l.prToolHint,
              onChanged: (t) => rn.set((x) => x.copyWith(tool: t)),
            ),
            gap(),
            Mm6Dropdown<SnapMode>(
              width: 96,
              value: v.snap,
              hint: l.prSnapHint,
              options: [for (final m in SnapMode.values) (m, snapLabel(l, m))],
              onChanged: (m) => rn.set((x) => x.copyWith(snap: m)),
            ),
            gap(),
            Mm6Button(
              label: l.prSlide,
              dense: true,
              selected: v.slide,
              hint: l.prSlideHint,
              onPressed: () => rn.set((x) => x.copyWith(slide: !x.slide)),
            ),
            gap(),
            Mm6Dropdown<ChordType?>(
              width: 84,
              value: v.chord,
              hint: l.prChordHint,
              options: [(null, l.prChordOff), for (final c in ChordType.values) (c, c.symbol)],
              onChanged: (c) => rn.set((x) => c == null ? x.copyWith(clearChord: true) : x.copyWith(chord: c)),
            ),
            gap(),
            Mm6Dropdown<int>(
              width: 56,
              mono: true,
              value: v.scaleRoot,
              hint: l.prScaleHint,
              options: [for (var i = 0; i < 12; i++) (i, noteNames[i])],
              onChanged: (r) => rn.set((x) => x.copyWith(scaleRoot: r)),
            ),
            gap(Sp.x1),
            Mm6Dropdown<ScaleType>(
              width: 120,
              value: v.scale,
              hint: l.prScaleHint,
              options: [for (final s in ScaleType.values) (s, scaleLabel(l, s))],
              onChanged: (s) => rn.set((x) => x.copyWith(scale: s)),
            ),
            gap(),
            Mm6Button(
              label: l.prGhosts,
              dense: true,
              selected: v.ghosts,
              hint: l.prGhostsHint,
              onPressed: () => rn.set((x) => x.copyWith(ghosts: !x.ghosts)),
            ),
            gap(),
            Mm6MenuButton(label: l.prTools, hint: l.prToolsHint, entries: () => toolMenu(ref, l, channelId)),
            gap(),
            Mm6Button(
              icon: Mm6Icons.zoomOut,
              iconSize: 14,
              minWidth: 26,
              hint: l.prZoomOut,
              onPressed: () => rn.zoomX(1 / 1.25, 0),
            ),
            gap(Sp.x1),
            Mm6Button(
              icon: Mm6Icons.zoomIn,
              iconSize: 14,
              minWidth: 26,
              hint: l.prZoomIn,
              onPressed: () => rn.zoomX(1.25, 0),
            ),
            gap(Sp.x3),
            Mm6Button(
              label: l.prTypingKeys,
              dense: true,
              selected: piano.enabled,
              hint: l.prTypingKeysHint,
              onPressed: ref.read(keyboardPianoProvider.notifier).toggle,
            ),
            if (piano.enabled) ...[
              gap(Sp.x1),
              Text(
                ref.watch(settingsProvider).uiDigits(l.prOctave(piano.octave)),
                style: context.type.mono(11).copyWith(color: context.colors.text2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String snapLabel(L10n l, SnapMode m) => switch (m) {
  SnapMode.none => l.snapNone,
  SnapMode.bar => l.snapBar,
  SnapMode.beat => l.snapBeat,
  SnapMode.halfBeat => l.snapHalfBeat,
  SnapMode.step => l.snapStep,
  SnapMode.halfStep => l.snapHalfStep,
  SnapMode.tripletBeat => l.snapTripletBeat,
  SnapMode.tripletStep => l.snapTripletStep,
};

String scaleLabel(L10n l, ScaleType s) => switch (s) {
  ScaleType.chromatic => l.scaleChromatic,
  ScaleType.major => l.scaleMajor,
  ScaleType.minor => l.scaleMinor,
  ScaleType.harmonicMinor => l.scaleHarmonicMinor,
  ScaleType.dorian => l.scaleDorian,
  ScaleType.phrygian => l.scalePhrygian,
  ScaleType.lydian => l.scaleLydian,
  ScaleType.mixolydian => l.scaleMixolydian,
  ScaleType.majorPentatonic => l.scaleMajorPenta,
  ScaleType.minorPentatonic => l.scaleMinorPenta,
  ScaleType.blues => l.scaleBlues,
};

/// Applies [f] to the selected notes (or all notes when nothing is
/// selected) and keeps the result selected.
void applyToNotes(WidgetRef ref, int channelId, String label, List<Note> Function(List<Note>) f) {
  final notes = ref.read(projectProvider).pattern.notesOf(channelId);
  final sel = ref.read(pianoRollProvider).selection;
  final targets = sel.isEmpty ? notes : notes.where(sel.contains).toList();
  if (targets.isEmpty) return;
  final rest = sel.isEmpty ? <Note>[] : notes.where((n) => !sel.contains(n)).toList();
  final changed = f(targets);
  ref.read(projectProvider.notifier).setNotes(channelId, sortNotes([...rest, ...changed]), label: label);
  if (sel.isNotEmpty) ref.read(pianoRollProvider.notifier).select(changed);
}

List<Mm6MenuEntry> toolMenu(WidgetRef ref, L10n l, int channelId) {
  final grid = math.max(ref.read(pianoRollProvider).snap.ticks, stepTicks ~/ 2);
  void run(String label, List<Note> Function(List<Note>) f) => applyToNotes(ref, channelId, label, f);
  return [
    Mm6MenuEntry(
      label: l.prQuantize,
      shortcut: 'Ctrl+Q',
      onSelected: () => run(l.prQuantize, (n) => quantize(n, grid)),
    ),
    Mm6MenuEntry(
      label: l.prQuantizeEnds,
      onSelected: () => run(l.prQuantizeEnds, (n) => quantize(n, grid, ends: true)),
    ),
    Mm6MenuEntry(
      label: l.prQuantizeHalf,
      onSelected: () => run(l.prQuantizeHalf, (n) => quantize(n, grid, strength: 0.5)),
    ),
    Mm6MenuEntry(label: l.prHumanize, onSelected: () => run(l.prHumanize, (n) => humanize(n))),
    Mm6MenuEntry(label: l.prStrumUp, onSelected: () => run(l.prStrumUp, (n) => strum(n))),
    Mm6MenuEntry(label: l.prStrumDown, onSelected: () => run(l.prStrumDown, (n) => strum(n, down: true))),
    Mm6MenuEntry(
      label: l.prArpeggiate,
      children: [
        for (final (p, name) in [
          (ArpPattern.up, l.prArpUp),
          (ArpPattern.down, l.prArpDown),
          (ArpPattern.upDown, l.prArpUpDown),
          (ArpPattern.random, l.prArpRandom),
        ])
          Mm6MenuEntry(
            label: name,
            onSelected: () =>
                run(l.prArpeggiate, (n) => arpeggiate(n, rate: math.max(grid, stepTicks ~/ 2), pattern: p)),
          ),
      ],
    ),
    Mm6MenuEntry(label: l.prLegato, onSelected: () => run(l.prLegato, legato)),
    Mm6MenuEntry(label: l.prOctaveUp, onSelected: () => run(l.prTranspose, (n) => transpose(n, 12))),
    Mm6MenuEntry(label: l.prOctaveDown, onSelected: () => run(l.prTranspose, (n) => transpose(n, -12))),
    Mm6MenuEntry(
      label: l.prToggleSlide,
      onSelected: () => run(l.prToggleSlide, (n) => [for (final x in n) x.copyWith(slide: !x.slide)]),
    ),
    Mm6MenuEntry(
      label: l.prSelectAll,
      shortcut: 'Ctrl+A',
      onSelected: () =>
          ref.read(pianoRollProvider.notifier).select(ref.read(projectProvider).pattern.notesOf(channelId)),
    ),
    Mm6MenuEntry(label: l.prDeleteSelection, shortcut: 'Del', onSelected: () => deleteSelection(ref, channelId, l)),
  ];
}

void deleteSelection(WidgetRef ref, int channelId, L10n l) {
  final sel = ref.read(pianoRollProvider).selection;
  if (sel.isEmpty) return;
  final notes = ref.read(projectProvider).pattern.notesOf(channelId);
  ref.read(projectProvider.notifier).setNotes(channelId, [
    for (final n in notes)
      if (!sel.contains(n)) n,
  ], label: l.prDeleteNotes);
  ref.read(pianoRollProvider.notifier).clearSelection();
}

class _RollBody extends ConsumerStatefulWidget {
  const _RollBody({required this.channelId});
  final int channelId;

  @override
  ConsumerState<_RollBody> createState() => _RollBodyState();
}

enum _Drag { none, create, move, resize, marquee, erase, paint }

class _RollBodyState extends ConsumerState<_RollBody> {
  final _focus = FocusNode(debugLabel: 'piano-roll');
  Size _gridSize = Size.zero;

  _Drag _drag = _Drag.none;
  Offset _origin = Offset.zero;
  Offset? _marqueeEnd;
  List<Note> _group = const [];
  List<Note> _rest = const [];
  Note? _anchor;
  Set<Note> _baseSelection = const {};
  int _gesture = 0;
  int? _previewKey;
  int _paintKey = 60;
  final Set<int> _paintCells = {};

  int get _id => widget.channelId;
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  PianoRollNotifier get _rn => ref.read(pianoRollProvider.notifier);
  PianoRollView get _v => ref.read(pianoRollProvider);
  RollGeometry get _geo => RollGeometry(_v);
  List<Note> get _notes => ref.read(projectProvider).pattern.notesOf(_id);
  int get _grid => _v.snap.ticks;

  @override
  void dispose() {
    _stopPreview();
    _focus.dispose();
    super.dispose();
  }

  void _preview(int key) {
    if (_previewKey == key) return;
    _stopPreview();
    _previewKey = key;
    ref.read(engineApiProvider).noteOn(_id, key, defaultVelocity);
  }

  void _stopPreview() {
    final k = _previewKey;
    if (k != null) ref.read(engineApiProvider).noteOff(_id, k);
    _previewKey = null;
  }

  void _commit(List<Note> notes, String label) =>
      _pn.setNotes(_id, sortNotes(notes), label: label, mergeKey: 'pr:$_gesture');

  /// Note under the point and whether the point is on its right edge.
  (Note, bool)? _hit(Offset p) {
    final g = _geo;
    final notes = _notes;
    for (var i = notes.length - 1; i >= 0; i--) {
      final r = g.noteRect(notes[i]);
      if (r.contains(p)) return (notes[i], p.dx >= r.right - math.min(6, r.width / 3));
    }
    return null;
  }

  void _onDown(PointerDownEvent e) {
    _focus.requestFocus();
    _gesture++;
    _origin = e.localPosition;
    final l = L10n.of(context);
    final v = _v;
    final hit = _hit(e.localPosition);
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (e.buttons & kSecondaryMouseButton != 0 || v.tool == RollTool.erase) {
      _drag = _Drag.erase;
      _eraseAt(e.localPosition, l);
      return;
    }
    if (hit != null) {
      final (note, edge) = hit;
      final sel = v.selection;
      if (!sel.contains(note)) {
        _rn.select(shift ? {...sel, note} : {note});
      }
      final group = ref.read(pianoRollProvider).selection.toList();
      _group = group;
      _rest = _notes.where((n) => !group.contains(n)).toList();
      _anchor = note;
      _drag = edge ? _Drag.resize : _Drag.move;
      _rn.set((x) => x.copyWith(noteLength: note.length));
      _preview(note.key);
      return;
    }
    if (v.tool == RollTool.select || ctrl) {
      _drag = _Drag.marquee;
      _baseSelection = shift ? v.selection : const {};
      _marqueeEnd = e.localPosition;
      if (!shift) _rn.clearSelection();
      setState(() {});
      return;
    }
    final g = _geo;
    final key = g.keyAt(e.localPosition.dy);
    final start = snapFloor(math.max(0, g.tickAt(e.localPosition.dx)), _grid);
    if (v.tool == RollTool.paint) {
      _drag = _Drag.paint;
      _paintKey = key;
      _paintCells.clear();
      _paintAt(e.localPosition, l);
      return;
    }
    // Draw: create the note (or chord), then drag moves it.
    final keys = v.chord == null ? [key] : chordKeys(key, v.chord!);
    final created = [
      for (final k in keys) Note(start: start, length: v.noteLength, key: k, slide: v.slide && v.chord == null),
    ];
    _rest = _notes;
    _group = created;
    _anchor = created.first;
    _commit([..._rest, ...created], l.prDrawNotes);
    _rn.select(created);
    _drag = _Drag.create;
    _preview(key);
  }

  void _onMove(PointerMoveEvent e) {
    final l = L10n.of(context);
    switch (_drag) {
      case _Drag.none:
        return;
      case _Drag.erase:
        _eraseAt(e.localPosition, l);
      case _Drag.paint:
        _paintAt(e.localPosition, l);
      case _Drag.marquee:
        setState(() => _marqueeEnd = e.localPosition);
        final r = Rect.fromPoints(_origin, e.localPosition);
        final g = _geo;
        _rn.select({..._baseSelection, ..._notes.where((n) => g.noteRect(n).overlaps(r))});
      case _Drag.create || _Drag.move:
        _moveGroup(e.localPosition, l);
      case _Drag.resize:
        _resizeGroup(e.localPosition, l);
    }
  }

  void _moveGroup(Offset p, L10n l) {
    final anchor = _anchor;
    if (anchor == null || _group.isEmpty) return;
    final v = _v;
    final dxTicks = ((p.dx - _origin.dx) / v.pxPerTick).round();
    var newStart = snapRound(anchor.start + dxTicks, _grid);
    final minStart = _group.map((n) => n.start).reduce(math.min);
    var dt = newStart - anchor.start;
    if (minStart + dt < 0) dt = -minStart;
    newStart = anchor.start + dt;
    var dk = -((p.dy - _origin.dy) / v.keyHeight).round();
    final lo = _group.map((n) => n.key).reduce(math.min);
    final hi = _group.map((n) => n.key).reduce(math.max);
    dk = dk.clamp(-lo, 127 - hi);
    final moved = [for (final n in _group) n.copyWith(start: n.start + dt, key: n.key + dk)];
    if (dt == 0 && dk == 0 && _drag == _Drag.move) return;
    _commit([..._rest, ...moved], _drag == _Drag.create ? l.prDrawNotes : l.prMoveNotes);
    _rn.select(moved);
    _preview(anchor.key + dk);
  }

  void _resizeGroup(Offset p, L10n l) {
    final anchor = _anchor;
    if (anchor == null) return;
    final dxTicks = ((p.dx - _origin.dx) / _v.pxPerTick).round();
    final grid = math.max(1, _grid);
    final end = math.max(anchor.start + grid, snapRound(anchor.end + dxTicks, grid));
    final dl = end - anchor.end;
    final resized = [for (final n in _group) n.copyWith(length: math.max(grid, n.length + dl))];
    _commit([..._rest, ...resized], l.prResizeNotes);
    _rn.select(resized);
    _rn.set((x) => x.copyWith(noteLength: anchor.length + dl));
  }

  void _eraseAt(Offset p, L10n l) {
    final hit = _hit(p);
    if (hit == null) return;
    _commit([
      for (final n in _notes)
        if (!identical(n, hit.$1)) n,
    ], l.prDeleteNotes);
    _rn.select(_v.selection.where((n) => n != hit.$1));
  }

  void _paintAt(Offset p, L10n l) {
    final v = _v;
    final g = _geo;
    final grid = math.max(_grid, stepTicks ~/ 4);
    final start = snapFloor(math.max(0, g.tickAt(p.dx)), grid);
    if (!_paintCells.add(start)) return;
    final notes = _notes;
    if (notes.any((n) => n.key == _paintKey && n.start == start)) return;
    final len = math.min(v.noteLength, grid);
    _commit([...notes, Note(start: start, length: len, key: _paintKey, slide: v.slide)], l.prDrawNotes);
    if (_paintCells.length == 1) _preview(_paintKey);
  }

  void _onUp(PointerEvent e) {
    if (_drag == _Drag.marquee) setState(() => _marqueeEnd = null);
    _drag = _Drag.none;
    _group = const [];
    _rest = const [];
    _anchor = null;
    _stopPreview();
    _pn.seal();
  }

  void _onScroll(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final v = _v;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed) {
      _rn.zoomX(e.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15, e.localPosition.dx);
    } else if (kb.isAltPressed) {
      _rn.zoomY(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, e.localPosition.dy, _gridSize.height);
    } else if (kb.isShiftPressed) {
      _rn.scrollTo(v.scrollX + e.scrollDelta.dy, v.scrollY, _gridSize.width, _gridSize.height);
    } else {
      _rn.scrollTo(v.scrollX + e.scrollDelta.dx, v.scrollY + e.scrollDelta.dy, _gridSize.width, _gridSize.height);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final l = L10n.of(context);
    final kb = HardwareKeyboard.instance;
    final k = e.logicalKey;
    final sel = _v.selection;
    final step = math.max(_grid, stepTicks ~/ 2);
    if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
      deleteSelection(ref, _id, l);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      _rn.clearSelection();
      return KeyEventResult.handled;
    }
    if (kb.isControlPressed && k == LogicalKeyboardKey.keyA) {
      _rn.select(_notes);
      return KeyEventResult.handled;
    }
    if (kb.isControlPressed && k == LogicalKeyboardKey.keyQ) {
      applyToNotes(ref, _id, l.prQuantize, (n) => quantize(n, step));
      return KeyEventResult.handled;
    }
    if (kb.isControlPressed && k == LogicalKeyboardKey.keyD && sel.isNotEmpty) {
      final lo = sel.map((n) => n.start).reduce(math.min);
      final hi = sel.map((n) => n.end).reduce(math.max);
      final span = ((hi - lo + step - 1) ~/ step) * step;
      final copies = [for (final n in sel) n.copyWith(start: n.start + span)];
      _pn.setNotes(_id, sortNotes([..._notes, ...copies]), label: l.prDuplicate);
      _rn.select(copies);
      return KeyEventResult.handled;
    }
    if (sel.isEmpty) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      final d = (k == LogicalKeyboardKey.arrowUp ? 1 : -1) * (kb.isShiftPressed ? 12 : 1);
      applyToNotes(ref, _id, l.prTranspose, (n) => transpose(n, d));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final d = k == LogicalKeyboardKey.arrowRight ? step : -step;
      if (d < 0 && sel.any((n) => n.start + d < 0)) return KeyEventResult.handled;
      applyToNotes(ref, _id, l.prMoveNotes, (n) => [for (final x in n) x.copyWith(start: x.start + d)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = ref.watch(pianoRollProvider);
    final project = ref.watch(projectProvider);
    final pattern = project.pattern;
    final channel = project.channelById(_id);
    final notes = pattern.notesOf(_id);
    final ghosts = v.ghosts
        ? [
            for (final e in pattern.notes.entries)
              if (e.key != _id) ...e.value,
          ]
        : const <Note>[];
    final color = c.paletteAt(channel?.color ?? 0);
    final ts = ref.watch(transportProvider);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _rulerHeight,
            child: Row(
              children: [
                SizedBox(
                  width: _keysWidth,
                  child: ColoredBox(color: c.surface1),
                ),
                Expanded(
                  child: _Ruler(view: v, beatsPerBar: ts.beatsPerBar, lengthTicks: pattern.lengthTicks),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: _keysWidth,
                  child: _Keys(view: v, channelId: _id),
                ),
                Container(width: 1, color: c.hairline),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      _gridSize = box.biggest;
                      return ClipRect(
                        child: Listener(
                          onPointerDown: _onDown,
                          onPointerMove: _onMove,
                          onPointerUp: _onUp,
                          onPointerCancel: _onUp,
                          onPointerSignal: _onScroll,
                          child: MouseRegion(
                            cursor: v.tool == RollTool.erase
                                ? SystemMouseCursors.forbidden
                                : SystemMouseCursors.precise,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                RepaintBoundary(
                                  child: CustomPaint(
                                    painter: RollGridPainter(
                                      view: v,
                                      colors: c,
                                      beatsPerBar: ts.beatsPerBar,
                                      lengthTicks: pattern.lengthTicks,
                                    ),
                                  ),
                                ),
                                RepaintBoundary(
                                  child: CustomPaint(
                                    painter: RollNotesPainter(
                                      view: v,
                                      notes: notes,
                                      ghosts: ghosts,
                                      color: color,
                                      ghostColor: c.text3,
                                      selectColor: c.text1,
                                      labelColor: c.bg,
                                      marquee: _marqueeEnd == null ? null : Rect.fromPoints(_origin, _marqueeEnd!),
                                      marqueeColor: c.accent,
                                    ),
                                  ),
                                ),
                                if (!ts.songMode) _Playhead(view: v, color: c.accent),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: c.hairline),
          SizedBox(
            height: _laneHeight,
            child: _Lane(channelId: _id, color: color),
          ),
        ],
      ),
    );
  }
}

/// Rows (scale-aware), grid lines and the pattern end.
class RollGridPainter extends CustomPainter {
  RollGridPainter({required this.view, required this.colors, required this.beatsPerBar, required this.lengthTicks});
  final PianoRollView view;
  final Mm6Colors colors;
  final int beatsPerBar;
  final int lengthTicks;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    final kh = view.keyHeight;
    final top = g.keyAt(0);
    final bottom = g.keyAt(size.height);
    final black = Paint()..color = c.surface1;
    final outScale = Paint()..color = c.surface2.withValues(alpha: 0.55);
    final rootRow = Paint()..color = c.accent.withValues(alpha: 0.06);
    final line = Paint()..color = c.hairline;
    for (var k = bottom; k <= top; k++) {
      final y = g.y(k);
      final r = Rect.fromLTWH(0, y, size.width, kh);
      if (isBlackKey(k)) canvas.drawRect(r, black);
      if (view.scale != ScaleType.chromatic) {
        if (!view.scale.contains(k, view.scaleRoot)) {
          canvas.drawRect(r, outScale);
        } else if ((k - view.scaleRoot) % 12 == 0) {
          canvas.drawRect(r, rootRow);
        }
      }
      if (k % 12 == 0) canvas.drawRect(Rect.fromLTWH(0, y + kh - 1, size.width, 1), line);
    }
    // Vertical lines: steps (when wide enough), beats, bars.
    final bar = ppq * beatsPerBar;
    final first = math.max(0, g.tickAt(0));
    final last = g.tickAt(size.width) + 1;
    final stepPx = stepTicks * view.pxPerTick;
    final lineStep = stepPx >= 8 ? stepTicks : (ppq * view.pxPerTick >= 8 ? ppq : bar);
    final faint = Paint()..color = c.hairline.withValues(alpha: 0.45);
    final beat = Paint()..color = c.hairline;
    final barPaint = Paint()..color = c.text3.withValues(alpha: 0.55);
    for (var t = (first ~/ lineStep) * lineStep; t <= last; t += lineStep) {
      final x = g.x(t).floorToDouble();
      final p = t % bar == 0 ? barPaint : (t % ppq == 0 ? beat : faint);
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), p);
    }
    // Beyond the pattern end.
    final endX = g.x(lengthTicks);
    if (endX < size.width) {
      canvas.drawRect(
        Rect.fromLTRB(math.max(0, endX), 0, size.width, size.height),
        Paint()..color = c.bg.withValues(alpha: 0.55),
      );
      canvas.drawRect(Rect.fromLTWH(endX, 0, 2, size.height), Paint()..color = c.text3);
    }
  }

  @override
  bool shouldRepaint(RollGridPainter old) =>
      old.view.pxPerTick != view.pxPerTick ||
      old.view.keyHeight != view.keyHeight ||
      old.view.scrollX != view.scrollX ||
      old.view.scrollY != view.scrollY ||
      old.view.scale != view.scale ||
      old.view.scaleRoot != view.scaleRoot ||
      old.colors != colors ||
      old.beatsPerBar != beatsPerBar ||
      old.lengthTicks != lengthTicks;
}

class RollNotesPainter extends CustomPainter {
  RollNotesPainter({
    required this.view,
    required this.notes,
    required this.ghosts,
    required this.color,
    required this.ghostColor,
    required this.selectColor,
    required this.labelColor,
    required this.marquee,
    required this.marqueeColor,
  });

  final PianoRollView view;
  final List<Note> notes;
  final List<Note> ghosts;
  final Color color;
  final Color ghostColor;
  final Color selectColor;
  final Color labelColor;
  final Rect? marquee;
  final Color marqueeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final visible = Offset.zero & size;
    final ghost = Paint()
      ..color = ghostColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke;
    for (final n in ghosts) {
      final r = g.noteRect(n).deflate(0.5);
      if (r.overlaps(visible)) canvas.drawRect(r, ghost);
    }
    final border = Paint()
      ..color = selectColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    for (final n in notes) {
      final r = g.noteRect(n);
      if (!r.overlaps(visible)) continue;
      final body = r.deflate(0.5);
      final selected = view.selection.contains(n);
      final fill = Paint()..color = color.withValues(alpha: 0.45 + 0.55 * n.velocity);
      canvas.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(2)), fill);
      if (selected) canvas.drawRRect(RRect.fromRectAndRadius(body.deflate(0.75), const Radius.circular(2)), border);
      if (n.slide) {
        // Slide marker: a ramp on the left of the note.
        final h = body.height;
        final path = Path()
          ..moveTo(body.left + 1, body.bottom - 1)
          ..lineTo(body.left + math.min(h, body.width / 2), body.top + 1)
          ..lineTo(body.left + math.min(h, body.width / 2), body.bottom - 1)
          ..close();
        canvas.drawPath(path, Paint()..color = labelColor.withValues(alpha: 0.7));
      }
      if (body.width > 28 && body.height >= 11) {
        textPainter.text = TextSpan(
          text: '${noteNames[n.key % 12]}${n.key ~/ 12 - 1}',
          style: TextStyle(fontFamily: 'PlexMono', fontSize: math.min(10, body.height - 3), color: labelColor),
        );
        textPainter.layout();
        final dx = body.left + (n.slide ? math.min(body.height, body.width / 2) + 2 : 3);
        if (dx + textPainter.width < body.right - 2) {
          textPainter.paint(canvas, Offset(dx, body.top + (body.height - textPainter.height) / 2));
        }
      }
    }
    final m = marquee;
    if (m != null) {
      canvas.drawRect(m, Paint()..color = marqueeColor.withValues(alpha: 0.12));
      canvas.drawRect(
        m,
        Paint()
          ..color = marqueeColor
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(RollNotesPainter old) =>
      !identical(old.notes, notes) ||
      old.ghosts.length != ghosts.length ||
      !identical(old.view, view) ||
      old.color != color ||
      old.marquee != marquee;
}

class _Playhead extends ConsumerWidget {
  const _Playhead({required this.view, required this.color});
  final PianoRollView view;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(enginePlayingProvider);
    if (!playing) return const SizedBox.shrink();
    final pos = ref.watch(playheadProvider);
    final x = RollGeometry(view).x(pos);
    return IgnorePointer(child: CustomPaint(painter: _LinePainter(x, color)));
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.x, this.color);
  final double x;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (x < 0 || x > size.width) return;
    canvas.drawRect(Rect.fromLTWH(x.floorToDouble(), 0, 1.5, size.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.x != x || old.color != color;
}

/// Bar numbers; click sets the play position.
class _Ruler extends ConsumerWidget {
  const _Ruler({required this.view, required this.beatsPerBar, required this.lengthTicks});
  final PianoRollView view;
  final int beatsPerBar;
  final int lengthTicks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) {
        final t = RollGeometry(view).tickAt(d.localPosition.dx).clamp(0, lengthTicks - 1);
        ref.read(engineApiProvider).setPosition(snapFloor(t, stepTicks).toDouble());
      },
      child: CustomPaint(
        painter: _RulerPainter(
          view: view,
          beatsPerBar: beatsPerBar,
          bg: c.surface1,
          text: c.text2,
          line: c.hairline,
          digits: ref.watch(settingsProvider).uiDigits,
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.view,
    required this.beatsPerBar,
    required this.bg,
    required this.text,
    required this.line,
    required this.digits,
  });
  final PianoRollView view;
  final int beatsPerBar;
  final Color bg;
  final Color text;
  final Color line;
  final String Function(String) digits;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    canvas.drawRect(Rect.fromLTWH(0, size.height - 1, size.width, 1), Paint()..color = line);
    final g = RollGeometry(view);
    final bar = ppq * beatsPerBar;
    final barPx = bar * view.pxPerTick;
    final every = barPx >= 40 ? 1 : (barPx >= 20 ? 2 : 4);
    final tp = TextPainter(textDirection: TextDirection.ltr);
    final first = math.max(0, g.tickAt(0) ~/ bar);
    final last = g.tickAt(size.width) ~/ bar + 1;
    for (var b = first; b <= last; b++) {
      final x = g.x(b * bar);
      canvas.drawRect(Rect.fromLTWH(x, size.height - 8, 1, 8), Paint()..color = text);
      for (var k = 1; k < beatsPerBar && barPx >= 32; k++) {
        canvas.drawRect(Rect.fromLTWH(x + k * ppq * view.pxPerTick, size.height - 4, 1, 4), Paint()..color = line);
      }
      if (b % every != 0) continue;
      tp.text = TextSpan(
        text: digits('${b + 1}'),
        style: TextStyle(fontFamily: 'PlexMono', fontSize: 10, color: text),
      );
      tp.layout();
      tp.paint(canvas, Offset(x + 3, 2));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.view.pxPerTick != view.pxPerTick || old.view.scrollX != view.scrollX || old.text != text;
}

/// Vertical piano: click to audition; shows held and scale keys.
class _Keys extends ConsumerStatefulWidget {
  const _Keys({required this.view, required this.channelId});
  final PianoRollView view;
  final int channelId;

  @override
  ConsumerState<_Keys> createState() => _KeysState();
}

class _KeysState extends ConsumerState<_Keys> {
  int? _key;

  void _play(int key) {
    if (_key == key) return;
    _stop();
    _key = key;
    ref.read(liveInputProvider).noteOn(key, defaultVelocity, NoteSource.mouse);
  }

  void _stop() {
    final k = _key;
    if (k != null) ref.read(liveInputProvider).noteOff(k, NoteSource.mouse);
    _key = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final held = ref.watch(heldKeysProvider);
    final g = RollGeometry(widget.view);
    return Listener(
      onPointerDown: (e) => _play(g.keyAt(e.localPosition.dy)),
      onPointerMove: (e) => _play(g.keyAt(e.localPosition.dy)),
      onPointerUp: (_) => _stop(),
      onPointerCancel: (_) => _stop(),
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) {
          final v = widget.view;
          ref
              .read(pianoRollProvider.notifier)
              .scrollTo(v.scrollX, v.scrollY + e.scrollDelta.dy, 0, context.size?.height ?? 0);
        }
      },
      child: CustomPaint(
        painter: _KeysPainter(view: widget.view, held: held, colors: c),
        size: Size.infinite,
      ),
    );
  }
}

class _KeysPainter extends CustomPainter {
  _KeysPainter({required this.view, required this.held, required this.colors});
  final PianoRollView view;
  final Set<int> held;
  final Mm6Colors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.text1.withValues(alpha: 0.88));
    final tp = TextPainter(textDirection: TextDirection.ltr);
    final top = g.keyAt(0);
    final bottom = g.keyAt(size.height);
    final kh = view.keyHeight;
    for (var k = bottom; k <= top; k++) {
      final y = g.y(k);
      final black = isBlackKey(k);
      final r = black ? Rect.fromLTWH(0, y, size.width * 0.62, kh) : Rect.fromLTWH(0, y, size.width, kh);
      if (black) canvas.drawRect(r, Paint()..color = c.bg);
      if (held.contains(k)) canvas.drawRect(r.deflate(1), Paint()..color = c.accent);
      if (!black && (k % 12 == 4 || k % 12 == 11)) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), Paint()..color = c.text3);
      }
      if (k % 12 == 0) {
        canvas.drawRect(Rect.fromLTWH(0, y + kh - 1, size.width, 1), Paint()..color = c.text3);
        if (kh >= 9) {
          tp.text = TextSpan(
            text: 'C${k ~/ 12 - 1}',
            style: TextStyle(fontFamily: 'PlexMono', fontSize: math.min(10, kh - 2), color: c.bg),
          );
          tp.layout();
          tp.paint(canvas, Offset(size.width - tp.width - 4, y + (kh - tp.height) / 2));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_KeysPainter old) =>
      old.view.scrollY != view.scrollY ||
      old.view.keyHeight != view.keyHeight ||
      old.held != held ||
      old.colors != colors;
}

/// Velocity / pan lane under the roll.
class _Lane extends ConsumerStatefulWidget {
  const _Lane({required this.channelId, required this.color});
  final int channelId;
  final Color color;

  @override
  ConsumerState<_Lane> createState() => _LaneState();
}

class _LaneState extends ConsumerState<_Lane> {
  int _gesture = 0;
  Offset? _last;

  double _valueAt(double y, double h, RollLane lane) {
    final t = (1 - y / h).clamp(0.0, 1.0);
    return lane == RollLane.velocity ? math.max(0.02, t) : t * 2 - 1;
  }

  void _paint(Offset p, Size size) {
    final v = ref.read(pianoRollProvider);
    final g = RollGeometry(v);
    final from = _last ?? p;
    _last = p;
    final lo = math.min(from.dx, p.dx) - 3;
    final hi = math.max(from.dx, p.dx) + 3;
    final notes = ref.read(projectProvider).pattern.notesOf(widget.channelId);
    final sel = v.selection;
    var changed = false;
    final next = [
      for (final n in notes)
        () {
          final x = g.x(n.start);
          if (x < lo || x > hi || (sel.isNotEmpty && !sel.contains(n))) return n;
          // Interpolate along the stroke so fast drags draw a line.
          final t = (from.dx == p.dx) ? 1.0 : ((x - from.dx) / (p.dx - from.dx)).clamp(0.0, 1.0);
          final val = _valueAt(from.dy + (p.dy - from.dy) * t, size.height, v.lane);
          changed = true;
          return v.lane == RollLane.velocity ? n.copyWith(velocity: val) : n.copyWith(pan: val);
        }(),
    ];
    if (!changed) return;
    ref
        .read(projectProvider.notifier)
        .setNotes(widget.channelId, next, label: L10n.of(context).prEditLane, mergeKey: 'lane:$_gesture');
    if (sel.isNotEmpty) {
      ref.read(pianoRollProvider.notifier).select([
        for (var i = 0; i < notes.length; i++)
          if (sel.contains(notes[i])) next[i],
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final v = ref.watch(pianoRollProvider);
    final notes = ref.watch(projectProvider.select((p) => p.pattern.notesOf(widget.channelId)));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: _keysWidth,
          color: c.surface1,
          padding: const EdgeInsets.all(Sp.x1),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (lane, label) in [(RollLane.velocity, l.prLaneVelocity), (RollLane.pan, l.prLanePan)])
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Mm6Button(
                    label: label,
                    dense: true,
                    height: 22,
                    minWidth: 54,
                    selected: v.lane == lane,
                    onPressed: () => ref.read(pianoRollProvider.notifier).set((x) => x.copyWith(lane: lane)),
                  ),
                ),
            ],
          ),
        ),
        Container(width: 1, color: c.hairline),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Listener(
              onPointerDown: (e) {
                _gesture++;
                _last = null;
                _paint(e.localPosition, box.biggest);
              },
              onPointerMove: (e) => _paint(e.localPosition, box.biggest),
              onPointerUp: (_) {
                _last = null;
                ref.read(projectProvider.notifier).seal();
              },
              child: ClipRect(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _LanePainter(
                    view: v,
                    notes: notes,
                    color: widget.color,
                    selected: c.text1,
                    bg: c.bg,
                    line: c.hairline,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LanePainter extends CustomPainter {
  _LanePainter({
    required this.view,
    required this.notes,
    required this.color,
    required this.selected,
    required this.bg,
    required this.line,
  });
  final PianoRollView view;
  final List<Note> notes;
  final Color color;
  final Color selected;
  final Color bg;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final g = RollGeometry(view);
    final h = size.height;
    if (view.lane == RollLane.pan) canvas.drawRect(Rect.fromLTWH(0, h / 2, size.width, 1), Paint()..color = line);
    for (final n in notes) {
      final x = g.x(n.start);
      if (x < -4 || x > size.width + 4) continue;
      final sel = view.selection.contains(n);
      final p = Paint()..color = sel ? selected : color;
      double top;
      double bottom;
      if (view.lane == RollLane.velocity) {
        top = h - n.velocity * (h - 4);
        bottom = h;
      } else {
        final y = h / 2 - n.pan * (h / 2 - 3);
        top = math.min(y, h / 2);
        bottom = math.max(y, h / 2);
      }
      canvas.drawRect(Rect.fromLTRB(x, top, x + 2, bottom), p);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(x + 1, view.lane == RollLane.velocity ? top : (n.pan >= 0 ? top : bottom)),
          width: 6,
          height: 3,
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_LanePainter old) =>
      !identical(old.notes, notes) || !identical(old.view, view) || old.color != color;
}
