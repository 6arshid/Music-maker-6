import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show MenuAnchor, MenuController;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../analysis/audio_tools_dialog.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/values.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/ltr_editor.dart';
import '../../design/shape_batch.dart' show pixelOf;
import '../../design/spoken.dart';
import '../../design/still.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/arrange_tools.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../model/sections.dart';
import '../automation/automation_editor.dart';
import '../automation/automation_state.dart' show midiLearnProvider;
import '../browser/browser_actions.dart';
import '../browser/browser_drop.dart';
import '../browser/browser_model.dart';
import '../channel_rack/channel_rack.dart' show pickAndLoadSample;
import '../channel_rack/rack_state.dart';
import '../mixer/mixer_state.dart' show insertName;
import '../narration/narration_prefs.dart';
import '../piano_roll/note_tools.dart';
import '../piano_roll/piano_roll.dart' show ZoomButtons, snapLabel;
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../transport/play_clock.dart';
import '../transport/transport_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/spoken_names.dart';
import '../workspace/workspace_state.dart';
import 'audio_clip_window.dart';
import 'comp_dialog.dart';
import 'playlist_commands.dart';
import 'playlist_painters.dart';
import 'playlist_state.dart';
import 'song_lanes_view.dart';
import 'waveform_cache.dart';

const double _headerWidth = 168;
const double _rulerHeight = 32;

/// The playlist: tracks of pattern and audio clips that make the song.
/// Always left-to-right, also in the Persian UI.
class Playlist extends StatelessWidget {
  const Playlist({super.key});

  @override
  Widget build(BuildContext context) => LtrEditor(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Toolbar(),
        Container(height: 1, color: context.colors.hairline),
        const Expanded(child: PlaylistBody()),
      ],
    ),
  );
}

/// Display name of an audio source.
String audioSourceName(L10n l, EngineApi engine, String sampleId) =>
    builtinSoundName(l, sampleId) ?? engine.sampleInfo(sampleId)?.name ?? sampleId.split(RegExp(r'[\\/]')).last;

/// Picks an audio file, loads it and makes it the playlist's source.
Future<void> importAudioToPlaylist(BuildContext context, WidgetRef ref) async {
  final info = await pickAndLoadSample(context, ref);
  if (info == null) return;
  ref.read(waveformCacheProvider).evict(info.id);
  ref.read(playlistProvider.notifier).useAudio(info.id);
}

class _Toolbar extends ConsumerWidget {
  const _Toolbar();

  List<Mm6MenuEntry> _sourceMenu(BuildContext context, WidgetRef ref, L10n l) {
    final p = ref.read(projectProvider);
    final v = ref.read(playlistProvider);
    final vn = ref.read(playlistProvider.notifier);
    final pn = ref.read(projectProvider.notifier);
    final engine = ref.read(engineApiProvider);
    final files = <String>{
      ...v.audioFiles,
      for (final c in p.arrangement.clips)
        if (c.sampleId != null && !c.sampleId!.startsWith('builtin:')) c.sampleId!,
    };
    return [
      Mm6MenuEntry(
        label: l.plSourcePatterns,
        children: [
          for (final pat in p.patterns)
            Mm6MenuEntry(
              label: pat.name,
              checked: v.audioSource == null && pat.id == p.pattern.id,
              onSelected: () {
                pn.selectPatternById(pat.id);
                vn.usePatterns();
              },
            ),
        ],
      ),
      Mm6MenuEntry(
        label: l.plSourceAudio,
        children: [
          for (final id in files)
            Mm6MenuEntry(
              label: audioSourceName(l, engine, id),
              checked: v.audioSource == id,
              onSelected: () => vn.useAudio(id),
            ),
          for (final b in engine.builtinSounds())
            Mm6MenuEntry(
              label: audioSourceName(l, engine, b.id),
              checked: v.audioSource == b.id,
              onSelected: () => vn.useAudio(b.id),
            ),
        ],
      ),
      Mm6MenuEntry(label: l.plImportAudio, onSelected: () => importAudioToPlaylist(context, ref)),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final v = ref.watch(playlistProvider);
    final vn = ref.read(playlistProvider.notifier);
    final pn = ref.read(projectProvider.notifier);
    final pattern = ref.watch(projectProvider.select((p) => p.pattern));
    final source = v.audioSource == null
        ? pattern.name
        : audioSourceName(l, ref.read(engineApiProvider), v.audioSource!);
    final keys = ref.watch(shortcutsProvider);
    final commands = PlaylistCommands(ref, l);
    final lanes = lanesShown(v, ref.watch(projectProvider.select((p) => p.arrangement)));
    Widget gap([double w = Sp.x2]) => SizedBox(width: w);
    return SizedBox(
      height: 34,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: 4),
        child: Row(
          children: [
            Mm6Segmented<PlaylistTool>(
              options: [
                (PlaylistTool.draw, l.plToolDraw),
                (PlaylistTool.paint, l.plToolPaint),
                (PlaylistTool.select, l.plToolSelect),
                (PlaylistTool.slice, l.plToolSlice),
                (PlaylistTool.erase, l.plToolErase),
              ],
              value: v.tool,
              hint: keys.hint(l, l.plToolHint, const [
                AppCommand.toolDraw,
                AppCommand.toolPaint,
                AppCommand.toolSelect,
                AppCommand.toolSlice,
                AppCommand.toolErase,
              ]),
              onChanged: (t) => vn.set((x) => x.copyWith(tool: t)),
            ),
            gap(),
            Mm6Dropdown<SnapMode>(
              width: 96,
              value: v.snap,
              hint: l.plSnapHint,
              semanticLabel: l.nameSnap,
              options: [for (final m in SnapMode.values) (m, snapLabel(l, m))],
              onChanged: (m) => vn.set((x) => x.copyWith(snap: m)),
            ),
            gap(),
            Mm6MenuButton(
              icon: v.audioSource == null ? Mm6Icons.pattern : Mm6Icons.waveform,
              label: source,
              hint: l.plSourceHint,
              minWidth: 120,
              entries: () => _sourceMenu(context, ref, l),
            ),
            gap(),
            Mm6Button(
              icon: Mm6Icons.plus,
              iconSize: 14,
              label: l.plAddTrack,
              dense: true,
              hint: l.plAddTrackHint,
              onPressed: () => pn.addTrack(),
            ),
            gap(Sp.x1),
            Mm6Button(
              icon: Mm6Icons.plus,
              iconSize: 14,
              label: l.plAddMarker,
              dense: true,
              hint: keys.hint(l, l.plAddMarkerHint, const [AppCommand.addMarker]),
              onPressed: commands.addMarker,
            ),
            gap(),
            Mm6Button(
              label: l.plFollow,
              dense: true,
              selected: v.follow,
              hint: l.plFollowHint,
              onPressed: () => vn.set((x) => x.copyWith(follow: !x.follow)),
            ),
            gap(Sp.x1),
            Mm6Button(
              label: l.plLanes,
              dense: true,
              selected: lanes,
              hint: l.plLanesHint,
              onPressed: () => vn.set((x) => x.copyWith(lanes: !lanes)),
            ),
            gap(),
            ZoomButtons(onPressed: commands.run),
          ],
        ),
      ),
    );
  }
}

/// Track headers, ruler and the clip grid.
class PlaylistBody extends ConsumerStatefulWidget {
  const PlaylistBody({super.key});

  @override
  ConsumerState<PlaylistBody> createState() => _PlaylistBodyState();
}

enum _Drag { none, move, trimStart, trimEnd, stretch, fadeIn, fadeOut, marquee, paint, slice, erase, pan }

enum _Zone { body, left, right, fadeIn, fadeOut }

class _Hit {
  const _Hit(this.clip, this.row, this.zone);
  final Clip clip;
  final int row;
  final _Zone zone;
}

class _PlaylistBodyState extends ConsumerState<PlaylistBody> with KeyMenu {
  late final _focus = ref.read(panelFocusProvider.notifier).nodeOf(PanelId.playlist);
  final _menu = MenuController();
  List<Mm6MenuEntry> _menuEntries = const [];
  bool _menuByKey = false;

  _Drag _drag = _Drag.none;
  Offset _origin = Offset.zero;
  int _gesture = 0;

  /// The dragged clips as they were when the drag started, and their rows.
  List<Clip> _group = const [];
  Map<int, int> _rows = const {};
  Clip? _anchor;
  (int, int)? _lastDelta;
  bool _copyPending = false;
  bool _copying = false;
  bool _placing = false;
  Offset? _marqueeEnd;
  Set<int> _baseSelection = const {};
  SliceLine? _slice;
  Clip? _paintTemplate;
  int _paintRow = 0;
  int _paintStart = 0;
  int _paintK = 0;
  Offset _panScroll = Offset.zero;
  Duration? _lastDownAt;
  Offset _lastDownPos = Offset.zero;
  int? _lastDownClip;
  MouseCursor _cursor = SystemMouseCursors.basic;

  /// Where the clip of a browser sound hovering over the grid would go.
  Rect? _dropGhost;

  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  PlaylistNotifier get _vn => ref.read(playlistProvider.notifier);
  PlaylistView get _v => ref.read(playlistProvider);
  Project get _project => ref.read(projectProvider);
  Arrangement get _arr => _project.arrangement;
  TransportState get _ts => ref.read(transportProvider);
  PlaylistGeometry get _geo => PlaylistGeometry(_v);
  int get _grid => playlistGrid(_v.snap, _ts);
  Object get _key => 'pl:$_gesture';
  L10n get _l => L10n.of(context);
  PlaylistCommands get _commands => PlaylistCommands(ref, _l);

  double get _maxScrollY =>
      math.max(0.0, (_arr.tracks.length + PlaylistView.spareRows) * _v.trackHeight - _vn.viewport.height);

  int _snap(int tick) => _grid > 1 ? snapRound(tick, _grid) : tick;

  Map<int, int> _rowOf() => {for (var i = 0; i < _arr.tracks.length; i++) _arr.tracks[i].id: i};

  int _patternLength(Clip c) => c.isPattern ? _project.patternById(c.patternId)?.lengthTicks ?? 0 : 0;

  /// The clip under [p] and the part of it that was hit.
  _Hit? _hit(Offset p) {
    final v = _v;
    final g = PlaylistGeometry(v);
    final a = _arr;
    final row = g.rowAt(p.dy);
    if (row < 0 || row >= a.tracks.length) return null;
    final trackId = a.tracks[row].id;
    for (var i = a.clips.length - 1; i >= 0; i--) {
      final c = a.clips[i];
      if (c.trackId != trackId) continue;
      final r = g.clipRect(c, row);
      if (p.dx < r.left || p.dx > r.right) continue;
      // Fade handles sit just under the name strip (13 px, 1 px row gap).
      if (c.isAudio && v.trackHeight >= 30 && (p.dy - (r.top + 17)).abs() <= 5 && r.width >= 24) {
        final fi = math.max(r.left + c.fadeIn * v.pxPerTick, r.left + 3);
        final fo = math.min(r.right - c.fadeOut * v.pxPerTick, r.right - 3);
        if ((p.dx - fi).abs() <= 5) return _Hit(c, row, _Zone.fadeIn);
        if ((p.dx - fo).abs() <= 5) return _Hit(c, row, _Zone.fadeOut);
      }
      final edge = math.min(6.0, r.width / 4);
      if (p.dx - r.left <= edge) return _Hit(c, row, _Zone.left);
      if (r.right - p.dx <= edge) return _Hit(c, row, _Zone.right);
      return _Hit(c, row, _Zone.body);
    }
    return null;
  }

  int _dropTick(Offset local) {
    final raw = math.max(0, _geo.tickAt(local.dx));
    return _grid > 1 ? snapFloor(raw, _grid) : raw;
  }

  /// A browser sound over the grid: outline where its clip would land
  /// (one bar long while its length is not known yet).
  void _dropHover(BrowserEntry e, Offset? local) {
    Rect? ghost;
    if (local != null) {
      final tick = _dropTick(local);
      final row = math.max(0, _geo.rowAt(local.dy));
      final clip = Clip(id: 0, trackId: 0, kind: ClipKind.audio, start: tick, length: 1, sampleId: e.sampleId);
      final secs = ref.read(engineApiProvider).sampleInfo(e.sampleId!)?.durationSecs;
      final length = secs == null ? _ts.ticksPerBar : naturalAudioLength(clip, secs, _ts.tempo);
      ghost = _geo.clipRect(clip.copyWith(length: length), row);
    }
    if (ghost != _dropGhost) setState(() => _dropGhost = ghost);
  }

  void _drop(BrowserEntry e, Offset local) {
    _focus.requestFocus();
    placeAudioClip(context, ref, e, row: math.max(0, _geo.rowAt(local.dy)), tick: _dropTick(local));
  }

  /// Several files: one below the other.
  Future<void> _dropAll(List<BrowserEntry> all, Offset local) async {
    _focus.requestFocus();
    final (row, tick) = (math.max(0, _geo.rowAt(local.dy)), _dropTick(local));
    for (final (i, e) in all.indexed) {
      if (mounted) await placeAudioClip(context, ref, e, row: row + i, tick: tick);
    }
  }

  /// What a click on an empty spot places, at tick 0.
  Clip? _template() {
    final audio = _v.audioSource;
    if (audio != null) {
      final info = ref.read(waveformCacheProvider).info(audio);
      if (info == null) return null;
      final c = Clip(
        id: 0,
        trackId: 0,
        kind: ClipKind.audio,
        start: 0,
        length: 1,
        sampleId: audio,
        name: audioSourceName(_l, ref.read(engineApiProvider), audio),
      );
      return c.copyWith(length: naturalAudioLength(c, info.durationSecs, _ts.tempo));
    }
    final pat = _project.pattern;
    return Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: 0, length: pat.lengthTicks, patternId: pat.id);
  }

  /// Clicking a clip makes its pattern or audio file the source.
  void _useSourceOf(Clip c) {
    if (c.isPattern) {
      _pn.selectPatternById(c.patternId);
      _vn.usePatterns();
    } else if (c.sampleId != null) {
      _vn.useAudio(c.sampleId!);
    }
  }

  /// Remembers the dragged clips: the selection if [anchor] is in it,
  /// else [anchor] alone.
  void _beginGroup(Clip anchor) {
    final rowOf = _rowOf();
    final sel = _v.selection;
    var group = [
      for (final c in _arr.clips)
        if (sel.contains(c.id)) c,
    ];
    if (!group.any((c) => c.id == anchor.id)) group = [anchor];
    _group = group;
    _rows = {for (final c in group) c.id: rowOf[c.trackId] ?? 0};
    _anchor = group.firstWhere((c) => c.id == anchor.id);
    _lastDelta = null;
  }

  void _onDown(PointerDownEvent e) {
    if (_menu.isOpen) {
      _menu.close();
      _drag = _Drag.none;
      return;
    }
    _focus.requestFocus();
    _gesture++;
    final p = e.localPosition;
    _origin = p;
    final v = _v;
    if (e.buttons & kMiddleMouseButton != 0) {
      _drag = _Drag.pan;
      _panScroll = Offset(v.scrollX, v.scrollY);
      return;
    }
    final hit = _hit(p);
    if (e.buttons & kSecondaryMouseButton != 0) {
      _drag = _Drag.none;
      _showMenu(p, hit);
      return;
    }
    final kb = HardwareKeyboard.instance;
    final last = _lastDownAt;
    final isDouble =
        hit != null &&
        last != null &&
        e.timeStamp - last < const Duration(milliseconds: 350) &&
        (p - _lastDownPos).distance < 6 &&
        _lastDownClip == hit.clip.id;
    _lastDownAt = e.timeStamp;
    _lastDownPos = p;
    _lastDownClip = hit?.clip.id;
    if (isDouble) {
      _lastDownAt = null;
      _drag = _Drag.none;
      _openClip(hit.clip);
      return;
    }
    if (v.tool == PlaylistTool.erase) {
      _drag = _Drag.erase;
      _eraseAt(p);
      return;
    }
    if (v.tool == PlaylistTool.slice) {
      _drag = _Drag.slice;
      final row = math.max(0, _geo.rowAt(p.dy));
      setState(() => _slice = (tick: math.max(0, _snap(_geo.tickAtD(p.dx).round())), row0: row, row1: row));
      return;
    }
    if (hit != null) {
      final clip = hit.clip;
      _useSourceOf(clip);
      final sel = v.selection;
      if (kb.isControlPressed) {
        _vn.select(sel.contains(clip.id) ? sel.where((id) => id != clip.id) : {...sel, clip.id});
        _drag = _Drag.none;
        return;
      }
      if (!sel.contains(clip.id)) _vn.select({clip.id});
      _beginGroup(clip);
      _copyPending = false;
      _copying = false;
      _placing = false;
      switch (hit.zone) {
        case _Zone.body:
          _drag = _Drag.move;
          _copyPending = kb.isShiftPressed;
        case _Zone.left:
          _drag = _Drag.trimStart;
        case _Zone.right:
          _drag = kb.isAltPressed && clip.isAudio ? _Drag.stretch : _Drag.trimEnd;
        case _Zone.fadeIn || _Zone.fadeOut:
          _drag = hit.zone == _Zone.fadeIn ? _Drag.fadeIn : _Drag.fadeOut;
          _group = [clip];
          _anchor = clip;
      }
      return;
    }
    if (v.tool == PlaylistTool.select || kb.isControlPressed) {
      _drag = _Drag.marquee;
      _baseSelection = kb.isControlPressed || kb.isShiftPressed ? v.selection : const {};
      if (_baseSelection.isEmpty) _vn.clearSelection();
      setState(() => _marqueeEnd = p);
      return;
    }
    // Draw / paint: place the source here.
    final template = _template();
    if (template == null) {
      _drag = _Drag.none;
      return;
    }
    final row = math.max(0, _geo.rowAt(p.dy));
    final raw = math.max(0, _geo.tickAt(p.dx));
    final start = _grid > 1 ? snapFloor(raw, _grid) : raw;
    final wasEmpty = _arr.clips.isEmpty;
    final paint = v.tool == PlaylistTool.paint;
    final ids = _pn.addClips(
      [template.copyWith(start: start)],
      [row],
      label: paint ? _l.histPaintClips : _l.histAddClips,
      mergeKey: _key,
    );
    if (ids.isEmpty) return;
    // The first clip of a song switches the transport to song mode, so
    // play plays what was just placed.
    if (wasEmpty) ref.read(transportProvider.notifier).setSongMode(true);
    _vn.select(ids);
    final placed = _arr.clipById(ids.first);
    if (placed == null) return;
    if (paint) {
      _drag = _Drag.paint;
      _paintTemplate = template;
      _paintRow = row;
      _paintStart = start;
      _paintK = 0;
    } else {
      _beginGroup(placed);
      _drag = _Drag.move;
      _copyPending = false;
      _copying = false;
      _placing = true;
    }
  }

  void _onMove(PointerMoveEvent e) {
    final p = e.localPosition;
    switch (_drag) {
      case _Drag.none:
        return;
      case _Drag.pan:
        final d = p - _origin;
        _vn.scrollTo(_panScroll.dx - d.dx, _panScroll.dy - d.dy, maxY: _maxScrollY);
      case _Drag.erase:
        _eraseAt(p);
      case _Drag.slice:
        final s = _slice;
        if (s != null) setState(() => _slice = (tick: s.tick, row0: s.row0, row1: math.max(0, _geo.rowAt(p.dy))));
      case _Drag.marquee:
        _marquee(p);
      case _Drag.paint:
        _paintAt(p);
      case _Drag.move:
        _moveGroup(p);
      case _Drag.trimStart:
        _trimStart(p);
      case _Drag.trimEnd || _Drag.stretch:
        _trimEnd(p, stretch: _drag == _Drag.stretch);
      case _Drag.fadeIn || _Drag.fadeOut:
        _fade(p, fadeIn: _drag == _Drag.fadeIn);
    }
  }

  void _moveGroup(Offset p) {
    final anchor = _anchor;
    if (anchor == null || _group.isEmpty) return;
    final v = _v;
    final dx = ((p.dx - _origin.dx) / v.pxPerTick).round();
    var dt = _snap(anchor.start + dx) - anchor.start;
    final minStart = _group.map((c) => c.start).reduce(math.min);
    if (minStart + dt < 0) dt = -minStart;
    var dr = ((p.dy - _origin.dy) / v.trackHeight).round();
    final minRow = _rows.values.reduce(math.min);
    if (minRow + dr < 0) dr = -minRow;
    final delta = (dt, dr);
    if (delta == (_lastDelta ?? (0, 0))) return;
    _lastDelta = delta;
    if (_copyPending) {
      // Shift-drag: copies move, the originals stay.
      _copyPending = false;
      _copying = true;
      final ids = _pn.addClips(_group, [for (final c in _group) _rows[c.id]!], label: _l.histCopyClips, mergeKey: _key);
      if (ids.length != _group.length) return;
      final copies = [for (final id in ids) _arr.clipById(id)!];
      final anchorIndex = _group.indexWhere((c) => c.id == anchor.id);
      _rows = {for (var i = 0; i < copies.length; i++) copies[i].id: _rows[_group[i].id]!};
      _group = copies;
      _anchor = copies[anchorIndex];
      _vn.select(ids);
    }
    final moved = [for (final c in _group) c.copyWith(start: c.start + dt)];
    final rows = {for (final c in _group) c.id: _rows[c.id]! + dr};
    final label = _copying ? _l.histCopyClips : (_placing ? _l.histAddClips : _l.histMoveClips);
    _pn.updateClips(moved, rows: rows, label: label, mergeKey: _key);
  }

  void _trimStart(Offset p) {
    final anchor = _anchor;
    if (anchor == null) return;
    final dx = ((p.dx - _origin.dx) / _v.pxPerTick).round();
    final d = _snap(anchor.start + dx) - anchor.start;
    final tempo = _ts.tempo;
    final next = [for (final c in _group) trimStart(c, c.start + d, tempo: tempo, patternLength: _patternLength(c))];
    _pn.updateClips(next, label: _l.histResizeClips, mergeKey: _key);
  }

  void _trimEnd(Offset p, {required bool stretch}) {
    final anchor = _anchor;
    if (anchor == null) return;
    final dx = ((p.dx - _origin.dx) / _v.pxPerTick).round();
    final d = _snap(anchor.end + dx) - anchor.end;
    final next = [for (final c in _group) stretch ? stretchTo(c, c.end + d) : setEnd(c, c.end + d)];
    _pn.updateClips(next, label: stretch ? _l.histStretchClips : _l.histResizeClips, mergeKey: _key);
  }

  void _fade(Offset p, {required bool fadeIn}) {
    final c = _anchor;
    if (c == null) return;
    final tick = _geo.tickAtD(p.dx).round();
    final next = fadeIn
        ? c.copyWith(fadeIn: math.max(0, math.min(tick - c.start, c.length - c.fadeOut)))
        : c.copyWith(fadeOut: math.max(0, math.min(c.end - tick, c.length - c.fadeIn)));
    _pn.updateClips([next], label: _l.histFadeClips, mergeKey: _key);
  }

  void _marquee(Offset p) {
    setState(() => _marqueeEnd = p);
    final r = Rect.fromPoints(_origin, p);
    final g = _geo;
    final rowOf = _rowOf();
    _vn.select({
      ..._baseSelection,
      for (final c in _arr.clips)
        if (rowOf[c.trackId] case final row? when g.clipRect(c, row).overlaps(r)) c.id,
    });
  }

  void _paintAt(Offset p) {
    final t = _paintTemplate;
    if (t == null) return;
    final len = math.max(minClipTicks, t.length);
    final k = ((_geo.tickAtD(p.dx) - _paintStart) / len).floor();
    if (k == _paintK) return;
    // Fill every cell between the last one and this one (fast drags).
    final step = k > _paintK ? 1 : -1;
    final added = <int>[];
    for (var i = _paintK + step; step > 0 ? i <= k : i >= k; i += step) {
      final start = _paintStart + i * len;
      if (start < 0) continue;
      final arr = _arr;
      final trackId = _paintRow < arr.tracks.length ? arr.tracks[_paintRow].id : null;
      if (trackId != null && arr.clips.any((c) => c.trackId == trackId && c.start < start + len && c.end > start)) {
        continue;
      }
      added.addAll(
        _pn.addClips(
          [t.copyWith(start: start)],
          [_paintRow],
          label: _l.histPaintClips,
          mergeKey: _key,
        ),
      );
    }
    _paintK = k;
    if (added.isNotEmpty) _vn.select({..._v.selection, ...added});
  }

  void _eraseAt(Offset p) {
    final hit = _hit(p);
    if (hit != null) _pn.deleteClips([hit.clip.id], mergeKey: _key);
  }

  void _onUp(PointerEvent e) {
    final s = _slice;
    if (_drag == _Drag.slice && s != null) {
      final lo = math.min(s.row0, s.row1);
      final hi = math.max(s.row0, s.row1);
      final rowOf = _rowOf();
      final ids = [
        for (final c in _arr.clips)
          if ((rowOf[c.trackId] ?? -1) >= lo && (rowOf[c.trackId] ?? -1) <= hi && c.start < s.tick && c.end > s.tick)
            c.id,
      ];
      if (ids.isNotEmpty) _pn.splitClips(ids, s.tick, tempo: _ts.tempo);
    }
    if (_drag == _Drag.marquee || _drag == _Drag.slice) {
      setState(() {
        _marqueeEnd = null;
        _slice = null;
      });
    }
    _drag = _Drag.none;
    _group = const [];
    _rows = const {};
    _anchor = null;
    _copyPending = false;
    _copying = false;
    _placing = false;
    _paintTemplate = null;
    _pn.seal();
  }

  void _onHover(PointerHoverEvent e) {
    final v = _v;
    MouseCursor cursor;
    if (v.tool == PlaylistTool.erase || v.tool == PlaylistTool.slice) {
      cursor = SystemMouseCursors.precise;
    } else {
      cursor = switch (_hit(e.localPosition)?.zone) {
        null => v.tool == PlaylistTool.select ? SystemMouseCursors.basic : SystemMouseCursors.precise,
        _Zone.body => SystemMouseCursors.move,
        _ => SystemMouseCursors.resizeLeftRight,
      };
    }
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  void _onScroll(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final v = _v;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed) {
      _vn.zoomX(e.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15, e.localPosition.dx);
    } else if (kb.isAltPressed) {
      _vn.zoomY(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, e.localPosition.dy);
      final z = _v;
      _vn.scrollTo(z.scrollX, z.scrollY, maxY: _maxScrollY);
    } else if (kb.isShiftPressed) {
      _vn.scrollTo(v.scrollX + e.scrollDelta.dy, v.scrollY, maxY: _maxScrollY);
    } else {
      _vn.scrollTo(v.scrollX + e.scrollDelta.dx, v.scrollY + e.scrollDelta.dy, maxY: _maxScrollY);
    }
  }

  /// The arrow keys and Esc; every other key is a shortcut (see
  /// [PlaylistCommands]).
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    final commands = _commands;
    final sel = commands.selected;
    // A button of a track has its own use for them.
    if (sel.isEmpty || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (e is KeyDownEvent) _openClip(sel.first);
      case LogicalKeyboardKey.escape:
        if (ref.read(midiLearnProvider) != null) return KeyEventResult.ignored;
        _vn.clearSelection();
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        final step = _grid > 1 ? _grid : _ts.ticksPerBeat;
        final d = e.logicalKey == LogicalKeyboardKey.arrowRight ? step : -step;
        if (d < 0 && sel.any((c) => c.start + d < 0)) break;
        _pn.updateClips([for (final c in sel) c.copyWith(start: c.start + d)], label: _l.histMoveClips);
        commands
          ..revealSelected()
          ..saySelected();
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        final rowOf = _rowOf();
        final dr = e.logicalKey == LogicalKeyboardKey.arrowUp ? -1 : 1;
        final rows = {for (final c in sel) c.id: (rowOf[c.trackId] ?? 0) + dr};
        if (rows.values.any((r) => r < 0)) break;
        _pn.updateClips(sel, rows: rows, label: _l.histMoveClips);
        commands
          ..revealSelected()
          ..saySelected();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _openClip(Clip c) {
    if (c.isAudio) {
      openAudioClipWindow(ref, c.id);
    } else if (c.isAutomation) {
      openAutomationEditor(ref, c.id);
    } else {
      _openPattern(c);
    }
  }

  /// Shows the clip's pattern: in the piano roll when it has notes for
  /// one channel, else in the channel rack.
  void _openPattern(Clip clip) {
    _pn.selectPatternById(clip.patternId);
    _vn.usePatterns();
    final p = _project;
    final pat = p.patternById(clip.patternId);
    final used = [
      for (final ch in p.channels)
        if (pat != null && pat.notesOf(ch.id).isNotEmpty) ch.id,
    ];
    final wn = ref.read(workspaceProvider.notifier);
    if (used.length == 1) {
      ref.read(rackViewProvider.notifier).select(used.first);
      wn.show(PanelId.pianoRoll);
    } else {
      wn.show(PanelId.channelRack);
    }
  }

  void _showMenu(Offset p, _Hit? hit, {bool keyboard = false}) {
    final entries = hit == null ? _emptyMenu(p) : _clipMenu(p, hit, keyboard: keyboard);
    setState(() {
      _menuEntries = entries;
      _menuByKey = keyboard;
    });
    _menu.open(position: p);
  }

  /// The menu of the first selected clip, under it; with none, that of an
  /// empty spot.
  @override
  bool openKeyMenu() {
    final clip = _commands.selected.firstOrNull;
    final row = clip == null ? null : _rowOf()[clip.trackId];
    if (clip == null || row == null) {
      _showMenu(const Offset(Sp.x2, Sp.x2), null, keyboard: true);
      return true;
    }
    _vn.reveal(clip.start, clip.end, row, row);
    final Size(:width, :height) = _vn.viewport;
    final r = _geo.clipRect(clip, row);
    final at = Offset(r.left.clamp(0.0, width), r.bottom.clamp(0.0, height));
    _showMenu(at, _Hit(clip, row, _Zone.body), keyboard: true);
    return true;
  }

  /// A screen reader pressed a clip.
  void _pick(Clip c) {
    _focus.requestFocus();
    _vn.select([c.id]);
    _useSourceOf(c);
  }

  /// A command in a menu, with its key.
  Mm6MenuEntry _entry(AppCommand c, [String? label]) {
    final commands = _commands;
    return Mm6MenuEntry(
      label: label ?? commandTitle(_l, c),
      shortcut: ref.read(shortcutsProvider).label(c),
      onSelected: commands.can(c) ? () => commands.run(c) : null,
    );
  }

  List<Mm6MenuEntry> _emptyMenu(Offset p) {
    final l = _l;
    final tick = math.max(0, _snap(_geo.tickAtD(p.dx).round()));
    final commands = _commands;
    return [
      Mm6MenuEntry(
        label: l.plPasteHere,
        onSelected: commands.can(AppCommand.paste)
            ? () => commands.paste(at: _dropTick(p), row: math.max(0, _geo.rowAt(p.dy)))
            : null,
      ),
      _entry(AppCommand.selectAll, l.plSelectAll),
      Mm6MenuEntry(label: l.plMarkerHere, onSelected: () => _pn.addMarker(tick)),
      Mm6MenuEntry(label: l.plAddTrack, onSelected: () => _pn.addTrack()),
    ];
  }

  List<Mm6MenuEntry> _clipMenu(Offset p, _Hit hit, {required bool keyboard}) {
    final l = _l;
    final c = context.colors;
    final s = ref.read(settingsProvider);
    final clip = hit.clip;
    if (!_v.selection.contains(clip.id)) _vn.select({clip.id});
    final targets = _commands.selected;
    final ids = [for (final t in targets) t.id];
    final tick = _snap(_geo.tickAtD(p.dx).round());
    final allMuted = targets.every((t) => t.muted);
    return [
      if (clip.isAudio) Mm6MenuEntry(label: l.plClipProperties, onSelected: () => openAudioClipWindow(ref, clip.id)),
      if (clip.isAudio) Mm6MenuEntry(label: l.toolsMenu, onSelected: () => showAudioToolsDialog(context, clip.id)),
      if (clip.isAutomation)
        Mm6MenuEntry(label: l.playlistEditAutomation, onSelected: () => openAutomationEditor(ref, clip.id)),
      if (clip.isPattern) Mm6MenuEntry(label: l.plClipOpenPattern, onSelected: () => _openPattern(clip)),
      if (clip.isPattern) Mm6MenuEntry(label: l.plClipMakeUnique, onSelected: () => _pn.makeUnique(clip.id)),
      if (keyboard)
        _entry(AppCommand.splitClips)
      else
        Mm6MenuEntry(
          label: l.plClipSplit,
          onSelected: () => _pn.splitClips(ids, tick, tempo: _ts.tempo),
        ),
      _entry(AppCommand.muteClips, allMuted ? l.plClipUnmute : l.plClipMute),
      Mm6MenuEntry(
        label: l.plClipColor,
        children: [
          Mm6MenuEntry(
            label: l.plClipTrackColor,
            checked: targets.every((t) => t.color < 0),
            onSelected: () => _pn.setClipsColor(ids, -1),
          ),
          for (var i = 0; i < c.palette.length; i++)
            Mm6MenuEntry(
              label: s.uiDigits(l.chColorN(i + 1)),
              swatch: c.palette[i],
              checked: targets.every((t) => t.color == i),
              onSelected: () => _pn.setClipsColor(ids, i),
            ),
        ],
      ),
      _entry(AppCommand.cut),
      _entry(AppCommand.copy),
      _entry(AppCommand.duplicate, l.plClipDuplicate),
      _entry(AppCommand.delete, l.plClipDelete),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final v = ref.watch(playlistProvider);
    final (a, patterns) = ref.watch(projectProvider.select((p) => (p.arrangement, p.patterns)));
    final channels = ref.watch(projectProvider.select((p) => Values([for (final ch in p.channels) ch.id])));
    final ts = ref.watch(transportProvider);
    final settings = ref.watch(settingsProvider);
    final waves = ref.watch(waveformCacheProvider);
    final rendering = ref.watch(renderingAudioProvider);
    final missing = ref.watch(missingSamplesProvider);
    final bar = ts.ticksPerBar;
    final songEnd = a.end == 0 ? 0 : snapCeil(a.end, bar);
    final labelStyle = context.type.xs.copyWith(fontSize: 10, fontWeight: FontWeight.w600, height: 1.1);
    final names = SpokenNames(l, settings, ts);
    final showLanes = lanesShown(v, a);
    return SpokenArea(
      label: l.spokenClips,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _headerWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: _rulerHeight,
                    decoration: BoxDecoration(
                      color: c.surface1,
                      border: Border(bottom: BorderSide(color: c.hairline)),
                    ),
                  ),
                  if (showLanes) const SizedBox(height: songLanesHeight, child: SongLaneHeaders()),
                  Expanded(child: _TrackHeaders(maxScrollY: () => _maxScrollY)),
                ],
              ),
            ),
            Container(width: 1, color: c.hairline),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: _rulerHeight, child: _Ruler()),
                  if (showLanes) const SizedBox(height: songLanesHeight, child: SongLanes()),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        _vn.viewport = box.biggest;
                        // Sounds from the browser land where they are dropped.
                        return BrowserDropTarget(
                          accept: (e) => e.isSound,
                          frame: false,
                          hint: (_) => l.browserDropPlace,
                          onHover: _dropHover,
                          onDrop: _drop,
                          onDropAll: _dropAll,
                          child: ClipRect(
                            child: MenuAnchor(
                              controller: _menu,
                              menuChildren: buildMenuEntries(context, _menuEntries, keyboard: _menuByKey),
                              child: Listener(
                                onPointerDown: _onDown,
                                onPointerMove: _onMove,
                                onPointerUp: _onUp,
                                onPointerCancel: _onUp,
                                onPointerSignal: _onScroll,
                                child: MouseRegion(
                                  cursor: _cursor,
                                  onHover: _onHover,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Still(
                                        child: CustomPaint(
                                          painter: PlaylistGridPainter(
                                            view: v,
                                            rows: a.tracks.length,
                                            barTicks: bar,
                                            beatTicks: ts.ticksPerBeat,
                                            loopStart: a.loopStart,
                                            loopEnd: a.loopEnd,
                                            songEnd: songEnd,
                                            markers: a.markers,
                                            colors: c,
                                            pixel: pixelOf(context),
                                          ),
                                        ),
                                      ),
                                      Still(
                                        child: CustomPaint(
                                          painter: PlaylistClipsPainter(
                                            view: v,
                                            tracks: a.tracks,
                                            clips: a.clips,
                                            patterns: patterns,
                                            channels: channels,
                                            tempo: ts.tempo,
                                            colors: c,
                                            labelStyle: labelStyle,
                                            waves: waves,
                                            rendering: rendering,
                                            missing: missing,
                                            marquee: _marqueeEnd == null
                                                ? null
                                                : Rect.fromPoints(_origin, _marqueeEnd!),
                                            slice: _slice,
                                            pixel: pixelOf(context),
                                            nameOf: (clip) => names.clipState(clip, _project),
                                            onPick: _pick,
                                          ),
                                        ),
                                      ),
                                      _PlayheadLayer(width: box.maxWidth, held: () => _drag != _Drag.none),
                                      if (_dropGhost case final ghost?)
                                        Positioned.fromRect(
                                          rect: ghost,
                                          child: IgnorePointer(
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: c.accent.withValues(alpha: 0.16),
                                                border: Border.all(color: c.accent),
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (a.clips.isEmpty)
                                        IgnorePointer(
                                          child: LayoutBuilder(
                                            // A column of single words is no help.
                                            builder: (context, box) => box.maxWidth < 160
                                                ? const SizedBox.shrink()
                                                : Center(
                                                    child: Container(
                                                      // No lines through the words.
                                                      color: c.bg,
                                                      margin: const EdgeInsets.all(Sp.x3),
                                                      padding: const EdgeInsets.all(Sp.x2),
                                                      child: Directionality(
                                                        textDirection: settings.shellDirection,
                                                        child: Text(
                                                          l.plEmpty,
                                                          textAlign: TextAlign.center,
                                                          style: context.type.sm.copyWith(color: c.text3),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ),
                                    ],
                                  ),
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
          ],
        ),
      ),
    );
  }
}

/// The play position in song mode; turns the pages of the view when
/// following.
class _PlayheadLayer extends ConsumerStatefulWidget {
  const _PlayheadLayer({required this.width, required this.held});
  final double width;

  /// Whether the pointer works in the editor: the view then stays put.
  final bool Function() held;

  @override
  ConsumerState<_PlayheadLayer> createState() => _PlayheadLayerState();
}

class _PlayheadLayerState extends ConsumerState<_PlayheadLayer> {
  /// The clock that is listened to.
  PlayClock? _clock;

  void _listen(PlayClock? clock) {
    if (identical(clock, _clock)) return;
    _clock?.removeListener(_follow);
    _clock = clock?..addListener(_follow);
  }

  void _follow() {
    final clock = _clock;
    final width = widget.width;
    if (clock == null || !clock.moving || width <= 0 || widget.held()) return;
    final v = ref.read(playlistProvider);
    if (!v.follow) return;
    final at = clock.value * v.pxPerTick;
    final x = at - v.scrollX;
    if (x >= 0 && x <= width * 0.92) return;
    ref.read(playlistProvider.notifier).scrollTo(math.max(0, at - width * 0.08), v.scrollY, maxY: v.scrollY);
  }

  @override
  void dispose() {
    _listen(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = ref.watch(playClockProvider);
    final song = ref.watch(transportProvider.select((t) => t.songMode));
    _listen(song ? clock : null);
    if (!song) return const SizedBox.shrink();
    final playing = ref.watch(enginePlayingProvider);
    final (pxPerTick, scrollX) = ref.watch(playlistProvider.select((v) => (v.pxPerTick, v.scrollX)));
    final c = context.colors;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: PlayheadPainter(
            clock: clock,
            pxPerTick: pxPerTick,
            scrollX: scrollX,
            color: playing ? c.accent : c.text3,
          ),
        ),
      ),
    );
  }
}

/// Track headers for the visible rows: color, name, mute and solo.
class _TrackHeaders extends ConsumerWidget {
  const _TrackHeaders({required this.maxScrollY});
  final double Function() maxScrollY;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final v = ref.watch(playlistProvider);
    final tracks = ref.watch(projectProvider.select((p) => p.arrangement.tracks));
    return LayoutBuilder(
      builder: (context, box) {
        final h = v.trackHeight;
        final first = math.max(0, (v.scrollY / h).floor());
        final last = ((v.scrollY + box.maxHeight) / h).floor();
        return Listener(
          onPointerSignal: (e) {
            if (e is! PointerScrollEvent) return;
            final now = ref.read(playlistProvider);
            ref
                .read(playlistProvider.notifier)
                .scrollTo(now.scrollX, now.scrollY + e.scrollDelta.dy, maxY: maxScrollY());
          },
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: c.surface1)),
                for (var i = first; i <= math.min(last, tracks.length - 1); i++)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: i * h - v.scrollY,
                    height: h,
                    child: _TrackHeader(key: ValueKey(tracks[i].id), track: tracks[i], row: i, count: tracks.length),
                  ),
                if (tracks.length >= first && tracks.length <= last)
                  Positioned(
                    left: Sp.x2,
                    top: tracks.length * h - v.scrollY + (h - 22) / 2,
                    child: Mm6Button(
                      icon: Mm6Icons.plus,
                      iconSize: 13,
                      label: l.plAddTrack,
                      height: 22,
                      dense: true,
                      hint: l.plAddTrackHint,
                      onPressed: () => ref.read(projectProvider.notifier).addTrack(),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TrackHeader extends ConsumerWidget {
  const _TrackHeader({super.key, required this.track, required this.row, required this.count});
  final Track track;
  final int row;
  final int count;

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final l = L10n.of(context);
    final name = await showTextInputDialog(
      context,
      title: l.plTrackRename.replaceAll('…', ''),
      initial: track.name,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
    );
    if (name != null && context.mounted) ref.read(projectProvider.notifier).renameTrack(track.id, name);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l = L10n.of(context);
    final s = ref.read(settingsProvider);
    final count = ref.read(projectProvider).arrangement.clips.where((c) => c.trackId == track.id).length;
    if (count > 0) {
      final ok = await showConfirmDialog(
        context,
        title: l.plTrackDelete,
        message: l.plTrackDeleteConfirm(track.name, s.uiDigits('$count')),
        okLabel: l.plDelete,
        cancelLabel: l.dialogCancel,
      );
      if (!ok || !context.mounted) return;
    }
    ref.read(projectProvider.notifier).deleteTracks([track.id]);
  }

  List<Mm6MenuEntry> _menu(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.read(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final t = ref.read(projectProvider).arrangement.trackById(track.id) ?? track;
    return [
      Mm6MenuEntry(label: l.plTrackRename, onSelected: () => _rename(context, ref)),
      Mm6MenuEntry(
        label: l.plTrackTakes,
        onSelected: ref.read(projectProvider).arrangement.clips.any((c) => c.trackId == t.id && c.isAudio)
            ? () => showCompDialog(context, t.id)
            : null,
      ),
      Mm6MenuEntry(
        label: l.plTrackColor,
        children: [
          for (var i = 0; i < c.palette.length; i++)
            Mm6MenuEntry(
              label: s.uiDigits(l.chColorN(i + 1)),
              swatch: c.palette[i],
              checked: t.color == i,
              onSelected: () => pn.setTrackColor(t.id, i),
            ),
        ],
      ),
      Mm6MenuEntry(
        label: l.plTrackInsert,
        children: [
          Mm6MenuEntry(label: l.plInsertMaster, checked: t.insert == 0, onSelected: () => pn.setTrackInsert(t.id, 0)),
          for (var n = 1; n < mixerInsertCount; n++)
            Mm6MenuEntry(
              label: insertName(l, s, ref.read(projectProvider).mixer[n], n),
              checked: t.insert == n,
              onSelected: () => pn.setTrackInsert(t.id, n),
            ),
        ],
      ),
      Mm6MenuEntry(
        label: l.plTrackAddBelow,
        onSelected: () => pn.addTrack(after: t.id),
      ),
      Mm6MenuEntry(label: l.plTrackMoveUp, onSelected: row > 0 ? () => pn.moveTrack(t.id, -1) : null),
      Mm6MenuEntry(label: l.plTrackMoveDown, onSelected: row < count - 1 ? () => pn.moveTrack(t.id, 1) : null),
      Mm6MenuEntry(label: l.plTrackDelete, onSelected: () => _delete(context, ref)),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final anySolo = ref.watch(projectProvider.select((p) => p.arrangement.anySolo));
    final insertLabel = ref.watch(
      projectProvider.select(
        (p) => insertName(l, s, p.mixer[track.insert.clamp(0, mixerInsertCount - 1)], track.insert),
      ),
    );
    final pn = ref.read(projectProvider.notifier);
    final audible = !track.mute && (!anySolo || track.solo);
    final narrator = track.narrator && ref.watch(narrationPrefsProvider.select((p) => p.enabled));
    return Mm6ContextMenu(
      entries: () => _menu(context, ref),
      child: SpokenGroup(
        label: track.name,
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxHeight < 34;
            return Container(
              decoration: BoxDecoration(
                color: c.surface1,
                border: Border(bottom: BorderSide(color: c.hairline)),
              ),
              child: Row(
                children: [
                  Container(width: 4, color: c.paletteAt(track.color)),
                  const SizedBox(width: Sp.x2),
                  if (narrator) ...[
                    Hint(
                      message: l.narrTrackHint,
                      child: Mm6Icon(Mm6Icons.narrator, size: 14, color: audible ? c.text2 : c.text3),
                    ),
                    const SizedBox(width: Sp.x1),
                  ],
                  Expanded(
                    child: Hint(
                      message: l.plTrackHint,
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: () => _rename(context, ref),
                        child: ExcludeSemantics(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.sm.copyWith(color: audible ? c.text1 : c.text3),
                              ),
                              if (!compact && track.insert > 0)
                                Text(
                                  insertLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.mono(10).copyWith(color: c.text3),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Mm6Button(
                    label: 'M',
                    semanticLabel: l.mixMute,
                    dense: true,
                    height: 18,
                    minWidth: 20,
                    selected: track.mute,
                    hint: l.plTrackMuteHint,
                    onPressed: () => pn.toggleTrackMute(track.id),
                  ),
                  const SizedBox(width: 2),
                  Mm6Button(
                    label: 'S',
                    semanticLabel: l.plTrackSolo,
                    dense: true,
                    height: 18,
                    minWidth: 20,
                    selected: track.solo,
                    tone: Mm6ButtonTone.accent,
                    hint: l.plTrackSoloHint,
                    onPressed: () => pn.toggleTrackSolo(track.id),
                  ),
                  const SizedBox(width: Sp.x1),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Bar numbers, loop range and markers. Click plays from there in song
/// mode, drag sets the loop range, markers drag and rename.
class _Ruler extends ConsumerStatefulWidget {
  const _Ruler();

  @override
  ConsumerState<_Ruler> createState() => _RulerState();
}

class _RulerState extends ConsumerState<_Ruler> {
  final _menu = MenuController();
  List<Mm6MenuEntry> _entries = const [];
  Offset _origin = Offset.zero;
  bool _dragging = false;
  bool _down = false;
  Marker? _marker;
  int _gesture = 0;
  Duration? _lastDownAt;
  int? _lastMarker;

  PlaylistView get _v => ref.read(playlistProvider);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);

  TextStyle _markerStyle(BuildContext context) =>
      context.type.xs.copyWith(fontSize: 10, color: context.colors.text1, height: 1.1);

  /// Grid for locating: the beat, or finer when the snap is finer.
  int _locateGrid() {
    final ts = ref.read(transportProvider);
    final v = _v;
    if (v.snap == SnapMode.none) return 1;
    return math.min(playlistGrid(v.snap, ts), ts.ticksPerBeat);
  }

  Marker? _markerAt(Offset p) {
    if (p.dy < _rulerHeight - markerRowHeight) return null;
    final g = PlaylistGeometry(_v);
    final style = _markerStyle(context);
    final markers = ref.read(projectProvider).arrangement.markers;
    for (final m in markers.reversed) {
      final x = g.x(m.tick);
      if (p.dx >= x - 3 && p.dx <= x + markerFlagWidth(m.name, style)) return m;
    }
    return null;
  }

  Future<void> _renameMarker(Marker m) async {
    final l = L10n.of(context);
    final name = await showTextInputDialog(
      context,
      title: l.plMarkerRename.replaceAll('…', ''),
      initial: m.name,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
    );
    if (name != null && mounted) _pn.renameMarker(m.id, name);
  }

  void _openMenu(Offset p) {
    final l = L10n.of(context);
    final g = PlaylistGeometry(_v);
    final marker = _markerAt(p);
    final a = ref.read(projectProvider).arrangement;
    final sel = _v.selection;
    final chosen = [
      for (final c in a.clips)
        if (sel.contains(c.id)) c,
    ];
    final tick = snapFloor(math.max(0, g.tickAt(p.dx)), _locateGrid());
    final entries = marker != null
        ? [
            Mm6MenuEntry(label: l.plMarkerRename, onSelected: () => _renameMarker(marker)),
            Mm6MenuEntry(label: l.plMarkerDelete, onSelected: () => _pn.deleteMarker(marker.id)),
            ..._sectionEntries(l, marker),
          ]
        : [
            Mm6MenuEntry(label: l.plMarkerHere, onSelected: () => _pn.addMarker(tick)),
            Mm6MenuEntry(label: l.plClearLoop, onSelected: a.hasLoopRange ? () => _pn.setLoopRange(0, 0) : null),
            Mm6MenuEntry(
              label: l.plLoopSelection,
              onSelected: chosen.isEmpty
                  ? null
                  : () => _pn.setLoopRange(
                      chosen.map((c) => c.start).reduce(math.min),
                      chosen.map((c) => c.end).reduce(math.max),
                    ),
            ),
          ];
    setState(() => _entries = entries);
    _menu.open(position: p);
  }

  /// Moving, copying and deleting the section that starts at [marker].
  List<Mm6MenuEntry> _sectionEntries(L10n l, Marker marker) {
    final ts = ref.read(transportProvider);
    final a = ref.read(projectProvider).arrangement;
    final all = sectionsOf(a, barTicks: ts.ticksPerBar);
    final s = all.where((x) => x.marker.id == marker.id).firstOrNull;
    if (s == null) return const [];
    final tempo = ts.tempo;
    final songEnd = all.isEmpty ? a.end : math.max(a.end, all.last.end);
    final others = [
      for (final o in all)
        if (o.marker.id != marker.id) o,
    ];
    return [
      Mm6MenuEntry(label: l.plSectionLoop, onSelected: () => _pn.setLoopRange(s.start, s.end)),
      Mm6MenuEntry(
        label: l.plSectionDuplicate,
        onSelected: () => _pn.duplicateSection(s, tempo: tempo),
      ),
      Mm6MenuEntry(
        label: l.plSectionCopyToEnd,
        onSelected: () => _pn.copySection(s, songEnd, tempo: tempo),
      ),
      if (others.isNotEmpty)
        Mm6MenuEntry(
          label: l.plSectionCopyBefore,
          children: [
            for (final o in others)
              Mm6MenuEntry(
                label: o.marker.name,
                onSelected: () => _pn.copySection(s, o.start, tempo: tempo),
              ),
          ],
        ),
      if (others.isNotEmpty)
        Mm6MenuEntry(
          label: l.plSectionMoveBefore,
          children: [
            for (final o in others)
              if (o.start != s.end)
                Mm6MenuEntry(
                  label: o.marker.name,
                  onSelected: () => _pn.moveSection(s, o.start, tempo: tempo),
                ),
          ],
        ),
      if (s.end < songEnd)
        Mm6MenuEntry(
          label: l.plSectionMoveToEnd,
          onSelected: () => _pn.moveSection(s, songEnd, tempo: tempo),
        ),
      Mm6MenuEntry(
        label: l.plSectionDelete,
        onSelected: () => _pn.deleteSection(s, tempo: tempo),
      ),
    ];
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
    _gesture++;
    _down = true;
    _origin = p;
    _dragging = false;
    _marker = _markerAt(p);
    final m = _marker;
    final last = _lastDownAt;
    if (m != null && last != null && e.timeStamp - last < const Duration(milliseconds: 350) && _lastMarker == m.id) {
      _down = false;
      _lastDownAt = null;
      _renameMarker(m);
      return;
    }
    _lastDownAt = e.timeStamp;
    _lastMarker = m?.id;
  }

  void _onMove(PointerMoveEvent e) {
    if (!_down) return;
    final p = e.localPosition;
    if (!_dragging && (p.dx - _origin.dx).abs() < 4) return;
    _dragging = true;
    final g = PlaylistGeometry(_v);
    final grid = math.max(1, playlistGrid(_v.snap, ref.read(transportProvider)));
    final m = _marker;
    if (m != null) {
      // Keeps the grab offset: the marker moves by the drag distance.
      final tick = math.max(0, m.tick + ((p.dx - _origin.dx) / _v.pxPerTick).round());
      final step = _locateGrid();
      _pn.moveMarker(m.id, step > 1 ? snapRound(tick, step) : tick, mergeKey: 'mk:$_gesture');
      return;
    }
    final a = math.max(0, g.tickAt(_origin.dx));
    final b = math.max(0, g.tickAt(p.dx));
    _pn.setLoopRange(snapFloor(math.min(a, b), grid), snapCeil(math.max(a, b), grid), mergeKey: 'loop:$_gesture');
  }

  void _onUp(PointerUpEvent e) {
    if (!_down) return;
    _down = false;
    if (!_dragging) {
      final m = _marker;
      final tick = m?.tick ?? snapFloor(math.max(0, PlaylistGeometry(_v).tickAt(e.localPosition.dx)), _locateGrid());
      ref.read(transportProvider.notifier).locateSong(tick);
    }
    _marker = null;
    _pn.seal();
  }

  void _onScroll(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final vn = ref.read(playlistProvider.notifier);
    final v = _v;
    if (HardwareKeyboard.instance.isControlPressed) {
      vn.zoomX(e.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15, e.localPosition.dx);
    } else {
      vn.scrollTo(v.scrollX + e.scrollDelta.dy + e.scrollDelta.dx, v.scrollY, maxY: v.scrollY);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final v = ref.watch(playlistProvider);
    final ts = ref.watch(transportProvider);
    final a = ref.watch(projectProvider.select((p) => p.arrangement));
    final s = ref.watch(settingsProvider);
    return MenuAnchor(
      controller: _menu,
      menuChildren: buildMenuEntries(context, _entries),
      child: Hint(
        message: l.plRulerHint,
        child: Listener(
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerSignal: _onScroll,
          child: ClipRect(
            child: Still(
              child: CustomPaint(
                size: Size.infinite,
                painter: PlaylistRulerPainter(
                  view: v,
                  barTicks: ts.ticksPerBar,
                  beatTicks: ts.ticksPerBeat,
                  loopStart: a.loopStart,
                  loopEnd: a.loopEnd,
                  markers: a.markers,
                  colors: c,
                  numberStyle: context.type.mono(10).copyWith(color: c.text2),
                  markerStyle: _markerStyle(context),
                  digits: s.uiDigits,
                  pixel: pixelOf(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
