import 'dart:math' as math;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/digits.dart';
import '../core/settings/app_settings.dart';
import '../l10n/app_localizations.dart';
import 'arrange_tools.dart';
import 'history.dart';
import 'project.dart';

/// Values a step can carry, edited in the step graph.
enum StepLane { velocity, pan, pitch }

final projectProvider = NotifierProvider<ProjectNotifier, Project>(ProjectNotifier.new);

/// The project — single source of truth. Every user edit goes through
/// [edit], which records an undo step; the engine follows via EngineSync.
class ProjectNotifier extends Notifier<Project> {
  final History<Project> history = History<Project>();

  /// Bumps on every undo-stack change so menus can rebuild.
  int revision = 0;

  /// Bumps when another project replaces this one (open, new): ids of the
  /// old project mean nothing any more.
  int generation = 0;

  @override
  Project build() => _localizedInitial();

  L10n get _l => lookupL10n(Locale(ref.read(settingsProvider).languageCode));

  /// Localized digits for generated names ("Pattern 2" / «الگو ۲»).
  String _digits(String s) => Digits.localize(s, ref.read(settingsProvider).languageCode);

  Project _localizedInitial() {
    final l = _l;
    final p = Project.initial();
    final a = p.arrangement;
    return p.copyWith(
      channels: [for (final c in p.channels) c.copyWith(name: builtinSoundName(l, c.sampleId!) ?? c.name)],
      patterns: [p.patterns.first.copyWith(name: _digits(l.patternName(1)))],
      arrangement: a.copyWith(
        tracks: List.unmodifiable([
          for (var i = 0; i < a.tracks.length; i++) a.tracks[i].copyWith(name: _digits(l.trackName(i + 1))),
        ]),
      ),
    );
  }

  void edit(String label, Project Function(Project) f, {Object? mergeKey}) {
    final before = state;
    final after = f(before);
    if (identical(before, after)) return;
    history.record(label, before, after, mergeKey: mergeKey);
    revision++;
    state = after;
  }

  /// Ends the current merge group (call at the end of a drag).
  void seal() => history.seal();

  bool undo() {
    final p = history.undo();
    if (p == null) return false;
    revision++;
    state = p;
    return true;
  }

  bool redo() {
    final p = history.redo();
    if (p == null) return false;
    revision++;
    state = p;
    return true;
  }

  /// Replaces the whole project (open / new) and clears history.
  void replace(Project p) {
    history.clear();
    revision++;
    generation++;
    state = p;
  }

  void newProject() => replace(_localizedInitial());

  // ---- patterns ------------------------------------------------------

  /// Selecting a pattern is navigation, not an edit: not undoable.
  void selectPattern(int index) {
    if (index < 0 || index >= state.patterns.length || index == state.currentPattern) return;
    state = state.copyWith(currentPattern: index);
  }

  void addPattern() => edit(_l.histAddPattern, (p) {
    final pat = Pattern(id: p.nextId, name: _digits(_l.patternName(p.patterns.length + 1)), steps: p.pattern.steps);
    return p.copyWith(
      patterns: List.unmodifiable([...p.patterns, pat]),
      currentPattern: p.patterns.length,
      nextId: p.nextId + 1,
    );
  });

  void clonePattern() => edit(_l.histClonePattern, (p) {
    final src = p.pattern;
    final pat = src.copyWith(id: p.nextId, name: _l.patternCopyName(src.name));
    final list = [...p.patterns]..insert(p.currentPattern + 1, pat);
    return p.copyWith(patterns: List.unmodifiable(list), currentPattern: p.currentPattern + 1, nextId: p.nextId + 1);
  });

  /// Deletes the current pattern and its playlist clips.
  void deletePattern() => edit(_l.histDeletePattern, (p) {
    if (p.patterns.length <= 1) return p;
    final gone = p.pattern.id;
    final list = [...p.patterns]..removeAt(p.currentPattern);
    final a = p.arrangement;
    return p.copyWith(
      patterns: List.unmodifiable(list),
      currentPattern: (p.currentPattern - 1).clamp(0, list.length - 1),
      arrangement: a.clips.any((c) => c.isPattern && c.patternId == gone)
          ? a.withClips(a.clips.where((c) => !(c.isPattern && c.patternId == gone)))
          : a,
    );
  });

  /// Makes the pattern with [id] current (double-click on a clip).
  void selectPatternById(int id) => selectPattern(state.indexOfPattern(id));

  void renamePattern(String name) => edit(
    _l.histRenamePattern,
    (p) => name.trim().isEmpty ? p : p.updatePattern((pat) => pat.copyWith(name: name.trim())),
  );

  void setPatternSteps(int steps) => edit(
    _l.histPatternLength,
    (p) => p.pattern.steps == steps ? p : p.updatePattern((pat) => pat.copyWith(steps: steps.clamp(1, 512))),
    mergeKey: 'pattern-length',
  );

  void setSwing(double swing, {Object? mergeKey}) =>
      edit(_l.histSwing, (p) => p.copyWith(swing: swing.clamp(0.0, 1.0)), mergeKey: mergeKey ?? 'swing');

  // ---- steps ---------------------------------------------------------

  void toggleStep(int channelId, int step) => setStep(channelId, step, state.pattern.stepNote(channelId, step) == null);

  /// Sets one step on or off. Paint drags pass the same [mergeKey] so the
  /// whole stroke is one undo step.
  void setStep(int channelId, int step, bool on, {Object? mergeKey}) {
    final existing = state.pattern.stepNote(channelId, step);
    if ((existing != null) == on) return;
    edit(_l.histSteps, (p) {
      return p.updatePattern((pat) {
        final list = [...pat.notesOf(channelId)];
        if (on) {
          list.add(Note(start: step * stepTicks));
        } else {
          list.removeWhere((n) => n.start == step * stepTicks);
        }
        return pat.withNotes(channelId, list);
      });
    }, mergeKey: mergeKey);
  }

  /// Sets a step's velocity (0..1), pan (−1..1) or pitch (key offset in
  /// semitones, −24..24) in the step graph.
  void setStepValue(int channelId, int step, StepLane lane, double value, {Object? mergeKey}) {
    final n = state.pattern.stepNote(channelId, step);
    if (n == null) return;
    final next = switch (lane) {
      StepLane.velocity => n.copyWith(velocity: value.clamp(0.0, 1.0)),
      StepLane.pan => n.copyWith(pan: value.clamp(-1.0, 1.0)),
      StepLane.pitch => n.copyWith(
        key: (defaultStepKey + value.round()).clamp(defaultStepKey - 24, defaultStepKey + 24),
      ),
    };
    if (next == n) return;
    edit(
      _l.histStepGraph,
      (p) => p.updatePattern((pat) {
        return pat.withNotes(channelId, [for (final x in pat.notesOf(channelId)) identical(x, n) ? next : x]);
      }),
      mergeKey: mergeKey,
    );
  }

  /// Turns on every `every`-th step starting at `offset` (others off).
  void fillEvery(int channelId, int every, {int offset = 0}) => edit(
    _l.histFill,
    (p) => p.updatePattern((pat) {
      final keepOffGrid = [
        for (final n in pat.notesOf(channelId))
          if (n.start % stepTicks != 0) n,
      ];
      return pat.withNotes(channelId, [
        ...keepOffGrid,
        for (var s = offset; s < pat.steps; s += every) Note(start: s * stepTicks),
      ]);
    }),
  );

  void clearChannel(int channelId) =>
      edit(_l.histClear, (p) => p.updatePattern((pat) => pat.withNotes(channelId, const [])));

  /// Rotates the channel's notes in this pattern by `delta` steps.
  void shiftSteps(int channelId, int delta) => edit(
    _l.histShift,
    (p) => p.updatePattern((pat) {
      final len = pat.lengthTicks;
      return pat.withNotes(channelId, [
        for (final n in pat.notesOf(channelId)) n.copyWith(start: (n.start + delta * stepTicks) % len),
      ]);
    }),
  );

  // ---- channels ------------------------------------------------------

  void setParams(int channelId, ChannelParams Function(ChannelParams) f, {Object? mergeKey}) =>
      edit(_l.histChannelParam, (p) {
        final c = p.channelById(channelId);
        if (c == null) return p;
        final next = f(c.params);
        return next == c.params ? p : p.updateChannel(channelId, (c) => c.copyWith(params: next));
      }, mergeKey: mergeKey);

  void toggleMute(int channelId) => setParams(channelId, (x) => x.copyWith(mute: !x.mute));

  /// Solo exclusively (or un-solo if this channel is the only solo).
  void toggleSolo(int channelId) => edit(_l.histChannelParam, (p) {
    final c = p.channelById(channelId);
    if (c == null) return p;
    final soloOn = !c.params.solo;
    return p.copyWith(
      channels: List.unmodifiable([
        for (final x in p.channels) x.copyWith(params: x.params.copyWith(solo: x.id == channelId && soloOn)),
      ]),
    );
  });

  void renameChannel(int channelId, String name) => edit(
    _l.histRenameChannel,
    (p) => name.trim().isEmpty ? p : p.updateChannel(channelId, (c) => c.copyWith(name: name.trim())),
  );

  void setChannelColor(int channelId, int color) =>
      edit(_l.histChannelColor, (p) => p.updateChannel(channelId, (c) => c.copyWith(color: color)));

  void setChannelGroup(int channelId, String group) =>
      edit(_l.histChannelGroup, (p) => p.updateChannel(channelId, (c) => c.copyWith(group: group.trim())));

  void setChannelSample(
    int channelId, {
    required String sampleId,
    required String name,
    required int rootKey,
    bool rename = true,
  }) => edit(
    _l.histChannelSample,
    (p) => p.updateChannel(channelId, (c) {
      return c.copyWith(
        sampleId: sampleId,
        name: rename ? name : c.name,
        params: c.params.copyWith(rootKey: rootKey),
      );
    }),
  );

  /// Adds a sampler channel after [after] (or at the end); returns its id.
  int addChannel({required String sampleId, required String name, int rootKey = 60, int? after, bool oneShot = true}) {
    final id = state.nextId;
    edit(_l.histAddChannel, (p) {
      final ch = Channel(
        id: id,
        name: name,
        sampleId: sampleId,
        color: p.channels.length % 8,
        params: ChannelParams(rootKey: rootKey, oneShot: oneShot),
      );
      final list = [...p.channels];
      final at = after == null ? list.length : p.indexOfChannel(after) + 1;
      list.insert(at.clamp(0, list.length), ch);
      return p.copyWith(channels: List.unmodifiable(list), nextId: p.nextId + 1);
    });
    return id;
  }

  int cloneChannel(int channelId) {
    final src = state.channelById(channelId);
    if (src == null) return -1;
    final id = state.nextId;
    edit(_l.histCloneChannel, (p) {
      final list = [...p.channels]
        ..insert(p.indexOfChannel(channelId) + 1, src.copyWith(id: id, name: _l.channelCopyName(src.name)));
      return p.copyWith(
        channels: List.unmodifiable(list),
        patterns: List.unmodifiable([
          for (final pat in p.patterns)
            pat.notesOf(channelId).isEmpty ? pat : pat.withNotes(id, pat.notesOf(channelId)),
        ]),
        nextId: p.nextId + 1,
      );
    });
    return id;
  }

  void deleteChannels(Iterable<int> ids) {
    final set = ids.toSet();
    if (set.isEmpty) return;
    edit(
      _l.histDeleteChannel,
      (p) => p.copyWith(
        channels: List.unmodifiable([
          for (final c in p.channels)
            if (!set.contains(c.id)) c,
        ]),
        patterns: List.unmodifiable([
          for (final pat in p.patterns)
            pat.copyWith(
              notes: Map.unmodifiable({
                for (final e in pat.notes.entries)
                  if (!set.contains(e.key)) e.key: e.value,
              }),
            ),
        ]),
      ),
    );
  }

  /// Adds an instrument channel (Trio, Orbit, Kitbox, SoundFont) after
  /// [after] or at the end; returns its id.
  int addInstrumentChannel(Instrument instrument, String name, {int? after}) {
    final id = state.nextId;
    edit(_l.histAddChannel, (p) {
      final ch = Channel(
        id: id,
        name: name,
        color: p.channels.length % 8,
        // Synths are played from the piano roll: no one-shot.
        params: const ChannelParams(oneShot: false),
        instrument: instrument,
      );
      final list = [...p.channels];
      final at = after == null ? list.length : p.indexOfChannel(after) + 1;
      list.insert(at.clamp(0, list.length), ch);
      return p.copyWith(channels: List.unmodifiable(list), nextId: p.nextId + 1);
    });
    return id;
  }

  void setInstrument(int channelId, Instrument instrument, {Object? mergeKey, String? name}) =>
      edit(_l.histInstrument, (p) {
        final c = p.channelById(channelId);
        if (c == null || (c.instrument == instrument && (name == null || name == c.name))) return p;
        return p.updateChannel(channelId, (c) => c.copyWith(instrument: instrument, name: name));
      }, mergeKey: mergeKey);

  /// One synth knob. Drags pass a [mergeKey] so they are one undo step.
  void setInstrumentValue(int channelId, String param, double value, {Object? mergeKey}) {
    final c = state.channelById(channelId);
    if (c == null) return;
    setInstrument(channelId, c.instrument.withValue(param, value), mergeKey: mergeKey ?? 'inst:$param:$channelId');
  }

  void setKitPad(int channelId, int pad, KitPad value, {Object? mergeKey}) {
    final c = state.channelById(channelId);
    if (c == null) return;
    setInstrument(channelId, c.instrument.withPad(pad, value), mergeKey: mergeKey);
  }

  // ---- notes (piano roll, recording) -----------------------------------

  /// Replaces a channel's notes in the current pattern. The pattern grows
  /// (whole bars) to hold notes that end past it.
  void setNotes(int channelId, List<Note> notes, {String? label, Object? mergeKey}) => edit(label ?? _l.histNotes, (p) {
    final pat = p.pattern;
    if (listEquals(pat.notesOf(channelId), notes)) return p;
    var steps = pat.steps;
    final end = notes.fold<int>(0, (m, n) => n.end > m ? n.end : m);
    if (end > pat.lengthTicks) steps = ((end + stepTicks * 16 - 1) ~/ (stepTicks * 16)) * 16;
    return p.updatePattern((x) => x.withNotes(channelId, notes).copyWith(steps: steps.clamp(1, 512)));
  }, mergeKey: mergeKey);

  /// Adds recorded notes to the current pattern. A whole take shares
  /// [mergeKey] and becomes one undo step.
  void addRecordedNotes(int channelId, List<Note> notes, {Object? mergeKey}) {
    if (notes.isEmpty) return;
    setNotes(channelId, [...state.pattern.notesOf(channelId), ...notes], label: _l.histRecord, mergeKey: mergeKey);
  }

  // ---- playlist: tracks ---------------------------------------------------

  /// Adds tracks so that [rows] rows exist (inside an edit).
  Project _ensureRows(Project p, int rows) {
    final a = p.arrangement;
    if (rows <= a.tracks.length) return p;
    var next = p.nextId;
    final list = [...a.tracks];
    while (list.length < rows) {
      list.add(Track(id: next++, name: _digits(_l.trackName(list.length + 1)), color: list.length % 8));
    }
    return p.copyWith(
      arrangement: a.copyWith(tracks: List.unmodifiable(list)),
      nextId: next,
    );
  }

  /// Adds a track after [after] (or at the end); returns its id.
  int addTrack({int? after}) {
    final id = state.nextId;
    edit(_l.histAddTrack, (p) {
      final a = p.arrangement;
      final list = [...a.tracks];
      final at = after == null ? list.length : a.indexOfTrack(after) + 1;
      list.insert(
        at.clamp(0, list.length),
        Track(id: id, name: _digits(_l.trackName(list.length + 1)), color: list.length % 8),
      );
      return p.copyWith(
        arrangement: a.copyWith(tracks: List.unmodifiable(list)),
        nextId: p.nextId + 1,
      );
    });
    return id;
  }

  /// Deletes tracks and the clips on them.
  void deleteTracks(Iterable<int> ids) {
    final set = ids.toSet();
    if (set.isEmpty) return;
    edit(_l.histDeleteTrack, (p) {
      final a = p.arrangement;
      return p.copyWith(
        arrangement: a
            .copyWith(
              tracks: List.unmodifiable([
                for (final t in a.tracks)
                  if (!set.contains(t.id)) t,
              ]),
            )
            .withClips(a.clips.where((c) => !set.contains(c.trackId))),
      );
    });
  }

  void _track(String label, int id, Track Function(Track) f, {Object? mergeKey}) => edit(label, (p) {
    final t = p.arrangement.trackById(id);
    if (t == null) return p;
    final next = f(t);
    return next == t ? p : p.copyWith(arrangement: p.arrangement.updateTrack(id, (_) => next));
  }, mergeKey: mergeKey);

  void renameTrack(int id, String name) {
    if (name.trim().isEmpty) return;
    _track(_l.histRenameTrack, id, (t) => t.copyWith(name: name.trim()));
  }

  void setTrackColor(int id, int color) => _track(_l.histTrackColor, id, (t) => t.copyWith(color: color));

  void setTrackInsert(int id, int insert) =>
      _track(_l.histTrackSettings, id, (t) => t.copyWith(insert: insert.clamp(0, 32)));

  void toggleTrackMute(int id) => _track(_l.histTrackSettings, id, (t) => t.copyWith(mute: !t.mute));

  /// Solo exclusively (or un-solo if this track is the only solo).
  void toggleTrackSolo(int id) => edit(_l.histTrackSettings, (p) {
    final a = p.arrangement;
    final t = a.trackById(id);
    if (t == null) return p;
    final on = !t.solo;
    return p.copyWith(
      arrangement: a.copyWith(
        tracks: List.unmodifiable([for (final x in a.tracks) x.copyWith(solo: x.id == id && on)]),
      ),
    );
  });

  void moveTrack(int id, int delta) => edit(_l.histMoveTrack, (p) {
    final a = p.arrangement;
    final i = a.indexOfTrack(id);
    final j = (i + delta).clamp(0, a.tracks.length - 1);
    if (i < 0 || i == j) return p;
    final list = [...a.tracks];
    list.insert(j, list.removeAt(i));
    return p.copyWith(arrangement: a.copyWith(tracks: List.unmodifiable(list)));
  });

  // ---- playlist: clips ----------------------------------------------------

  /// Adds [clips] (ids are assigned here) on track rows [rows]; rows past
  /// the last track add tracks. Returns the new clip ids.
  List<int> addClips(List<Clip> clips, List<int> rows, {String? label, Object? mergeKey}) {
    if (clips.isEmpty || rows.length != clips.length) return const [];
    final ids = <int>[];
    edit(label ?? _l.histAddClips, (p0) {
      final p = _ensureRows(p0, rows.fold(0, math.max) + 1);
      final a = p.arrangement;
      final first = p.nextId;
      ids
        ..clear()
        ..addAll([for (var i = 0; i < clips.length; i++) first + i]);
      final added = [
        for (var i = 0; i < clips.length; i++) clips[i].copyWith(id: first + i, trackId: a.tracks[rows[i]].id),
      ];
      return p.copyWith(arrangement: a.withClips([...a.clips, ...added]), nextId: first + clips.length);
    }, mergeKey: mergeKey);
    return ids;
  }

  /// Replaces clips by id (move, resize, settings). [rows] moves clips to
  /// track rows, adding tracks past the last one.
  void updateClips(Iterable<Clip> clips, {Map<int, int> rows = const {}, String? label, Object? mergeKey}) {
    final byId = {for (final c in clips) c.id: c};
    if (byId.isEmpty) return;
    edit(label ?? _l.histMoveClips, (p0) {
      final p = rows.isEmpty ? p0 : _ensureRows(p0, rows.values.fold(0, math.max) + 1);
      final a = p.arrangement;
      var changed = p != p0;
      final next = [
        for (final c in a.clips)
          () {
            var n = byId[c.id];
            if (n == null) return c;
            final row = rows[c.id];
            if (row != null) n = n.copyWith(trackId: a.tracks[row].id);
            if (n != c) changed = true;
            return n;
          }(),
      ];
      return changed ? p.copyWith(arrangement: a.withClips(next)) : p0;
    }, mergeKey: mergeKey);
  }

  /// Deletes clips; an erase drag passes one [mergeKey] for the stroke.
  void deleteClips(Iterable<int> ids, {Object? mergeKey}) {
    final set = ids.toSet();
    if (set.isEmpty) return;
    edit(_l.histDeleteClips, (p) {
      final a = p.arrangement;
      if (!a.clips.any((c) => set.contains(c.id))) return p;
      return p.copyWith(arrangement: a.withClips(a.clips.where((c) => !set.contains(c.id))));
    }, mergeKey: mergeKey);
  }

  /// Splits the clips that contain [tick]; returns the ids of the new
  /// right-hand parts.
  List<int> splitClips(Iterable<int> ids, int tick, {required double tempo}) {
    final set = ids.toSet();
    final made = <int>[];
    edit(_l.histSplitClips, (p) {
      final a = p.arrangement;
      var next = p.nextId;
      made.clear();
      final out = <Clip>[];
      for (final c in a.clips) {
        final parts = set.contains(c.id)
            ? splitClip(
                c,
                tick,
                newId: next,
                tempo: tempo,
                patternLength: c.isPattern ? p.patternById(c.patternId)?.lengthTicks ?? 0 : 0,
              )
            : null;
        if (parts == null) {
          out.add(c);
          continue;
        }
        out
          ..add(parts.$1)
          ..add(parts.$2);
        made.add(next++);
      }
      return made.isEmpty ? p : p.copyWith(arrangement: a.withClips(out), nextId: next);
    });
    return made;
  }

  /// Gives a pattern clip its own copy of the pattern; returns the new
  /// pattern's id (null for other clips).
  int? makeUnique(int clipId) {
    final clip = state.arrangement.clipById(clipId);
    final src = clip == null || !clip.isPattern ? null : state.patternById(clip.patternId);
    if (clip == null || src == null) return null;
    final id = state.nextId;
    edit(_l.histMakeUnique, (p) {
      final copy = src.copyWith(id: id, name: _l.patternCopyName(src.name));
      final at = p.indexOfPattern(src.id) + 1;
      final list = [...p.patterns]..insert(at, copy);
      final a = p.arrangement;
      return p.copyWith(
        patterns: List.unmodifiable(list),
        currentPattern: p.currentPattern >= at ? p.currentPattern + 1 : p.currentPattern,
        arrangement: a.withClips([for (final c in a.clips) c.id == clipId ? c.copyWith(patternId: id) : c]),
        nextId: p.nextId + 1,
      );
    });
    return id;
  }

  void setClipsColor(Iterable<int> ids, int color) => _clips(_l.histClipColor, ids, (c) => c.copyWith(color: color));

  void setClipsMuted(Iterable<int> ids, bool muted) => _clips(_l.histMuteClips, ids, (c) => c.copyWith(muted: muted));

  /// Changes one audio clip's settings. Dragged values pass a [mergeKey].
  void setClip(int id, Clip Function(Clip) f, {Object? mergeKey}) =>
      _clips(_l.histClipSettings, [id], f, mergeKey: mergeKey);

  void _clips(String label, Iterable<int> ids, Clip Function(Clip) f, {Object? mergeKey}) {
    final set = ids.toSet();
    if (set.isEmpty) return;
    edit(label, (p) {
      final a = p.arrangement;
      var changed = false;
      final next = [
        for (final c in a.clips)
          () {
            if (!set.contains(c.id)) return c;
            final n = f(c);
            if (n != c) changed = true;
            return n;
          }(),
      ];
      return changed ? p.copyWith(arrangement: a.withClips(next)) : p;
    }, mergeKey: mergeKey);
  }

  // ---- playlist: markers and loop -------------------------------------------

  int addMarker(int tick, {String? name}) {
    final id = state.nextId;
    edit(_l.histAddMarker, (p) {
      final a = p.arrangement;
      final m = Marker(id: id, tick: math.max(0, tick), name: name ?? _digits(_l.markerName(a.markers.length + 1)));
      return p.copyWith(arrangement: a.withMarkers([...a.markers, m]), nextId: p.nextId + 1);
    });
    return id;
  }

  void _marker(String label, int id, Marker Function(Marker) f, {Object? mergeKey}) => edit(label, (p) {
    final a = p.arrangement;
    if (!a.markers.any((m) => m.id == id)) return p;
    return p.copyWith(arrangement: a.withMarkers([for (final m in a.markers) m.id == id ? f(m) : m]));
  }, mergeKey: mergeKey);

  void renameMarker(int id, String name) {
    if (name.trim().isEmpty) return;
    _marker(_l.histRenameMarker, id, (m) => m.copyWith(name: name.trim()));
  }

  void moveMarker(int id, int tick, {Object? mergeKey}) =>
      _marker(_l.histMoveMarker, id, (m) => m.copyWith(tick: math.max(0, tick)), mergeKey: mergeKey);

  void deleteMarker(int id) => edit(_l.histDeleteMarker, (p) {
    final a = p.arrangement;
    if (!a.markers.any((m) => m.id == id)) return p;
    return p.copyWith(arrangement: a.withMarkers(a.markers.where((m) => m.id != id)));
  });

  /// Sets the loop range; an empty range (end ≤ start) loops the whole
  /// song.
  void setLoopRange(int start, int end, {Object? mergeKey}) => edit(_l.histLoopRange, (p) {
    final a = p.arrangement;
    final s = math.max(0, start);
    final e = end > s ? end : 0;
    final s2 = end > s ? s : 0;
    if (a.loopStart == s2 && a.loopEnd == e) return p;
    return p.copyWith(
      arrangement: a.copyWith(loopStart: s2, loopEnd: e),
    );
  }, mergeKey: mergeKey);

  // ---- mixer: inserts -------------------------------------------------------

  void _insert(String label, int index, MixerInsert Function(MixerInsert) f, {Object? mergeKey}) => edit(label, (p) {
    final m = p.mixer.update(index, f);
    return identical(m, p.mixer) ? p : p.copyWith(mixer: m);
  }, mergeKey: mergeKey);

  void setInsertVolume(int i, double v, {Object? mergeKey}) =>
      _insert(_l.histMixerLevel, i, (x) => x.copyWith(volume: v.clamp(0.0, 1.0)), mergeKey: mergeKey ?? 'ins-vol:$i');

  void setInsertPan(int i, double v, {Object? mergeKey}) =>
      _insert(_l.histMixerLevel, i, (x) => x.copyWith(pan: v.clamp(-1.0, 1.0)), mergeKey: mergeKey ?? 'ins-pan:$i');

  void setInsertWidth(int i, double v, {Object? mergeKey}) =>
      _insert(_l.histMixerLevel, i, (x) => x.copyWith(width: v.clamp(0.0, 2.0)), mergeKey: mergeKey ?? 'ins-width:$i');

  void toggleInsertInvert(int i) => _insert(_l.histMixerSwitch, i, (x) => x.copyWith(invert: !x.invert));

  void toggleInsertMute(int i) => _insert(_l.histMixerSwitch, i, (x) => x.copyWith(mute: !x.mute));

  /// Solo exclusively (or un-solo if [i] is the only solo); [additive]
  /// toggles [i] alone and leaves the others. The master has no solo.
  void toggleInsertSolo(int i, {bool additive = false}) => edit(_l.histMixerSwitch, (p) {
    if (i <= masterInsert || i >= mixerInsertCount) return p;
    final m = p.mixer;
    final on = !m[i].solo;
    var next = m;
    for (var k = 1; k < mixerInsertCount; k++) {
      final want = k == i ? on : (additive ? m[k].solo : false);
      next = next.update(k, (x) => x.copyWith(solo: want));
    }
    return identical(next, m) ? p : p.copyWith(mixer: next);
  });

  void renameInsert(int i, String name) => _insert(_l.histMixerRename, i, (x) => x.copyWith(name: name.trim()));

  void setInsertColor(int i, int color) => _insert(_l.histMixerColor, i, (x) => x.copyWith(color: color));

  // ---- mixer: routing -------------------------------------------------------

  /// Adds or removes the route from → to. A new route is audio unless
  /// [sidechain]; removing the last route silences the insert (as asked).
  void setRoute(int from, int to, {required bool on, bool sidechain = false}) => edit(_l.histRouting, (p) {
    final m = p.mixer;
    final existing = m[from].route(to);
    if (on) {
      if (existing != null && existing.sidechain == sidechain) return p;
      if (existing == null && !m.canRoute(from, to)) return p;
      final route = MixerRoute(to: to, level: existing?.level ?? 1, sidechain: sidechain);
      return p.copyWith(
        mixer: m.update(
          from,
          (x) => x.copyWith(
            routes: List.unmodifiable(
              existing == null ? [...x.routes, route] : [for (final r in x.routes) r.to == to ? route : r],
            ),
          ),
        ),
      );
    }
    if (existing == null) return p;
    return p.copyWith(
      mixer: m.update(from, (x) => x.copyWith(routes: List.unmodifiable(x.routes.where((r) => r.to != to)))),
    );
  });

  void toggleRoute(int from, int to) => setRoute(from, to, on: _mixer[from].route(to) == null);

  /// The selected insert feeds only [to] (its other audio routes go;
  /// sidechain feeds stay).
  void routeOnly(int from, int to) => edit(_l.histRouting, (p) {
    final m = p.mixer;
    if (from <= masterInsert || from == to) return p;
    final keep = [
      for (final r in m[from].routes)
        if (r.sidechain && r.to != to) r,
    ];
    final cleared = m.update(from, (x) => x.copyWith(routes: List.unmodifiable(keep)));
    if (!cleared.canRoute(from, to)) return p;
    final level = m[from].route(to)?.level ?? 1;
    return p.copyWith(
      mixer: cleared.update(
        from,
        (x) => x.copyWith(
          routes: List.unmodifiable([...x.routes, MixerRoute(to: to, level: level)]),
        ),
      ),
    );
  });

  void setRouteLevel(int from, int to, double level, {Object? mergeKey}) => _insert(
    _l.histRouting,
    from,
    (x) => x.copyWith(
      routes: List.unmodifiable([for (final r in x.routes) r.to == to ? r.copyWith(level: level.clamp(0.0, 2.0)) : r]),
    ),
    mergeKey: mergeKey ?? 'route:$from:$to',
  );

  Mixer get _mixer => state.mixer;

  // ---- mixer: effects -------------------------------------------------------

  /// Puts a new effect of [kind] into a slot (replacing what was there);
  /// returns its id.
  int addEffect(int insert, int slot, int kind) {
    final id = state.nextId;
    edit(_l.histAddEffect, (p) {
      if (insert < 0 || insert >= mixerInsertCount || slot < 0 || slot >= fxSlotCount) return p;
      return p.copyWith(
        mixer: p.mixer.update(insert, (x) => x.withSlot(slot, EffectSlot.create(id, kind))),
        nextId: p.nextId + 1,
      );
    });
    return id;
  }

  void removeEffect(int insert, int slot) =>
      _insert(_l.histRemoveEffect, insert, (x) => x.slot(slot) == null ? x : x.withSlot(slot, null));

  /// Moves the effect in slot [from] to slot [to] of the same insert; the
  /// effect there takes its place.
  void moveEffect(int insert, int from, int to) => _insert(_l.histMoveEffect, insert, (x) {
    if (from == to || to < 0 || to >= fxSlotCount) return x;
    final a = x.slot(from), b = x.slot(to);
    return x.withSlot(from, b).withSlot(to, a);
  });

  /// Moves an effect to another insert's slot (drag between strips).
  void moveEffectTo(int effectId, int insert, int slot) => edit(_l.histMoveEffect, (p) {
    final at = p.mixer.locate(effectId);
    if (at == null || (at.$1 == insert && at.$2 == slot)) return p;
    final fx = p.mixer[at.$1].slot(at.$2)!;
    final there = p.mixer[insert].slot(slot);
    var m = p.mixer.update(at.$1, (x) => x.withSlot(at.$2, at.$1 == insert ? there : null));
    m = m.update(insert, (x) => x.withSlot(slot, fx));
    return p.copyWith(mixer: m);
  });

  void _effect(String label, int id, EffectSlot Function(EffectSlot) f, {Object? mergeKey}) => edit(label, (p) {
    final at = p.mixer.locate(id);
    if (at == null) return p;
    final fx = p.mixer[at.$1].slot(at.$2)!;
    final next = f(fx);
    if (next == fx) return p;
    return p.copyWith(mixer: p.mixer.update(at.$1, (x) => x.withSlot(at.$2, next)));
  }, mergeKey: mergeKey);

  void setEffectParam(int id, int index, double value, {Object? mergeKey}) =>
      _effect(_l.histEffectParam, id, (fx) => fx.withParam(index, value), mergeKey: mergeKey ?? 'fx:$id:$index');

  /// Several parameters as one step (an EQ band drag moves frequency and
  /// gain together).
  void setEffectParams(int id, Map<int, double> values, {Object? mergeKey}) =>
      _effect(_l.histEffectParam, id, (fx) => fx.withParams(values), mergeKey: mergeKey);

  void setEffectEnabled(int id, bool on) => _effect(_l.histEffectBypass, id, (fx) => fx.copyWith(enabled: on));

  void setEffectMix(int id, double mix, {Object? mergeKey}) => _effect(
    _l.histEffectParam,
    id,
    (fx) => fx.copyWith(mix: mix.clamp(0.0, 1.0)),
    mergeKey: mergeKey ?? 'fx-mix:$id',
  );

  /// Back to the effect's default settings.
  void resetEffect(int id) => _effect(
    _l.histEffectParam,
    id,
    (fx) => EffectSlot.create(fx.id, fx.kind).copyWith(enabled: fx.enabled, mix: fx.mix),
  );

  void moveChannel(int channelId, int delta) => edit(_l.histMoveChannel, (p) {
    final i = p.indexOfChannel(channelId);
    final j = (i + delta).clamp(0, p.channels.length - 1);
    if (i < 0 || i == j) return p;
    final list = [...p.channels];
    final c = list.removeAt(i);
    list.insert(j, c);
    return p.copyWith(channels: List.unmodifiable(list));
  });
}

/// Localized display name of a built-in sound, null for other ids.
String? builtinSoundName(L10n l, String id) => switch (id) {
  'builtin:kick' => l.soundKick,
  'builtin:kick_punch' => l.soundKickPunch,
  'builtin:snare' => l.soundSnare,
  'builtin:clap' => l.soundClap,
  'builtin:rim' => l.soundRim,
  'builtin:hat_closed' => l.soundHatClosed,
  'builtin:hat_open' => l.soundHatOpen,
  'builtin:shaker' => l.soundShaker,
  'builtin:tom_low' => l.soundTomLow,
  'builtin:tom_mid' => l.soundTomMid,
  'builtin:tom_high' => l.soundTomHigh,
  'builtin:cowbell' => l.soundCowbell,
  'builtin:crash' => l.soundCrash,
  'builtin:sub_bass' => l.soundSubBass,
  'builtin:pluck' => l.soundPluck,
  _ => null,
};
