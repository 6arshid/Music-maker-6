import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/values.dart';
import '../../design/buttons.dart';
import '../../design/dropdown.dart';
import '../../design/icons.g.dart';
import '../../design/label_cache.dart';
import '../../design/ltr_editor.dart';
import '../../design/shape_batch.dart';
import '../../design/spoken.dart';
import '../../design/still.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../automation/automation_state.dart' show midiLearnProvider;
import '../channel_rack/rack_state.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../transport/play_clock.dart';
import '../transport/transport_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/spoken_names.dart';
import '../workspace/workspace_state.dart' show PanelId;
import 'note_tools.dart';
import 'piano_roll_commands.dart';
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

  /// Short notes stay wide enough to see and to take.
  double width(Note n) => math.max(3, n.length * v.pxPerTick);
  Rect noteRect(Note n) => Rect.fromLTWH(x(n.start), y(n.key), width(n), v.keyHeight);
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
    final channels = ref.watch(projectProvider.select((p) => Values([for (final c in p.channels) (c.id, c.name)])));
    final piano = ref.watch(keyboardPianoProvider);
    final keys = ref.watch(shortcutsProvider);
    final commands = PianoRollCommands(ref, l);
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
              semanticLabel: l.nameTarget,
              options: channels.items,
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
              hint: keys.hint(l, l.prToolHint, const [
                AppCommand.toolDraw,
                AppCommand.toolPaint,
                AppCommand.toolSelect,
                AppCommand.toolErase,
              ]),
              onChanged: (t) => rn.set((x) => x.copyWith(tool: t)),
            ),
            gap(),
            Mm6Dropdown<SnapMode>(
              width: 96,
              value: v.snap,
              hint: l.prSnapHint,
              semanticLabel: l.nameSnap,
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
              semanticLabel: l.nameChord,
              options: [(null, l.prChordOff), for (final c in ChordType.values) (c, c.symbol)],
              onChanged: (c) => rn.set((x) => c == null ? x.copyWith(clearChord: true) : x.copyWith(chord: c)),
            ),
            gap(),
            Mm6Dropdown<int>(
              width: 56,
              mono: true,
              value: v.scaleRoot,
              hint: l.prScaleHint,
              semanticLabel: l.nameScaleRoot,
              options: [for (var i = 0; i < 12; i++) (i, noteNames[i])],
              onChanged: (r) => rn.set((x) => x.copyWith(scaleRoot: r)),
            ),
            gap(Sp.x1),
            Mm6Dropdown<ScaleType>(
              width: 120,
              value: v.scale,
              hint: l.prScaleHint,
              semanticLabel: l.nameScale,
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
            Mm6MenuButton(label: l.prTools, hint: l.prToolsHint, entries: () => toolMenu(ref, l)),
            gap(),
            ZoomButtons(onPressed: commands.run),
            gap(Sp.x3),
            Mm6Button(
              label: l.prTypingKeys,
              dense: true,
              selected: piano.enabled,
              hint: keys.hint(l, l.prTypingKeysHint, const [AppCommand.typingKeyboard]),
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

/// Zoom out, zoom in, show everything: for the toolbars of the piano roll
/// and the playlist.
class ZoomButtons extends ConsumerWidget {
  const ZoomButtons({super.key, required this.onPressed});

  final ValueChanged<AppCommand> onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final keys = ref.watch(shortcutsProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, (command, icon, hint)) in [
          (AppCommand.zoomOut, Mm6Icons.zoomOut, l.prZoomOut),
          (AppCommand.zoomIn, Mm6Icons.zoomIn, l.prZoomIn),
          (AppCommand.zoomFit, Mm6Icons.fit, l.zoomFitHint),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: Sp.x1),
          Mm6Button(
            icon: icon,
            iconSize: 14,
            minWidth: 26,
            semanticLabel: commandTitle(l, command),
            hint: keys.hint(l, hint, [command]),
            onPressed: () => onPressed(command),
          ),
        ],
      ],
    );
  }
}

List<Mm6MenuEntry> toolMenu(WidgetRef ref, L10n l) {
  final commands = PianoRollCommands(ref, l);
  final keys = ref.read(shortcutsProvider);
  final grid = commands.step;
  void run(String label, List<Note> Function(List<Note>) f) => commands.apply(label, f);
  Mm6MenuEntry entry(AppCommand c, [String? label]) => Mm6MenuEntry(
    label: label ?? commandTitle(l, c),
    shortcut: keys.label(c),
    onSelected: commands.can(c) ? () => commands.run(c) : null,
  );
  return [
    entry(AppCommand.quantize),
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
            onSelected: () => run(l.prArpeggiate, (n) => arpeggiate(n, rate: grid, pattern: p)),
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
    entry(AppCommand.cut),
    entry(AppCommand.copy),
    entry(AppCommand.paste),
    entry(AppCommand.duplicate),
    entry(AppCommand.selectAll, l.prSelectAll),
    entry(AppCommand.delete, l.prDeleteSelection),
  ];
}

class _RollBody extends ConsumerStatefulWidget {
  const _RollBody({required this.channelId});
  final int channelId;

  @override
  ConsumerState<_RollBody> createState() => _RollBodyState();
}

enum _Drag { none, create, move, resize, marquee, erase, paint }

class _RollBodyState extends ConsumerState<_RollBody> with KeyMenu {
  final _menu = GlobalKey<MenuHostState>();
  late final _focus = ref.read(panelFocusProvider.notifier).nodeOf(PanelId.pianoRoll);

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

  /// Writes [rest], the notes the gesture leaves alone, with [changed] in
  /// their places.
  void _commit(List<Note> rest, List<Note> changed, String label) =>
      _pn.setNotes(_id, insertNotes(rest, changed), label: label, mergeKey: 'pr:$_gesture');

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
      final group = ref.read(pianoRollProvider).selection;
      _group = group.toList();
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
    _commit(_rest, created, l.prDrawNotes);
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
    _commit(_rest, moved, _drag == _Drag.create ? l.prDrawNotes : l.prMoveNotes);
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
    _commit(_rest, resized, l.prResizeNotes);
    _rn.select(resized);
    _rn.set((x) => x.copyWith(noteLength: anchor.length + dl));
  }

  void _eraseAt(Offset p, L10n l) {
    final hit = _hit(p);
    if (hit == null) return;
    _commit(
      [
        for (final n in _notes)
          if (!identical(n, hit.$1)) n,
      ],
      const [],
      l.prDeleteNotes,
    );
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
    _commit(notes, [Note(start: start, length: len, key: _paintKey, slide: v.slide)], l.prDrawNotes);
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

  /// A screen reader pressed a note.
  void _pick(Note n) {
    _focus.requestFocus();
    _rn.select([n]);
  }

  void _onScroll(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final v = _v;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed) {
      _rn.zoomX(e.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15, e.localPosition.dx);
    } else if (kb.isAltPressed) {
      _rn.zoomY(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, e.localPosition.dy, _rn.viewport.height);
    } else {
      final Size(:width, :height) = _rn.viewport;
      final Offset(:dx, :dy) = e.scrollDelta;
      kb.isShiftPressed
          ? _rn.scrollTo(v.scrollX + dy, v.scrollY, width, height)
          : _rn.scrollTo(v.scrollX + dx, v.scrollY + dy, width, height);
    }
  }

  /// The tools, at the selected notes.
  @override
  bool openKeyMenu() {
    final Size(:width, :height) = _rn.viewport;
    final sel = _v.selection;
    var at = const Offset(Sp.x2, Sp.x2);
    if (sel.isNotEmpty) {
      _rn.reveal(sel);
      final r = sel.map(_geo.noteRect).reduce((a, b) => a.expandToInclude(b));
      at = Offset(r.left.clamp(0.0, width), r.bottom.clamp(0.0, height));
    }
    _menu.currentState?.open(at, toolMenu(ref, L10n.of(context)), keyboard: true);
    return true;
  }

  /// The arrow keys and Esc; every other key is a shortcut (see
  /// [PianoRollCommands]).
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    final l = L10n.of(context);
    final commands = PianoRollCommands(ref, l);
    final sel = commands.selected;
    // A button in here has its own use for them.
    if (sel.isEmpty || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    final step = commands.step;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        if (ref.read(midiLearnProvider) != null) return KeyEventResult.ignored;
        _rn.clearSelection();
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        final d = (e.logicalKey == LogicalKeyboardKey.arrowUp ? 1 : -1) * (kb.isShiftPressed ? 12 : 1);
        commands
          ..apply(l.prTranspose, (n) => transpose(n, d))
          ..saySelected();
        _rn.reveal(_v.selection);
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        final d = e.logicalKey == LogicalKeyboardKey.arrowRight ? step : -step;
        if (d < 0 && sel.any((n) => n.start + d < 0)) break;
        commands
          ..apply(l.prMoveNotes, (n) => [for (final x in n) x.copyWith(start: x.start + d)])
          ..saySelected();
        _rn.reveal(_v.selection);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = ref.watch(pianoRollProvider);
    final (pattern, channelColor, channelName) = ref.watch(
      projectProvider.select((p) {
        final ch = p.channelById(_id);
        return (p.pattern, ch?.color ?? 0, ch?.name ?? '');
      }),
    );
    final notes = pattern.notesOf(_id);
    final ghosts = [
      if (v.ghosts)
        for (final e in pattern.notes.entries)
          if (e.key != _id) e.value,
    ];
    final color = c.paletteAt(channelColor);
    final ts = ref.watch(transportProvider);
    final names = SpokenNames(L10n.of(context), ref.watch(settingsProvider), ts);
    return SpokenArea(
      label: names.l.spokenNotesOf(channelName),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _rulerHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: _keysWidth,
                    child: ColoredBox(color: c.surface1),
                  ),
                  Expanded(
                    child: _Ruler(
                      view: v,
                      barTicks: ts.ticksPerBar,
                      beatTicks: ts.ticksPerBeat,
                      lengthTicks: pattern.lengthTicks,
                    ),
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
                        _rn.viewport = box.biggest;
                        return MenuHost(
                          key: _menu,
                          child: ClipRect(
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
                                    Still(
                                      child: CustomPaint(
                                        painter: RollGridPainter(
                                          view: v,
                                          colors: c,
                                          barTicks: ts.ticksPerBar,
                                          beatTicks: ts.ticksPerBeat,
                                          lengthTicks: pattern.lengthTicks,
                                          pixel: pixelOf(context),
                                        ),
                                      ),
                                    ),
                                    Still(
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
                                          pixel: pixelOf(context),
                                          nameOf: names.note,
                                          onPick: _pick,
                                        ),
                                      ),
                                    ),
                                    if (!ts.songMode) _Playhead(view: v, color: c.accent),
                                  ],
                                ),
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
      ),
    );
  }
}

/// Rows (scale-aware), grid lines and the pattern end.
class RollGridPainter extends CustomPainter {
  RollGridPainter({
    required this.view,
    required this.colors,
    required this.barTicks,
    required this.beatTicks,
    required this.lengthTicks,
    this.pixel = 1,
  });
  final PianoRollView view;
  final Mm6Colors colors;
  final int barTicks;
  final int beatTicks;
  final int lengthTicks;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final c = colors;
    final Size(width: w, height: h) = size;
    final batch = ShapeBatch(canvas, shapes: 256, pixel: pixel)..rect(0, 0, w, h, argb(c.bg));
    final kh = view.keyHeight;
    final top = g.keyAt(0);
    final bottom = g.keyAt(h);
    final black = argb(c.surface1);
    final outScale = argb(c.surface2, 0.55);
    final rootRow = argb(c.accent, 0.06);
    final line = argb(c.hairline, c.gridAlpha);
    for (var k = bottom; k <= top; k++) {
      final y = g.y(k);
      if (isBlackKey(k)) batch.rect(0, y, w, y + kh, black);
      if (view.scale != ScaleType.chromatic) {
        if (!view.scale.contains(k, view.scaleRoot)) {
          batch.rect(0, y, w, y + kh, outScale);
        } else if ((k - view.scaleRoot) % 12 == 0) {
          batch.rect(0, y, w, y + kh, rootRow);
        }
      }
      if (k % 12 == 0) batch.horizontal(0, w, y + kh - 1, line);
    }
    // Vertical lines: steps (when wide enough), beats, bars.
    final first = math.max(0, g.tickAt(0));
    final last = g.tickAt(w) + 1;
    final lineStep = [stepTicks, beatTicks].firstWhere((t) => t * view.pxPerTick >= 8, orElse: () => barTicks);
    final faint = argb(c.hairline, 0.45 * c.gridAlpha);
    final bar = argb(c.text3, 0.55);
    for (var t = (first ~/ lineStep) * lineStep; t <= last; t += lineStep) {
      batch.vertical(g.x(t), 0, h, t % barTicks == 0 ? bar : (t % beatTicks == 0 ? line : faint));
    }
    // Beyond the pattern end.
    final endX = g.x(lengthTicks);
    if (endX < w) {
      batch.rect(math.max(0, endX), 0, w, h, argb(c.bg, 0.55));
      batch.vertical(endX, 0, h, argb(c.text3), width: 2);
    }
    batch.flush();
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
      old.barTicks != barTicks ||
      old.beatTicks != beatTicks ||
      old.lengthTicks != lengthTicks ||
      old.pixel != pixel;
}

/// The notes of the channel over those of the other channels. Only what is
/// in view is drawn.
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
    this.pixel = 1,
    this.nameOf,
    this.onPick,
  });

  final PianoRollView view;

  /// Sorted by start, like the lists of [ghosts] (one per channel).
  final List<Note> notes;
  final List<List<Note>> ghosts;
  final Color color;
  final Color ghostColor;
  final Color selectColor;
  final Color labelColor;
  final Rect? marquee;
  final Color marqueeColor;
  final double pixel;

  /// What screen readers call a note, and what their press does.
  final String Function(Note n)? nameOf;
  final ValueChanged<Note>? onPick;

  /// Below this width nobody sees round corners.
  static const double _roundFrom = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final kh = view.keyHeight;
    final Size(width: w, height: h) = size;
    final batch = ShapeBatch(canvas, shapes: 512, pixel: pixel);

    final ghost = argb(ghostColor, 0.35);
    for (final list in ghosts) {
      for (final n in list) {
        final x = g.x(n.start);
        if (x >= w) break;
        final y = g.y(n.key);
        final right = x + g.width(n);
        if (right > 0 && y < h && y + kh > 0) batch.frame(x, y, right, y + kh, ghost);
      }
    }

    // What lies over the notes is drawn after all of them.
    final edges = ShapeBatch(canvas, shapes: 16, pixel: pixel);
    final round = <RRect>[];
    final border = argb(selectColor);
    final ramps = Path();
    final names = <(TextPainter, Offset)>[];
    final named = kh >= 12;
    final style = TextStyle(fontFamily: 'PlexMono', fontSize: math.min(10, kh - 4), color: labelColor);
    final selection = view.selection;
    final paint = Paint();
    batch.flush();
    for (final n in notes) {
      final x = g.x(n.start);
      if (x >= w) break;
      final y = g.y(n.key);
      final end = x + g.width(n);
      if (end <= 0 || y >= h || y + kh <= 0) continue;
      final (left, top, right, bottom) = (x + 0.5, y + 0.5, end - 0.5, y + kh - 0.5);
      final selected = selection.isNotEmpty && selection.contains(n);
      final opacity = 0.45 + 0.55 * n.velocity;
      if (right - left < _roundFrom) {
        batch.rect(left, top, right, bottom, argb(color, opacity));
        if (selected) edges.frame(left, top, right, bottom, border, width: 1.5);
      } else {
        final box = RRect.fromLTRBR(left, top, right, bottom, const Radius.circular(2));
        canvas.drawRRect(box, paint..color = color.withValues(alpha: color.a * opacity));
        if (selected) round.add(box.deflate(0.75));
      }
      // A slide note has a ramp on its left.
      final ramp = math.min(bottom - top, (right - left) / 2);
      if (n.slide) {
        ramps
          ..moveTo(left + 1, bottom - 1)
          ..lineTo(left + ramp, top + 1)
          ..lineTo(left + ramp, bottom - 1)
          ..close();
      }
      if (named && right - left > 28) {
        final name = labelPainter('${noteNames[n.key % 12]}${n.key ~/ 12 - 1}', style);
        final dx = left + (n.slide ? ramp + 2 : 3);
        if (dx + name.width < right - 2) names.add((name, Offset(dx, (top + bottom - name.height) / 2)));
      }
    }
    batch.flush();
    edges.flush();
    final edge = Paint()
      ..color = selectColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final box in round) {
      canvas.drawRRect(box, edge);
    }
    canvas.drawPath(ramps, Paint()..color = labelColor.withValues(alpha: 0.7));
    for (final (name, at) in names) {
      name.paint(canvas, at);
    }
    if (marquee case final m?) {
      batch
        ..rect(m.left, m.top, m.right, m.bottom, argb(marqueeColor, 0.12))
        ..frame(m.left, m.top, m.right, m.bottom, argb(marqueeColor))
        ..flush();
    }
  }

  @override
  SemanticsBuilderCallback? get semanticsBuilder => switch (nameOf) {
    null => null,
    final nameOf => (size) {
      final g = RollGeometry(view);
      final out = <CustomPainterSemantics>[];
      for (final n in notes) {
        if (out.length == SpokenNames.most || g.x(n.start) >= size.width) break;
        final r = g.noteRect(n).intersect(Offset.zero & size);
        if (r.width <= 0 || r.height <= 0) continue;
        out.add(
          CustomPainterSemantics(
            rect: r,
            properties: SemanticsProperties(
              label: nameOf(n),
              selected: view.selection.contains(n),
              textDirection: TextDirection.ltr,
              onTap: () => onPick?.call(n),
            ),
          ),
        );
      }
      return out;
    },
  };

  static bool _sameLists(List<List<Note>> a, List<List<Note>> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  bool shouldRepaint(RollNotesPainter old) =>
      !identical(old.notes, notes) ||
      !_sameLists(old.ghosts, ghosts) ||
      !identical(old.view, view) ||
      old.color != color ||
      old.ghostColor != ghostColor ||
      old.selectColor != selectColor ||
      old.labelColor != labelColor ||
      old.marquee != marquee ||
      old.pixel != pixel;
}

/// The play position while the pattern plays.
class _Playhead extends ConsumerWidget {
  const _Playhead({required this.view, required this.color});
  final PianoRollView view;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(enginePlayingProvider)) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: PlayheadPainter(
            clock: ref.watch(playClockProvider),
            pxPerTick: view.pxPerTick,
            scrollX: view.scrollX,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Bar numbers; click sets the play position.
class _Ruler extends ConsumerWidget {
  const _Ruler({required this.view, required this.barTicks, required this.beatTicks, required this.lengthTicks});
  final PianoRollView view;
  final int barTicks;
  final int beatTicks;
  final int lengthTicks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) {
        final t = RollGeometry(view).tickAt(d.localPosition.dx).clamp(0, lengthTicks - 1);
        ref.read(engineApiProvider).setPosition(snapFloor(t, stepTicks).toDouble());
      },
      child: Still(
        child: CustomPaint(
          painter: _RulerPainter(
            view: view,
            barTicks: barTicks,
            beatTicks: beatTicks,
            bg: c.surface1,
            text: c.text2,
            line: c.hairline,
            digits: ref.watch(settingsProvider).uiDigits,
            pixel: pixelOf(context),
          ),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.view,
    required this.barTicks,
    required this.beatTicks,
    required this.bg,
    required this.text,
    required this.line,
    required this.digits,
    required this.pixel,
  });
  final PianoRollView view;
  final int barTicks;
  final int beatTicks;
  final Color bg;
  final Color text;
  final Color line;
  final String Function(String) digits;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final (strong, faint) = (argb(text), argb(line));
    final batch = ShapeBatch(canvas, shapes: 128, pixel: pixel)
      ..rect(0, 0, w, h, argb(bg))
      ..horizontal(0, w, h - 1, faint);
    final g = RollGeometry(view);
    final barPx = barTicks * view.pxPerTick;
    final every = barPx >= 40 ? 1 : (barPx >= 20 ? 2 : 4);
    final first = math.max(0, g.tickAt(0) ~/ barTicks);
    final last = g.tickAt(w) ~/ barTicks + 1;
    for (var b = first; b <= last; b++) {
      final x = g.x(b * barTicks);
      batch.vertical(x, h - 8, h, strong);
      for (var t = beatTicks; t < barTicks && barPx >= 32; t += beatTicks) {
        batch.vertical(x + t * view.pxPerTick, h - 4, h, faint);
      }
    }
    batch.flush();
    final style = TextStyle(
      fontFamily: Mm6Fonts.mono,
      fontFamilyFallback: const [Mm6Fonts.persian],
      fontSize: 10,
      color: text,
    );
    for (var b = first + (-first) % every; b <= last; b += every) {
      labelPainter(digits('${b + 1}'), style).paint(canvas, Offset(g.x(b * barTicks) + 3, 2));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.view.pxPerTick != view.pxPerTick ||
      old.view.scrollX != view.scrollX ||
      old.barTicks != barTicks ||
      old.beatTicks != beatTicks ||
      old.text != text ||
      old.digits != digits ||
      old.pixel != pixel;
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
      child: Still(
        child: CustomPaint(
          painter: _KeysPainter(view: widget.view, held: held, colors: c, pixel: pixelOf(context)),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _KeysPainter extends CustomPainter {
  _KeysPainter({required this.view, required this.held, required this.colors, required this.pixel});
  final PianoRollView view;
  final Set<int> held;
  final Mm6Colors colors;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final c = colors;
    final Size(width: w, height: h) = size;
    final batch = ShapeBatch(canvas, shapes: 128, pixel: pixel)..rect(0, 0, w, h, argb(c.text1, 0.88));
    final top = g.keyAt(0);
    final bottom = g.keyAt(h);
    final kh = view.keyHeight;
    final (dark, lit, line) = (argb(c.bg), argb(c.accent), argb(c.text3));
    for (var k = bottom; k <= top; k++) {
      final y = g.y(k);
      final black = isBlackKey(k);
      final right = black ? w * 0.62 : w;
      if (black) batch.rect(0, y, right, y + kh, dark);
      if (held.contains(k)) batch.rect(1, y + 1, right - 1, y + kh - 1, lit);
      if (!black && (k % 12 == 4 || k % 12 == 11)) batch.horizontal(0, w, y, line);
      if (k % 12 == 0) batch.horizontal(0, w, y + kh - 1, line);
    }
    batch.flush();
    final style = TextStyle(fontFamily: 'PlexMono', fontSize: math.min(10, kh - 2), color: c.bg);
    for (var k = bottom + (-bottom) % 12; k <= top && kh >= 9; k += 12) {
      final name = labelPainter('C${k ~/ 12 - 1}', style);
      name.paint(canvas, Offset(w - name.width - 4, g.y(k) + (kh - name.height) / 2));
    }
  }

  @override
  bool shouldRepaint(_KeysPainter old) =>
      old.view.scrollY != view.scrollY ||
      old.view.keyHeight != view.keyHeight ||
      old.held != held ||
      old.colors != colors ||
      old.pixel != pixel;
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
                child: Still(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _LanePainter(
                      view: v,
                      notes: notes,
                      color: widget.color,
                      selected: c.text1,
                      bg: c.bg,
                      line: c.hairline,
                      pixel: pixelOf(context),
                    ),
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
    required this.pixel,
  });
  final PianoRollView view;
  final List<Note> notes;
  final Color color;
  final Color selected;
  final Color bg;
  final Color line;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final g = RollGeometry(view);
    final Size(width: w, height: h) = size;
    final batch = ShapeBatch(canvas, shapes: 512, pixel: pixel)..rect(0, 0, w, h, argb(bg));
    final velocity = view.lane == RollLane.velocity;
    if (!velocity) batch.horizontal(0, w, h / 2, argb(line));
    final (normal, marked) = (argb(color), argb(selected));
    final selection = view.selection;
    for (final n in notes) {
      final x = g.x(n.start);
      if (x > w + 4) break;
      if (x < -4) continue;
      final ink = selection.isNotEmpty && selection.contains(n) ? marked : normal;
      // The end with the handle, and the one on the base line.
      final y = velocity ? h - n.velocity * (h - 4) : h / 2 - n.pan * (h / 2 - 3);
      final base = velocity ? h : h / 2;
      batch
        ..vertical(x, math.min(y, base), math.max(y, base), ink, width: 2)
        ..rect(x - 2, y - 1.5, x + 4, y + 1.5, ink);
    }
    batch.flush();
  }

  @override
  bool shouldRepaint(_LanePainter old) =>
      !identical(old.notes, notes) ||
      !identical(old.view, view) ||
      old.color != color ||
      old.selected != selected ||
      old.bg != bg ||
      old.pixel != pixel;
}
