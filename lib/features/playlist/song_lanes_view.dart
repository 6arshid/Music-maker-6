import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show MenuAnchor, MenuController;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/label_cache.dart';
import '../../design/still.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../piano_roll/note_tools.dart';
import '../transport/transport_state.dart';
import 'playlist_state.dart';

/// Height of one of the song's lanes (chords, lyrics, comments).
const double songLaneHeight = 18;

/// The three lanes of the song, in order.
enum SongLane { chords, lyrics, comments }

/// Height of all lanes together.
const double songLanesHeight = songLaneHeight * 3;

/// Whether the lanes are shown: the user's choice, else when the song
/// has anything in them.
bool lanesShown(PlaylistView v, Arrangement a) => v.lanes ?? a.hasLaneContent;

/// Who writes a comment on this computer.
String commentAuthor() {
  final env = Os.environment;
  return env['USERNAME'] ?? env['USER'] ?? '';
}

String _laneName(L10n l, SongLane lane) => switch (lane) {
  SongLane.chords => l.laneChords,
  SongLane.lyrics => l.laneLyrics,
  SongLane.comments => l.laneComments,
};

/// Names of the lanes, beside the track headers.
class SongLaneHeaders extends StatelessWidget {
  const SongLaneHeaders({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final lane in SongLane.values)
          Container(
            height: songLaneHeight,
            padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
            alignment: AlignmentDirectional.centerStart,
            decoration: BoxDecoration(
              color: c.surface1,
              border: Border(bottom: BorderSide(color: c.hairline)),
            ),
            child: Text(
              _laneName(l, lane),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.type.xs.copyWith(color: c.text2, fontSize: 10, height: 1.1),
            ),
          ),
      ],
    );
  }
}

/// One item of a lane, for hit testing.
typedef _Item = ({SongLane lane, int id, int tick, int length, String text});

/// The chord, lyrics and comment lanes over the tracks. Always
/// left-to-right like the rest of the playlist.
class SongLanes extends ConsumerStatefulWidget {
  const SongLanes({super.key});

  @override
  ConsumerState<SongLanes> createState() => _SongLanesState();
}

class _SongLanesState extends ConsumerState<SongLanes> {
  final _menu = MenuController();
  List<Mm6MenuEntry> _entries = const [];
  _Item? _drag;
  bool _resize = false;
  Offset _origin = Offset.zero;
  bool _moved = false;
  int _gesture = 0;
  Duration? _lastDownAt;
  Offset _lastDownPos = Offset.zero;

  PlaylistView get _v => ref.read(playlistProvider);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  Arrangement get _a => ref.read(projectProvider).arrangement;

  TextStyle _style(BuildContext context) =>
      context.type.xs.copyWith(fontSize: 10, color: context.colors.text1, height: 1.1);

  bool get _flats {
    // Chord names follow the first chord's key feel: flats when most
    // chords have flat roots in the flat-key set.
    final cs = _a.chords;
    if (cs.isEmpty) return false;
    final flat = cs.where((c) => const {1, 3, 6, 8, 10}.contains(c.root)).length;
    return flat * 2 > cs.length && keyUsesFlats(cs.first.root, cs.first.isMinor);
  }

  List<_Item> _items(SongLane lane) {
    final a = _a;
    final flats = _flats;
    return switch (lane) {
      SongLane.chords => [
        for (final c in a.chords) (lane: lane, id: c.id, tick: c.tick, length: c.length, text: c.name(flats: flats)),
      ],
      SongLane.lyrics => [
        for (final c in a.lyrics) (lane: lane, id: c.id, tick: c.tick, length: c.length, text: c.text),
      ],
      SongLane.comments => [for (final c in a.comments) (lane: lane, id: c.id, tick: c.tick, length: 0, text: c.text)],
    };
  }

  SongLane? _laneAt(double y) {
    final i = (y / songLaneHeight).floor();
    return i < 0 || i >= SongLane.values.length ? null : SongLane.values[i];
  }

  /// The item under [p] and whether [p] is on its right edge.
  (_Item, bool)? _hit(Offset p) {
    final lane = _laneAt(p.dy);
    if (lane == null) return null;
    final g = PlaylistGeometry(_v);
    final style = _style(context);
    for (final it in _items(lane).reversed) {
      final x0 = g.x(it.tick);
      final x1 = it.length > 0 ? g.x(it.tick + it.length) : x0 + math.min(160, labelPainter(it.text, style).width + 14);
      if (p.dx >= x0 - 2 && p.dx <= x1 + 2) return (it, it.length > 0 && p.dx >= x1 - 5);
    }
    return null;
  }

  int _grid() {
    final ts = ref.read(transportProvider);
    final v = _v;
    return v.snap == SnapMode.none ? 1 : math.max(1, playlistGrid(v.snap, ts));
  }

  int _tickAt(double x) => snapFloor(math.max(0, PlaylistGeometry(_v).tickAt(x)), _grid());

  int _bar() => ref.read(transportProvider).ticksPerBar;

  /// A sensible length for something new at [tick]: up to the next one in
  /// the lane, at most one bar.
  int _lengthAt(SongLane lane, int tick) {
    final next = _items(lane)
        .where((it) => it.tick > tick)
        .map((it) => it.tick)
        .fold<int?>(null, (m, t) => m == null ? t : math.min(m, t));
    final bar = _bar();
    return next == null ? bar : math.max(_grid(), math.min(bar, next - tick));
  }

  Future<void> _addAt(SongLane lane, int tick) async {
    final l = L10n.of(context);
    switch (lane) {
      case SongLane.chords:
        final text = await _askChord('');
        if (text == null || !mounted) return;
        final (root, q, bass) = parseChordSymbol(text)!;
        _pn.addChord(tick, _lengthAt(lane, tick), root, q, bass: bass);
      case SongLane.lyrics:
        final text = await _askText(l.lyricAddTitle, '');
        if (text == null || text.trim().isEmpty || !mounted) return;
        _pn.addLyric(tick, _lengthAt(lane, tick), text.trim());
      case SongLane.comments:
        final text = await _askText(l.commentAddTitle, '');
        if (text == null || text.trim().isEmpty || !mounted) return;
        _pn.addComment(tick, text.trim(), author: commentAuthor());
    }
  }

  Future<String?> _askText(String title, String initial) {
    final l = L10n.of(context);
    return showTextInputDialog(
      context,
      title: title,
      initial: initial,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
    );
  }

  Future<String?> _askChord(String initial) {
    final l = L10n.of(context);
    return showTextInputDialog(
      context,
      title: l.chordAddTitle,
      initial: initial,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
      textDirection: TextDirection.ltr,
      problem: (t) =>
          t.trim().isEmpty ? l.chordAddHelp : (parseChordSymbol(t) == null ? l.chordInvalid(t.trim()) : null),
    );
  }

  Future<void> _edit(_Item it) async {
    final l = L10n.of(context);
    switch (it.lane) {
      case SongLane.chords:
        final text = await _askChord(it.text);
        if (text == null || !mounted) return;
        final (root, q, bass) = parseChordSymbol(text)!;
        _pn.updateChord(it.id, (c) => c.copyWith(root: root, quality: q, bass: bass));
      case SongLane.lyrics:
        final text = await _askText(l.lyricAddTitle, it.text);
        if (text == null || !mounted) return;
        if (text.trim().isEmpty) {
          _pn.deleteLyric(it.id);
        } else {
          _pn.updateLyric(it.id, (c) => c.copyWith(text: text.trim()));
        }
      case SongLane.comments:
        final text = await _askText(l.commentAddTitle, it.text);
        if (text == null || text.trim().isEmpty || !mounted) return;
        _pn.updateComment(it.id, (c) => c.copyWith(text: text.trim()));
    }
  }

  Future<void> _reply(int id) async {
    final l = L10n.of(context);
    final text = await _askText(l.commentReply.replaceAll('…', ''), '');
    if (text == null || text.trim().isEmpty || !mounted) return;
    _pn.updateComment(
      id,
      (c) => c.copyWith(
        replies: List.unmodifiable([
          ...c.replies,
          CommentReply(text: text.trim(), author: commentAuthor(), at: DateTime.now().toUtc().toIso8601String()),
        ]),
      ),
    );
  }

  void _openMenu(Offset p) {
    final l = L10n.of(context);
    final lane = _laneAt(p.dy);
    if (lane == null) return;
    final hit = _hit(p);
    final tick = _tickAt(p.dx);
    final it = hit?.$1;
    final List<Mm6MenuEntry> entries;
    if (it == null) {
      entries = [
        Mm6MenuEntry(
          label: switch (lane) {
            SongLane.chords => l.laneAddChordHere,
            SongLane.lyrics => l.laneAddLyricHere,
            SongLane.comments => l.laneAddCommentHere,
          },
          onSelected: () => _addAt(lane, tick),
        ),
        if (lane == SongLane.chords)
          Mm6MenuEntry(
            label: l.chordClear,
            onSelected: _a.chords.isEmpty ? null : () => _pn.setChords(const [], label: l.chordClear),
          ),
      ];
    } else {
      switch (it.lane) {
        case SongLane.chords:
          entries = [
            Mm6MenuEntry(label: l.chordEdit, onSelected: () => _edit(it)),
            Mm6MenuEntry(label: l.chordDelete, onSelected: () => _pn.deleteChord(it.id)),
            Mm6MenuEntry(
              label: l.chordClear,
              onSelected: () => _pn.setChords(const [], label: l.chordClear),
            ),
          ];
        case SongLane.lyrics:
          entries = [
            Mm6MenuEntry(label: l.lyricEdit, onSelected: () => _edit(it)),
            Mm6MenuEntry(label: l.lyricDelete, onSelected: () => _pn.deleteLyric(it.id)),
          ];
        case SongLane.comments:
          final c = _a.comments.firstWhere((c) => c.id == it.id);
          entries = [
            Mm6MenuEntry(label: l.commentEdit, onSelected: () => _edit(it)),
            Mm6MenuEntry(label: l.commentReply, onSelected: () => _reply(it.id)),
            Mm6MenuEntry(
              label: c.resolved ? l.commentReopen : l.commentResolve,
              onSelected: () => _pn.updateComment(it.id, (x) => x.copyWith(resolved: !x.resolved)),
            ),
            Mm6MenuEntry(label: l.commentDelete, onSelected: () => _pn.deleteComment(it.id)),
          ];
      }
    }
    setState(() => _entries = entries);
    _menu.open(position: p);
  }

  void _onDown(PointerDownEvent e) {
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    final p = e.localPosition;
    if (e.buttons & kSecondaryMouseButton != 0) {
      _openMenu(p);
      return;
    }
    if (e.buttons & kPrimaryMouseButton == 0) return;
    final last = _lastDownAt;
    final isDouble =
        last != null && e.timeStamp - last < const Duration(milliseconds: 350) && (p - _lastDownPos).distance < 6;
    _lastDownAt = isDouble ? null : e.timeStamp;
    _lastDownPos = p;
    final hit = _hit(p);
    if (isDouble) {
      _drag = null;
      final lane = _laneAt(p.dy);
      if (hit != null) {
        _edit(hit.$1);
      } else if (lane != null) {
        _addAt(lane, _tickAt(p.dx));
      }
      return;
    }
    _gesture++;
    _drag = hit?.$1;
    _resize = hit?.$2 ?? false;
    _origin = p;
    _moved = false;
  }

  void _onMove(PointerMoveEvent e) {
    final it = _drag;
    if (it == null) return;
    final p = e.localPosition;
    if (!_moved && (p.dx - _origin.dx).abs() < 4) return;
    _moved = true;
    final grid = _grid();
    final d = ((p.dx - _origin.dx) / _v.pxPerTick).round();
    final key = 'lane:$_gesture';
    if (_resize) {
      final length = math.max(grid, snapRound(it.length + d, grid));
      switch (it.lane) {
        case SongLane.chords:
          _pn.updateChord(it.id, (c) => c.copyWith(length: length), mergeKey: key);
        case SongLane.lyrics:
          _pn.updateLyric(it.id, (c) => c.copyWith(length: length), mergeKey: key);
        case SongLane.comments:
          break;
      }
      return;
    }
    final tick = math.max(0, snapRound(it.tick + d, grid));
    switch (it.lane) {
      case SongLane.chords:
        _pn.updateChord(it.id, (c) => c.copyWith(tick: tick), mergeKey: key);
      case SongLane.lyrics:
        _pn.updateLyric(it.id, (c) => c.copyWith(tick: tick), mergeKey: key);
      case SongLane.comments:
        _pn.updateComment(it.id, (c) => c.copyWith(tick: tick), mergeKey: key);
    }
  }

  void _onUp(PointerEvent e) {
    if (_drag != null && !_moved && e is PointerUpEvent) {
      ref.read(transportProvider.notifier).locateSong(_drag!.tick);
    }
    _drag = null;
    _pn.seal();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final v = ref.watch(playlistProvider);
    final a = ref.watch(projectProvider.select((p) => p.arrangement));
    final s = ref.watch(settingsProvider);
    return MenuAnchor(
      controller: _menu,
      menuChildren: buildMenuEntries(context, _entries),
      child: Hint(
        message: l.laneHint,
        child: Listener(
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onUp,
          child: ClipRect(
            child: Still(
              child: CustomPaint(
                size: Size.infinite,
                painter: SongLanesPainter(
                  view: v,
                  chords: a.chords,
                  lyrics: a.lyrics,
                  comments: a.comments,
                  colors: c,
                  style: _style(context),
                  dimStyle: _style(context).copyWith(color: c.text3),
                  flats: _flats,
                  shellRtl: s.shellDirection == TextDirection.rtl,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the chord, lyrics and comment lanes.
class SongLanesPainter extends CustomPainter {
  SongLanesPainter({
    required this.view,
    required this.chords,
    required this.lyrics,
    required this.comments,
    required this.colors,
    required this.style,
    required this.dimStyle,
    required this.flats,
    required this.shellRtl,
  });

  final PlaylistView view;
  final List<ChordEvent> chords;
  final List<LyricLine> lyrics;
  final List<TimelineComment> comments;
  final Mm6Colors colors;
  final TextStyle style;
  final TextStyle dimStyle;
  final bool flats;
  final bool shellRtl;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final g = PlaylistGeometry(view);
    final w = size.width;
    final bg = Paint()..color = c.surface1;
    final line = Paint()
      ..color = c.hairline
      ..strokeWidth = 1;
    canvas.drawRect(Offset.zero & size, bg);
    for (var i = 1; i <= 3; i++) {
      final y = i * songLaneHeight - 0.5;
      canvas.drawLine(Offset(0, y), Offset(w, y), line);
    }
    final block = Paint()..color = c.surface3;
    final edge = Paint()..color = c.accentText;

    void span(int lane, int tick, int length, String text, TextStyle st) {
      final x0 = g.x(tick);
      final x1 = g.x(tick + length);
      if (x1 < 0 || x0 > w) return;
      final top = lane * songLaneHeight + 2;
      final bottom = top + songLaneHeight - 5;
      canvas
        ..drawRect(Rect.fromLTRB(x0 + 1, top, x1 - 1, bottom), block)
        ..drawRect(Rect.fromLTRB(x0, top, x0 + 2, bottom), edge);
      final room = x1 - x0 - 8;
      if (room < 8) return;
      final tp = labelPainter(text, st, maxWidth: room);
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(x0 + 4, top, x1 - 2, bottom));
      tp.paint(canvas, Offset(x0 + 5, top + (bottom - top - tp.height) / 2));
      canvas.restore();
    }

    for (final ch in chords) {
      span(0, ch.tick, ch.length, ch.name(flats: flats), style);
    }
    for (final ly in lyrics) {
      span(1, ly.tick, ly.length, ly.text, style);
    }
    final flag = Paint()..color = c.accent;
    final done = Paint()..color = c.text3;
    for (final cm in comments) {
      final x = g.x(cm.tick);
      if (x > w || x < -200) continue;
      final top = 2 * songLaneHeight + 2;
      final bottom = top + songLaneHeight - 5;
      final st = cm.resolved ? dimStyle : style;
      final text = cm.replies.isEmpty ? cm.text : '${cm.text}  (${cm.replies.length})';
      final tp = labelPainter(text, st, maxWidth: 150);
      canvas
        ..drawRect(Rect.fromLTRB(x, top, x + tp.width + 12, bottom), block)
        ..drawRect(Rect.fromLTRB(x, top, x + 4, bottom), cm.resolved ? done : flag);
      tp.paint(canvas, Offset(x + 7, top + (bottom - top - tp.height) / 2));
    }
  }

  @override
  bool shouldRepaint(SongLanesPainter old) =>
      old.view.pxPerTick != view.pxPerTick ||
      old.view.scrollX != view.scrollX ||
      !identical(old.chords, chords) ||
      !identical(old.lyrics, lyrics) ||
      !identical(old.comments, comments) ||
      old.colors != colors ||
      old.style != style ||
      old.flats != flats;
}
