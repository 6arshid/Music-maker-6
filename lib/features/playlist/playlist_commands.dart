import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../piano_roll/note_tools.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/editor_commands.dart';
import '../transport/transport_state.dart';
import '../workspace/spoken_names.dart';
import 'playlist_state.dart';

/// The playlist's commands.
class PlaylistCommands implements EditorCommands {
  PlaylistCommands(this.ref, this.l);

  final WidgetRef ref;
  final L10n l;

  PlaylistView get _v => ref.read(playlistProvider);
  PlaylistNotifier get _vn => ref.read(playlistProvider.notifier);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  Arrangement get _arr => ref.read(projectProvider).arrangement;
  TransportState get _ts => ref.read(transportProvider);
  AppNotice get _notice => ref.read(appNoticeProvider.notifier);
  int get _grid => playlistGrid(_v.snap, _ts);

  /// The selected clips that (still) exist.
  List<Clip> get selected {
    final sel = _v.selection;
    if (sel.isEmpty) return const [];
    return [
      for (final c in _arr.clips)
        if (sel.contains(c.id)) c,
    ];
  }

  Map<int, int> get _rowOf => {for (var i = 0; i < _arr.tracks.length; i++) _arr.tracks[i].id: i};

  static const _tools = {
    AppCommand.toolDraw: PlaylistTool.draw,
    AppCommand.toolPaint: PlaylistTool.paint,
    AppCommand.toolSelect: PlaylistTool.select,
    AppCommand.toolErase: PlaylistTool.erase,
    AppCommand.toolSlice: PlaylistTool.slice,
  };

  @override
  bool can(AppCommand c) => switch (c) {
    AppCommand.cut ||
    AppCommand.copy ||
    AppCommand.duplicate ||
    AppCommand.delete ||
    AppCommand.muteClips => selected.isNotEmpty,
    AppCommand.paste => ref.read(clipboardProvider) is CopiedClips,
    AppCommand.selectAll ||
    AppCommand.selectNext ||
    AppCommand.selectPrevious ||
    AppCommand.splitClips ||
    AppCommand.zoomFit => _arr.clips.isNotEmpty,
    AppCommand.zoomIn || AppCommand.zoomOut || AppCommand.addMarker => true,
    _ => _tools.containsKey(c),
  };

  @override
  void run(AppCommand c) {
    switch (c) {
      case AppCommand.cut:
        if (_copy()) deleteSelected(label: l.histCutClips);
      case AppCommand.copy:
        _copy();
      case AppCommand.paste:
        paste();
      case AppCommand.duplicate:
        final clips = selected;
        final rowOf = _rowOf;
        _add(clips, [for (final x in clips) rowOf[x.trackId] ?? 0], label: l.histDuplicateClips);
      case AppCommand.delete:
        deleteSelected();
      case AppCommand.selectAll:
        _vn.select(_arr.clips.map((x) => x.id));
        saySelected();
      case AppCommand.selectNext:
        _selectBeside(1);
      case AppCommand.selectPrevious:
        _selectBeside(-1);
      case AppCommand.splitClips:
        _split();
      case AppCommand.muteClips:
        final clips = selected;
        _pn.setClipsMuted(clips.map((x) => x.id), !clips.every((x) => x.muted));
        saySelected();
      case AppCommand.addMarker:
        addMarker();
      case AppCommand.zoomIn:
        _vn.zoomStep(1.25, at: _anchor);
      case AppCommand.zoomOut:
        _vn.zoomStep(1 / 1.25, at: _anchor);
      case AppCommand.zoomFit:
        _fit();
      default:
        if (_tools[c] case final tool?) _vn.set((v) => v.copyWith(tool: tool));
    }
  }

  /// Tells a screen reader what is selected now.
  void saySelected() {
    final clips = selected;
    if (clips.isNotEmpty) say(ref, SpokenNames.of(ref, l).clips(clips, ref.read(projectProvider)));
  }

  void deleteSelected({String? label}) {
    final ids = [for (final c in selected) c.id];
    if (ids.isEmpty) return;
    say(ref, label ?? l.histDeleteClips);
    _pn.deleteClips(ids, label: label);
    _vn.clearSelection();
  }

  bool _copy() {
    final clips = selected;
    if (clips.isEmpty) return false;
    final rowOf = _rowOf;
    ref
        .read(clipboardProvider.notifier)
        .put(CopiedClips(clips, [for (final c in clips) rowOf[c.trackId] ?? 0], generation: _pn.generation));
    _notice.show(l.copiedClips(ref.read(settingsProvider).uiDigits('${clips.length}')), lasting: AppNotice.brief);
    return true;
  }

  /// Puts the copied clips in: from tick [at] and track row [row] on, or
  /// where a key press puts them (see [_pastePoint]).
  void paste({int? at, int? row}) {
    switch (ref.read(clipboardProvider)) {
      case null:
        _notice.show(l.pasteNothing);
      case CopiedNotes():
        _notice.show(l.pasteNeedsClips);
      case CopiedClips(:final generation) when generation != _pn.generation:
        _notice.warn(l.pasteOtherProject);
      case CopiedClips(:final clips, :final rows):
        // A pattern may have been deleted since.
        final project = ref.read(projectProvider);
        final ok = [
          for (final (i, c) in clips.indexed)
            if (!c.isPattern || project.patternById(c.patternId) != null) i,
        ];
        if (ok.isEmpty) return;
        final down = row == null ? 0 : row - ok.map((i) => rows[i]).reduce(math.min);
        _add(
          [for (final i in ok) clips[i]],
          [for (final i in ok) rows[i] + down],
          label: l.histPasteClips,
          at: at ?? _pastePoint(),
        );
    }
  }

  /// Where a paste goes: the play position, if the user has put it
  /// somewhere; else (it is at the start, or on the move) null = where the
  /// clips were.
  int? _pastePoint() {
    if (!_ts.songMode || _ts.playing) return null;
    final at = ref.read(playheadProvider).round();
    return at > 0 ? at : null;
  }

  void _add(List<Clip> clips, List<int> rows, {required String label, int? at}) {
    if (clips.isEmpty) return;
    final rowOf = _rowOf;
    final from = clips.map((c) => c.start).reduce(math.min);
    final to = clips.map((c) => c.end).reduce(math.max);
    final have = _arr.clips;
    final by = placeClips(
      have,
      [for (final c in have) rowOf[c.trackId] ?? -1],
      clips,
      rows,
      by: at == null ? 0 : at - from,
      span: snapCeil(to - from, _grid),
    );
    final ids = _pn.addClips([for (final c in clips) c.copyWith(start: c.start + by)], rows, label: label);
    _vn
      ..select(ids)
      ..reveal(from + by, to + by, rows.reduce(math.min), rows.reduce(math.max));
    saySelected();
  }

  /// Scrolls to the selected clips.
  void revealSelected() {
    final clips = selected;
    if (clips.isEmpty) return;
    final rowOf = _rowOf;
    final rows = clips.map((c) => rowOf[c.trackId] ?? 0);
    _vn.reveal(
      clips.map((c) => c.start).reduce(math.min),
      clips.map((c) => c.end).reduce(math.max),
      rows.reduce(math.min),
      rows.reduce(math.max),
    );
  }

  void _selectBeside(int dir) {
    final rowOf = _rowOf;
    final clips = [..._arr.clips]
      ..sort((a, b) {
        final c = a.start.compareTo(b.start);
        return c != 0 ? c : (rowOf[a.trackId] ?? 0).compareTo(rowOf[b.trackId] ?? 0);
      });
    if (clips.isEmpty) return;
    final sel = _v.selection;
    bool chosen(Clip c) => sel.contains(c.id);
    final at = dir > 0 ? clips.lastIndexWhere(chosen) : clips.indexWhere(chosen);
    final next = clips[at < 0 ? (dir > 0 ? 0 : clips.length - 1) : (at + dir).clamp(0, clips.length - 1)];
    final row = rowOf[next.trackId] ?? 0;
    _vn
      ..select([next.id])
      ..reveal(next.start, next.end, row, row);
    saySelected();
  }

  /// Cuts the selected clips at the play position; with none of them under
  /// it, all clips there.
  void _split() {
    final at = _ts.songMode ? ref.read(playheadProvider).round() : -1;
    bool under(Clip c) => c.start < at && c.end > at;
    final some = selected.where(under).toList();
    final clips = some.isEmpty ? _arr.clips.where(under).toList() : some;
    if (clips.isEmpty) {
      _notice.show(l.splitNothing);
      return;
    }
    _pn.splitClips([for (final c in clips) c.id], at, tempo: _ts.tempo);
  }

  /// Adds a marker at the play position (on the beat). In pattern mode the
  /// song has none: at the first bar in view.
  void addMarker() {
    final ts = _ts;
    final at = ts.songMode
        ? snapFloor(math.max(0, ref.read(playheadProvider).floor()), ts.ticksPerBeat)
        : snapCeil(PlaylistGeometry(_v).tickAt(0), ts.ticksPerBar);
    _pn.addMarker(at);
  }

  int? get _anchor {
    final clips = selected;
    return clips.isEmpty ? null : clips.map((c) => c.start).reduce(math.min);
  }

  void _fit() {
    final a = _arr;
    if (a.clips.isEmpty) return;
    final rowOf = _rowOf;
    _vn.fit(snapCeil(a.end, _ts.ticksPerBar), a.clips.map((c) => rowOf[c.trackId] ?? 0).reduce(math.max) + 1);
  }
}
