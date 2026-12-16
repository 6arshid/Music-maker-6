import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/scrolling.dart';
import '../../model/project.dart';
import 'note_tools.dart';

enum RollTool { draw, paint, select, erase }

enum RollLane { velocity, pan }

/// View state of the piano roll (not part of the project, not undoable).
@immutable
class PianoRollView {
  const PianoRollView({
    this.tool = RollTool.draw,
    this.snap = SnapMode.step,
    this.pxPerTick = 0.12,
    this.keyHeight = 14,
    this.scrollX = 0,
    this.scrollY = (127 - 84) * 14.0,
    this.selection = const {},
    this.lane = RollLane.velocity,
    this.ghosts = true,
    this.scaleRoot = 0,
    this.scale = ScaleType.chromatic,
    this.chord,
    this.noteLength = stepTicks,
    this.slide = false,
  });

  final RollTool tool;
  final SnapMode snap;

  /// Horizontal zoom.
  final double pxPerTick;

  /// Vertical zoom (row height).
  final double keyHeight;
  final double scrollX;
  final double scrollY;

  /// Selected notes of the target channel (by value).
  final Set<Note> selection;
  final RollLane lane;

  /// Show other channels' notes faintly.
  final bool ghosts;
  final int scaleRoot;
  final ScaleType scale;

  /// Chord stamp for new notes (null = single notes).
  final ChordType? chord;

  /// Length of the next drawn note (follows the last touched note).
  final int noteLength;

  /// New notes are slide notes.
  final bool slide;

  static const minPxPerTick = 0.02;
  static const maxPxPerTick = 0.8;
  static const minKeyHeight = 8.0;
  static const maxKeyHeight = 30.0;

  double get contentHeight => 128 * keyHeight;

  PianoRollView copyWith({
    RollTool? tool,
    SnapMode? snap,
    double? pxPerTick,
    double? keyHeight,
    double? scrollX,
    double? scrollY,
    Set<Note>? selection,
    RollLane? lane,
    bool? ghosts,
    int? scaleRoot,
    ScaleType? scale,
    ChordType? chord,
    bool clearChord = false,
    int? noteLength,
    bool? slide,
  }) => PianoRollView(
    tool: tool ?? this.tool,
    snap: snap ?? this.snap,
    pxPerTick: pxPerTick ?? this.pxPerTick,
    keyHeight: keyHeight ?? this.keyHeight,
    scrollX: scrollX ?? this.scrollX,
    scrollY: scrollY ?? this.scrollY,
    selection: selection ?? this.selection,
    lane: lane ?? this.lane,
    ghosts: ghosts ?? this.ghosts,
    scaleRoot: scaleRoot ?? this.scaleRoot,
    scale: scale ?? this.scale,
    chord: clearChord ? null : (chord ?? this.chord),
    noteLength: noteLength ?? this.noteLength,
    slide: slide ?? this.slide,
  );
}

final pianoRollProvider = NotifierProvider<PianoRollNotifier, PianoRollView>(PianoRollNotifier.new);

class PianoRollNotifier extends Notifier<PianoRollView> {
  @override
  PianoRollView build() => const PianoRollView();

  /// Size of the note grid on the screen (kept by the widget).
  Size viewport = Size.zero;

  void set(PianoRollView Function(PianoRollView) f) => state = f(state);

  void select(Iterable<Note> notes) => state = state.copyWith(selection: Set.unmodifiable(notes));

  void clearSelection() => select(const []);

  /// Scrolls keeping the content in range for a viewport of [w]×[h].
  void scrollTo(double x, double y, double w, double h) {
    final maxY = (state.contentHeight - h).clamp(0.0, double.infinity);
    state = state.copyWith(scrollX: x.clamp(0.0, double.infinity), scrollY: y.clamp(0.0, maxY));
  }

  /// Horizontal zoom keeping the tick under [anchorX] in place.
  void zoomX(double factor, double anchorX) {
    final old = state.pxPerTick;
    final next = (old * factor).clamp(PianoRollView.minPxPerTick, PianoRollView.maxPxPerTick);
    final tick = (state.scrollX + anchorX) / old;
    state = state.copyWith(pxPerTick: next, scrollX: (tick * next - anchorX).clamp(0.0, double.infinity));
  }

  /// Zoom from a key or a button: see [zoomAnchor].
  void zoomStep(double factor, {int? at}) =>
      zoomX(factor, zoomAnchor(at: at, pxPerTick: state.pxPerTick, scrollX: state.scrollX, width: viewport.width));

  /// Scrolls just far enough to show [notes].
  void reveal(Iterable<Note> notes) {
    if (viewport.isEmpty || notes.isEmpty) return;
    final px = state.pxPerTick;
    final kh = state.keyHeight;
    final from = notes.map((n) => n.start).reduce(math.min) * px;
    final to = notes.map((n) => n.end).reduce(math.max) * px;
    final top = (127 - notes.map((n) => n.key).reduce(math.max)) * kh;
    final bottom = (128 - notes.map((n) => n.key).reduce(math.min)) * kh;
    scrollTo(
      scrollInto(from, to, state.scrollX, viewport.width),
      scrollInto(top, bottom, state.scrollY, viewport.height),
      viewport.width,
      viewport.height,
    );
  }

  /// Shows ticks 0–[ticks] and the keys [low]–[high], as far as the zoom
  /// allows. Rows keep their height while the keys fit.
  void fit(int ticks, {int? low, int? high}) {
    if (viewport.isEmpty) return;
    state = state.copyWith(
      pxPerTick: (viewport.width * 0.96 / math.max(1, ticks)).clamp(
        PianoRollView.minPxPerTick,
        PianoRollView.maxPxPerTick,
      ),
    );
    var y = state.scrollY;
    if (low != null && high != null) {
      final rows = high - low + 5; // two rows of air on both sides
      final kh = math
          .min(state.keyHeight, viewport.height / rows)
          .clamp(PianoRollView.minKeyHeight, PianoRollView.maxKeyHeight);
      state = state.copyWith(keyHeight: kh);
      y = (127.5 - (low + high) / 2) * kh - viewport.height / 2;
    }
    scrollTo(0, y, viewport.width, viewport.height);
  }

  void zoomY(double factor, double anchorY, double viewHeight) {
    final old = state.keyHeight;
    final next = (old * factor).clamp(PianoRollView.minKeyHeight, PianoRollView.maxKeyHeight);
    final row = (state.scrollY + anchorY) / old;
    final maxY = (128 * next - viewHeight).clamp(0.0, double.infinity);
    state = state.copyWith(keyHeight: next, scrollY: (row * next - anchorY).clamp(0.0, maxY));
  }
}
