import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../model/project.dart';
import '../piano_roll/note_tools.dart';
import '../../core/scrolling.dart';
import '../transport/transport_state.dart';

enum PlaylistTool { draw, paint, select, slice, erase }

/// View state of the playlist (not part of the project, not undoable).
@immutable
class PlaylistView {
  const PlaylistView({
    this.tool = PlaylistTool.draw,
    this.snap = SnapMode.bar,
    this.pxPerTick = 0.02,
    this.trackHeight = 44,
    this.scrollX = 0,
    this.scrollY = 0,
    this.selection = const {},
    this.follow = true,
    this.audioSource,
    this.audioFiles = const [],
    this.lanes,
  });

  final PlaylistTool tool;
  final SnapMode snap;

  /// Horizontal zoom.
  final double pxPerTick;

  /// Row height (vertical zoom).
  final double trackHeight;
  final double scrollX;
  final double scrollY;

  /// Selected clip ids. May hold ids of clips removed since (undo); users
  /// of the selection check against the project.
  final Set<int> selection;

  /// Scroll with the play position.
  final bool follow;

  /// What a click on an empty spot places: this audio file (sample id),
  /// or the current pattern when null.
  final String? audioSource;

  /// Audio files offered in the source menu, most recent first.
  final List<String> audioFiles;

  /// Chord, lyrics and comment lanes shown (true), hidden (false), or
  /// shown when the song has something in them (null).
  final bool? lanes;

  static const minPxPerTick = 0.001;
  static const maxPxPerTick = 0.6;
  static const minTrackHeight = 22.0;
  static const maxTrackHeight = 140.0;

  /// Empty rows shown under the last track; placing a clip there adds
  /// tracks.
  static const spareRows = 4;

  PlaylistView copyWith({
    PlaylistTool? tool,
    SnapMode? snap,
    double? pxPerTick,
    double? trackHeight,
    double? scrollX,
    double? scrollY,
    Set<int>? selection,
    bool? follow,
    String? audioSource,
    bool clearAudioSource = false,
    List<String>? audioFiles,
    bool? lanes,
  }) => PlaylistView(
    tool: tool ?? this.tool,
    snap: snap ?? this.snap,
    pxPerTick: pxPerTick ?? this.pxPerTick,
    trackHeight: trackHeight ?? this.trackHeight,
    scrollX: scrollX ?? this.scrollX,
    scrollY: scrollY ?? this.scrollY,
    selection: selection ?? this.selection,
    follow: follow ?? this.follow,
    audioSource: clearAudioSource ? null : (audioSource ?? this.audioSource),
    audioFiles: audioFiles ?? this.audioFiles,
    lanes: lanes ?? this.lanes,
  );
}

final playlistProvider = NotifierProvider<PlaylistNotifier, PlaylistView>(PlaylistNotifier.new);

class PlaylistNotifier extends Notifier<PlaylistView> {
  @override
  PlaylistView build() => const PlaylistView();

  /// Size of the clip grid on the screen (kept by the widget).
  Size viewport = Size.zero;

  void set(PlaylistView Function(PlaylistView) f) => state = f(state);

  void select(Iterable<int> ids) => state = state.copyWith(selection: Set.unmodifiable(ids));

  void clearSelection() {
    if (state.selection.isNotEmpty) select(const []);
  }

  /// Scrolls, keeping the view inside the content ([maxY] is the content
  /// height minus the viewport height).
  void scrollTo(double x, double y, {double maxY = double.infinity}) {
    final nx = math.max(0.0, x);
    final ny = math.min(math.max(0.0, y), math.max(0.0, maxY));
    if (nx != state.scrollX || ny != state.scrollY) state = state.copyWith(scrollX: nx, scrollY: ny);
  }

  /// Horizontal zoom keeping the tick under [anchorX] in place.
  void zoomX(double factor, double anchorX) {
    final old = state.pxPerTick;
    final next = (old * factor).clamp(PlaylistView.minPxPerTick, PlaylistView.maxPxPerTick);
    final tick = (state.scrollX + anchorX) / old;
    state = state.copyWith(pxPerTick: next, scrollX: math.max(0.0, tick * next - anchorX));
  }

  /// Zoom from a key or a button: see [zoomAnchor].
  void zoomStep(double factor, {int? at}) =>
      zoomX(factor, zoomAnchor(at: at, pxPerTick: state.pxPerTick, scrollX: state.scrollX, width: viewport.width));

  /// Scrolls just far enough to show ticks [from, to) on rows
  /// [top]–[bottom].
  void reveal(int from, int to, int top, int bottom) {
    if (viewport.isEmpty) return;
    final px = state.pxPerTick;
    final h = state.trackHeight;
    state = state.copyWith(
      scrollX: scrollInto(from * px, to * px, state.scrollX, viewport.width),
      scrollY: scrollInto(top * h, (bottom + 1) * h, state.scrollY, viewport.height, air: 0),
    );
  }

  /// Shows ticks 0–[ticks] and the first [rows] rows, as far as the zoom
  /// allows. Rows keep their height while they fit.
  void fit(int ticks, int rows) {
    if (viewport.isEmpty) return;
    final height = math.min(state.trackHeight, viewport.height / math.max(1, rows));
    state = state.copyWith(
      // A little air after the end.
      pxPerTick: (viewport.width * 0.96 / math.max(1, ticks)).clamp(
        PlaylistView.minPxPerTick,
        PlaylistView.maxPxPerTick,
      ),
      trackHeight: height.clamp(PlaylistView.minTrackHeight, PlaylistView.maxTrackHeight),
      scrollX: 0,
      scrollY: 0,
    );
  }

  /// Row height zoom keeping the row under [anchorY] in place.
  void zoomY(double factor, double anchorY) {
    final old = state.trackHeight;
    final next = (old * factor).clamp(PlaylistView.minTrackHeight, PlaylistView.maxTrackHeight);
    final row = (state.scrollY + anchorY) / old;
    state = state.copyWith(trackHeight: next, scrollY: math.max(0.0, row * next - anchorY));
  }

  /// Places [sampleId] from now on (and lists it in the source menu).
  void useAudio(String sampleId) => state = state.copyWith(
    audioSource: sampleId,
    audioFiles: List.unmodifiable([sampleId, ...state.audioFiles.where((id) => id != sampleId)]),
  );

  /// Places the current pattern from now on.
  void usePatterns() {
    if (state.audioSource != null) state = state.copyWith(clearAudioSource: true);
  }
}

/// Grid size in ticks; bar and beat follow the time signature.
int playlistGrid(SnapMode m, TransportState ts) => switch (m) {
  SnapMode.bar => ts.ticksPerBar,
  SnapMode.beat => ts.ticksPerBeat,
  _ => m.ticks,
};

/// Rounds up to the grid.
int snapCeil(int tick, int grid) => grid <= 1 ? tick : ((tick + grid - 1) ~/ grid) * grid;

/// Maps between ticks/rows and pixels for the current view.
class PlaylistGeometry {
  const PlaylistGeometry(this.v);
  final PlaylistView v;

  double x(num tick) => tick * v.pxPerTick - v.scrollX;
  double y(int row) => row * v.trackHeight - v.scrollY;
  double tickAtD(double px) => (px + v.scrollX) / v.pxPerTick;
  int tickAt(double px) => tickAtD(px).floor();
  int rowAt(double py) => ((py + v.scrollY) / v.trackHeight).floor();

  Rect clipRect(Clip c, int row) =>
      Rect.fromLTWH(x(c.start), y(row), math.max(2.0, c.length * v.pxPerTick), v.trackHeight);
}

/// A clip's color: its own palette index, else its track's.
Color clipColor(Mm6Colors c, Clip clip, Track? track) =>
    c.paletteAt(clip.color >= 0 ? clip.color : (track?.color ?? 0));

/// The channel ids in the order of the rack.
class ChannelOrder {
  ChannelOrder(this.ids);
  final List<int> ids;

  /// Tells orders apart.
  late final int key = Object.hashAll(ids);
}

/// Note rectangles of a pattern for clip previews: starts and lengths in
/// pattern ticks, rows normalized to 0..1. A pattern with one channel is
/// drawn by pitch; with several channels, one lane per channel.
class PatternPreview {
  PatternPreview._(this.channelsKey, this.starts, this.lengths, this.tops, this.height);

  final int channelsKey;
  final Int32List starts;
  final Int32List lengths;
  final Float32List tops;
  final double height;

  int get length => starts.length;

  static final _cache = Expando<PatternPreview>('pattern-preview');

  /// The preview of [p] for channels in this [order] (cached per pattern
  /// instance; patterns are immutable).
  static PatternPreview of(Pattern p, ChannelOrder order) {
    final key = order.key;
    final cached = _cache[p];
    if (cached != null && cached.channelsKey == key) return cached;
    final used = [
      for (final id in order.ids)
        if (p.notesOf(id).isNotEmpty) id,
    ];
    final count = used.fold(0, (n, id) => n + p.notesOf(id).length);
    final starts = Int32List(count);
    final lengths = Int32List(count);
    final tops = Float32List(count);
    var height = 1.0;
    var i = 0;
    if (used.length == 1) {
      final notes = p.notesOf(used.first);
      var lo = 127;
      var hi = 0;
      for (final n in notes) {
        lo = math.min(lo, n.key);
        hi = math.max(hi, n.key);
      }
      // At least an octave of range so single notes stay thin.
      final span = math.max(12, hi - lo + 1);
      final top = hi + (span - (hi - lo + 1)) ~/ 2;
      height = 1 / span;
      for (final n in notes) {
        starts[i] = n.start;
        lengths[i] = n.length;
        tops[i] = (top - n.key) / span;
        i++;
      }
    } else if (used.isNotEmpty) {
      height = 1 / used.length;
      for (var lane = 0; lane < used.length; lane++) {
        for (final n in p.notesOf(used[lane])) {
          starts[i] = n.start;
          lengths[i] = n.length;
          tops[i] = lane * height;
          i++;
        }
      }
    }
    return _cache[p] = PatternPreview._(key, starts, lengths, tops, height);
  }
}
