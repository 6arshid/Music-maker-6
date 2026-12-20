import 'dart:math' as math;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/digits.dart';
import '../core/settings/app_settings.dart';
import '../engine/engine_api.dart' show RecordedTake;
import '../l10n/app_localizations.dart';
import 'arrange_tools.dart';
import 'comping.dart' as comping;
import 'history.dart';
import 'media.dart';
import 'narration_mix.dart';
import 'project.dart';
import 'sections.dart' as sections;
import 'sections.dart' show Section;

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

  /// Plugins get ids that nothing had before, not even what was undone:
  /// the engine remembers the settings of a plugin by its id.
  int _freshId = 0;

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

  /// Undoes or redoes until [done] steps are done (the history list).
  bool jumpToHistory(int done) {
    final p = history.jumpTo(done);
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
    _freshId = 0;
    state = p;
  }

  void newProject() => replace(_localizedInitial());

  /// Shows [p] without an undo step: hearing an old version, and coming
  /// back from it.
  void preview(Project p) => state = p;

  /// Points references to files that moved at their new place (missing
  /// path → found path), as one undo step.
  void relinkMedia(Map<String, String> moved) => edit(
    _l.histRelinkFiles,
    (p) => p.mapMedia(
      sample: (id) => id.startsWith(fileScheme) && moved.containsKey(id.substring(fileScheme.length))
          ? '$fileScheme${moved[id.substring(fileScheme.length)]}'
          : null,
      font: (path) => moved[path],
    ),
  );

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
    (p) =>
        p.pattern.steps == steps ? p : p.updatePattern((pat) => pat.copyWith(steps: steps.clamp(1, maxPatternSteps))),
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

  void toggleMute(int channelId) => toggleMutes({channelId});

  /// Mutes [ids], or unmutes them when all of them are muted.
  void toggleMutes(Set<int> ids) => edit(_l.histChannelParam, (p) {
    final some = p.channels.where((c) => ids.contains(c.id));
    if (some.isEmpty) return p;
    final mute = !some.every((c) => c.params.mute);
    return p.copyWith(
      channels: List.unmodifiable([
        for (final c in p.channels) ids.contains(c.id) ? c.copyWith(params: c.params.copyWith(mute: mute)) : c,
      ]),
    );
  });

  /// Solo exclusively (or un-solo if this channel is the only solo).
  void toggleSolo(int channelId) => toggleSolos({channelId});

  /// Only [ids] play; or all do again, when [ids] have solo already.
  void toggleSolos(Set<int> ids) => edit(_l.histChannelParam, (p) {
    final some = p.channels.where((c) => ids.contains(c.id));
    if (some.isEmpty) return p;
    final on = !some.every((c) => c.params.solo);
    return p.copyWith(
      channels: List.unmodifiable([
        for (final c in p.channels) c.copyWith(params: c.params.copyWith(solo: on && ids.contains(c.id))),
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

  int cloneChannel(int channelId) => cloneChannels({channelId}).firstOrNull ?? -1;

  /// A copy of each channel (with its notes in every pattern) right after
  /// it, as one undo step; returns the new ids.
  List<int> cloneChannels(Set<int> ids) {
    final made = <int, int>{};
    edit(_l.histCloneChannel, (p) {
      final plugins = p.channels.any((c) => ids.contains(c.id) && c.instrument.plugin != null);
      var next = plugins ? math.max(p.nextId, _freshId) : p.nextId;
      made.clear();
      final list = <Channel>[];
      for (final c in p.channels) {
        list.add(c);
        if (!ids.contains(c.id)) continue;
        made[c.id] = next;
        final plugin = c.instrument.plugin;
        list.add(
          c.copyWith(
            id: next++,
            name: _l.channelCopyName(c.name),
            instrument: plugin == null
                ? null
                : c.instrument.copyWith(plugin: plugin.copyWith(copyOf: channelPluginKey(c.id))),
          ),
        );
      }
      if (made.isEmpty) return p;
      if (plugins) _freshId = next;
      return p.copyWith(
        channels: List.unmodifiable(list),
        patterns: List.unmodifiable([
          for (final pat in p.patterns)
            made.entries.fold(pat, (x, e) => pat.notesOf(e.key).isEmpty ? x : x.withNotes(e.value, pat.notesOf(e.key))),
        ]),
        nextId: next,
      );
    });
    return made.values.toList();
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
    final id = instrument.plugin == null ? state.nextId : _pluginId();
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
      return p.copyWith(channels: List.unmodifiable(list), nextId: id + 1);
    });
    return id;
  }

  /// Adds what a preset holds, as one undo step: [channels] after channel
  /// [after] (or at the end; colour −1 = the next one), and as many
  /// [effects] as [insert] has free slots. An insert that was not touched
  /// yet takes its levels and its name from [levels] too. Returns the ids
  /// of the channels and how many effects there was room for.
  ({List<int> channels, int effects}) addPreset(
    String label, {
    required List<Channel> channels,
    required List<EffectSlot> effects,
    required int insert,
    MixerInsert? levels,
    int? after,
  }) {
    final plugins = channels.any((c) => c.instrument.plugin != null) || effects.any((x) => x.plugin != null);
    var next = plugins ? math.max(state.nextId, _freshId) : state.nextId;
    final ids = [for (final _ in channels) next++];
    final target = state.mixer[insert];
    final free = [
      for (var k = 0; k < fxSlotCount; k++)
        if (target.slot(k) == null) k,
    ];
    final fitting = [for (final fx in effects.take(free.length)) fx.copyWith(id: next++)];
    if (ids.isEmpty && fitting.isEmpty) return (channels: const [], effects: 0);
    edit(label, (p) {
      final list = [...p.channels];
      final at = after == null ? list.length : p.indexOfChannel(after) + 1;
      list.insertAll(at.clamp(0, list.length), [
        for (final (i, ch) in channels.indexed)
          ch.copyWith(id: ids[i], color: ch.color < 0 ? (p.channels.length + i) % 8 : ch.color),
      ]);
      return p.copyWith(
        channels: List.unmodifiable(list),
        mixer: fitting.isEmpty
            ? p.mixer
            : p.mixer.update(insert, (x) {
                final untouched =
                    x.effectCount == 0 && x.sameParams(const MixerInsert().copyWith(mute: x.mute, solo: x.solo));
                var out = x;
                if (untouched && levels != null) {
                  out = out.copyWith(
                    volume: levels.volume,
                    pan: levels.pan,
                    width: levels.width,
                    invert: levels.invert,
                    name: insert != masterInsert && x.name.isEmpty ? levels.name : null,
                  );
                }
                for (final (i, fx) in fitting.indexed) {
                  out = out.withSlot(free[i], fx);
                }
                return out;
              }),
        nextId: next,
      );
    });
    if (plugins) _freshId = next;
    return (channels: ids, effects: fitting.length);
  }

  int _pluginId() {
    final id = math.max(state.nextId, _freshId);
    _freshId = id + 1;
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
  void setNotes(int channelId, List<Note> notes, {String? label, Object? mergeKey}) =>
      setNotesOf({channelId: notes}, label: label, mergeKey: mergeKey);

  /// [setNotes] for several channels, as one undo step.
  void setNotesOf(Map<int, List<Note>> notes, {String? label, Object? mergeKey}) => edit(label ?? _l.histNotes, (p) {
    final pat = p.pattern;
    if (notes.entries.every((e) => listEquals(pat.notesOf(e.key), e.value))) return p;
    var steps = pat.steps;
    final end = notes.values.expand((list) => list).fold<int>(0, (m, n) => n.end > m ? n.end : m);
    if (end > pat.lengthTicks) steps = ((end + stepTicks * 16 - 1) ~/ (stepTicks * 16)) * 16;
    return p.updatePattern((x) {
      for (final e in notes.entries) {
        x = x.withNotes(e.key, e.value);
      }
      return x.copyWith(steps: steps.clamp(1, maxPatternSteps));
    });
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
  void deleteClips(Iterable<int> ids, {String? label, Object? mergeKey}) {
    final set = ids.toSet();
    if (set.isEmpty) return;
    edit(label ?? _l.histDeleteClips, (p) {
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

  // ---- automation -----------------------------------------------------------

  /// Sets values the engine already plays (automation lanes, at a stop)
  /// without an undo step.
  void applyAutomation(Project Function(Project) f) {
    final next = f(state);
    if (!identical(next, state)) state = next;
  }

  /// A new automation clip of [target] holding knob position [value] over
  /// [start, start + length), on a free track. Returns its id.
  int addAutomationClip(String target, String name, double value, int start, int length) {
    var id = -1;
    final len = math.max(minClipTicks, length);
    final s = math.max(0, start);
    edit(_l.histAddAutomation, (p0) {
      final row = automationRow(p0.arrangement, target, s, s + len);
      final p = _ensureRows(p0, row + 1);
      id = p.nextId;
      final v = value.clamp(0.0, 1.0);
      final clip = Clip(
        id: id,
        trackId: p.arrangement.tracks[row].id,
        kind: ClipKind.automation,
        start: s,
        length: len,
        target: target,
        name: name,
        points: List.unmodifiable([AutoPoint(0, v), AutoPoint(len, v)]),
      );
      return p.copyWith(arrangement: p.arrangement.withClips([...p.arrangement.clips, clip]), nextId: id + 1);
    });
    return id;
  }

  /// [p] with recorded automation: every pass becomes a clip that replaces
  /// what its target's clips held over its range (later passes win).
  Project withAutomationTakes(
    Project p0,
    List<({String target, String name, List<List<(double, double)>> passes})> takes,
  ) {
    var p = p0;
    for (final take in takes) {
      for (final pass in take.passes) {
        final clip = clipFromPass(pass, take.target, take.name);
        if (clip == null) continue;
        final cut = punchAutomation(p.arrangement.clips, take.target, clip.start, clip.end, nextId: p.nextId);
        p = p.copyWith(arrangement: p.arrangement.withClips(cut.clips), nextId: cut.nextId);
        final row = automationRow(p.arrangement, take.target, clip.start, clip.end);
        p = _ensureRows(p, row + 1);
        final id = p.nextId;
        final placed = clip.copyWith(id: id, trackId: p.arrangement.tracks[row].id);
        p = p.copyWith(arrangement: p.arrangement.withClips([...p.arrangement.clips, placed]), nextId: id + 1);
      }
    }
    return p;
  }

  /// Adds recorded automation as one undo step.
  void addAutomationTakes(List<({String target, String name, List<List<(double, double)>> passes})> takes) =>
      edit(_l.histRecordAutomation, (p) => withAutomationTakes(p, takes));

  /// Sets an automatable parameter to knob position [norm] (MIDI
  /// controllers). Moves of one parameter merge into one undo step.
  void setAutomatedValue(String target, double norm) {
    final t = AutoTarget.resolve(target, state);
    if (t == null || t.isTempo) return;
    edit(_l.histMidiControl, (p) => t.write(p, norm), mergeKey: 'midi:$target');
  }

  /// Binds MIDI controller [source] to [target]; a controller drives one
  /// parameter and a parameter listens to one controller.
  void setMidiLink(int source, String target, String name) => edit(_l.histMidiLearn, (p) {
    final link = MidiLink(source: source, target: target, name: name);
    if (p.midiLinks.contains(link)) return p;
    return p.copyWith(
      midiLinks: List.unmodifiable([
        for (final m in p.midiLinks)
          if (m.source != source && m.target != target) m,
        link,
      ]),
    );
  });

  void removeMidiLinks(String target) => edit(_l.histMidiForget, (p) {
    if (!p.midiLinks.any((m) => m.target == target)) return p;
    return p.copyWith(midiLinks: List.unmodifiable(p.midiLinks.where((m) => m.target != target)));
  });

  /// Replaces an automation clip's points (the curve editor).
  void setAutomationPoints(int clipId, List<AutoPoint> points, {Object? mergeKey}) => _clips(
    _l.histEditAutomation,
    [clipId],
    (c) => c.isAutomation ? c.copyWith(points: sortPoints(points)) : c,
    mergeKey: mergeKey,
  );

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

  // ---- playlist: sections ---------------------------------------------------

  void duplicateSection(Section s, {required double tempo}) =>
      edit(_l.histDuplicateSection, (p) => sections.duplicateSection(p, s, tempo: tempo));

  void copySection(Section s, int at, {required double tempo}) =>
      edit(_l.histCopySection, (p) => sections.copySection(p, s, math.max(0, at), tempo: tempo));

  void moveSection(Section s, int at, {required double tempo}) =>
      edit(_l.histMoveSection, (p) => sections.moveSection(p, s, math.max(0, at), tempo: tempo));

  void deleteSection(Section s, {required double tempo}) =>
      edit(_l.histDeleteSection, (p) => sections.deleteSection(p, s, tempo: tempo));

  // ---- playlist: take lanes and comping -------------------------------------

  /// Makes take [key] the one heard on [trackId] in [from, to).
  void compTake(
    int trackId,
    String key,
    int from,
    int to, {
    required double tempo,
    double? Function(String sampleId)? secondsOfSample,
    Object? mergeKey,
  }) => edit(_l.histComp, (p) {
    final q = comping.compRange(p, trackId, key, from, to, tempo: tempo, secondsOfSample: secondsOfSample);
    return identical(q, p) ? p : comping.tidyTakes(q, trackId, tempo: tempo);
  }, mergeKey: mergeKey);

  // ---- playlist: chord track, lyrics, comments -----------------------------

  int addChord(int tick, int length, int root, String quality, {int bass = -1}) {
    final id = state.nextId;
    edit(_l.histAddChord, (p) {
      final a = p.arrangement;
      final c = ChordEvent(
        id: id,
        tick: math.max(0, tick),
        length: math.max(1, length),
        root: root % 12,
        quality: quality,
        bass: bass,
      );
      return p.copyWith(arrangement: a.withChords([...a.chords, c]), nextId: p.nextId + 1);
    });
    return id;
  }

  /// Replaces the chords in [start, end) (whole song when [end] ≤ 0) with
  /// [chords] (their ids are given here), as one step.
  void setChords(List<ChordEvent> chords, {int start = 0, int end = 0, String? label}) =>
      edit(label ?? _l.histSetChords, (p) {
        final a = p.arrangement;
        var next = p.nextId;
        final kept = [
          for (final c in a.chords)
            if (end > start && (c.tick < start || c.tick >= end)) c,
        ];
        return p.copyWith(
          arrangement: a.withChords([...kept, for (final c in chords) c.copyWith(id: next++)]),
          nextId: next,
        );
      });

  void updateChord(int id, ChordEvent Function(ChordEvent) f, {Object? mergeKey, String? label}) =>
      edit(label ?? _l.histEditChord, (p) {
        final a = p.arrangement;
        if (!a.chords.any((c) => c.id == id)) return p;
        return p.copyWith(arrangement: a.withChords([for (final c in a.chords) c.id == id ? f(c) : c]));
      }, mergeKey: mergeKey);

  void deleteChord(int id) => edit(_l.histDeleteChord, (p) {
    final a = p.arrangement;
    if (!a.chords.any((c) => c.id == id)) return p;
    return p.copyWith(arrangement: a.withChords(a.chords.where((c) => c.id != id)));
  });

  int addLyric(int tick, int length, String text) {
    final id = state.nextId;
    edit(_l.histAddLyric, (p) {
      final a = p.arrangement;
      final c = LyricLine(id: id, tick: math.max(0, tick), length: math.max(1, length), text: text);
      return p.copyWith(arrangement: a.withLyrics([...a.lyrics, c]), nextId: p.nextId + 1);
    });
    return id;
  }

  void updateLyric(int id, LyricLine Function(LyricLine) f, {Object? mergeKey, String? label}) =>
      edit(label ?? _l.histEditLyric, (p) {
        final a = p.arrangement;
        if (!a.lyrics.any((c) => c.id == id)) return p;
        return p.copyWith(arrangement: a.withLyrics([for (final c in a.lyrics) c.id == id ? f(c) : c]));
      }, mergeKey: mergeKey);

  void deleteLyric(int id) => edit(_l.histDeleteLyric, (p) {
    final a = p.arrangement;
    if (!a.lyrics.any((c) => c.id == id)) return p;
    return p.copyWith(arrangement: a.withLyrics(a.lyrics.where((c) => c.id != id)));
  });

  int addComment(int tick, String text, {String author = ''}) {
    final id = state.nextId;
    edit(_l.histAddComment, (p) {
      final a = p.arrangement;
      final c = TimelineComment(
        id: id,
        tick: math.max(0, tick),
        text: text,
        author: author,
        at: DateTime.now().toUtc().toIso8601String(),
      );
      return p.copyWith(arrangement: a.withComments([...a.comments, c]), nextId: p.nextId + 1);
    });
    return id;
  }

  void updateComment(int id, TimelineComment Function(TimelineComment) f, {Object? mergeKey, String? label}) =>
      edit(label ?? _l.histEditComment, (p) {
        final a = p.arrangement;
        if (!a.comments.any((c) => c.id == id)) return p;
        return p.copyWith(arrangement: a.withComments([for (final c in a.comments) c.id == id ? f(c) : c]));
      }, mergeKey: mergeKey);

  void deleteComment(int id) => edit(_l.histDeleteComment, (p) {
    final a = p.arrangement;
    if (!a.comments.any((c) => c.id == id)) return p;
    return p.copyWith(arrangement: a.withComments(a.comments.where((c) => c.id != id)));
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

  // ---- mixer: audio input and recording ------------------------------------

  /// The input of insert [i]: device channel [left] (−1 = none) and
  /// [right] (−1 = mono). Taking the input away also disarms.
  void setInsertInput(int i, int left, int right) => _insert(_l.histRouting, i, (x) {
    if (i <= masterInsert) return x;
    final l = left.clamp(-1, MixerInsert.maxInputChannel);
    final r = l < 0 ? -1 : right.clamp(-1, MixerInsert.maxInputChannel);
    return x.copyWith(inputLeft: l, inputRight: r, arm: l < 0 ? false : null, monitor: l < 0 ? false : null);
  });

  void toggleInsertArm(int i) => _insert(_l.histMixerSwitch, i, (x) => i <= masterInsert ? x : x.copyWith(arm: !x.arm));

  void toggleInsertMonitor(int i) =>
      _insert(_l.histMixerSwitch, i, (x) => i <= masterInsert ? x : x.copyWith(monitor: !x.monitor));

  String _insertLabel(Project p, int i) {
    final ins = p.mixer[i];
    return ins.name.isNotEmpty ? ins.name : _digits(_l.mixInsertN('$i'));
  }

  /// [p] with finished recordings: every region of a take becomes an audio
  /// clip on the first track that plays through the take's insert (a new
  /// one if none does). The clip skips the measured round trip plus
  /// [offsetSecs] of its file, so what was played lands where it was
  /// heard. A new take replaces what it covers: the covered parts of
  /// earlier clips stay, muted, as alternative takes ([tempo] places the
  /// cuts in their audio).
  Project withRecordedTakes(Project p0, List<RecordedTake> takes, {double offsetSecs = 0, required double tempo}) {
    var p = p0;
    for (final take in takes) {
      final rate = take.sampleRate > 0 ? take.sampleRate : 48000;
      final shift = math.max(0.0, take.latency) + offsetSecs;
      for (final f in take.files) {
        final insert = f.insert;
        if (insert <= masterInsert || insert >= mixerInsertCount) continue;
        var a = p.arrangement;
        var row = a.tracks.indexWhere((t) => t.insert == insert);
        if (row < 0) {
          final id = p.nextId;
          final track = Track(id: id, name: _insertLabel(p, insert), color: a.tracks.length % 8, insert: insert);
          a = a.copyWith(tracks: List.unmodifiable([...a.tracks, track]));
          p = p.copyWith(arrangement: a, nextId: id + 1);
          row = a.tracks.length - 1;
        }
        final trackId = a.tracks[row].id;
        var n = a.clips.where((c) => c.trackId == trackId && c.isAudio).length + 1;
        for (final r in take.regions) {
          final start = math.max(0, r.tickStart.round());
          final end = r.tickEnd.round();
          if (end - start < minClipTicks) continue;
          final clip = Clip(
            id: p.nextId,
            trackId: trackId,
            kind: ClipKind.audio,
            start: start,
            length: end - start,
            sampleId: 'file:${f.path}',
            name: _l.recTakeName(_insertLabel(p, insert), _digits('$n')),
            sourceOffset: math.max(0.0, r.frameStart / rate + shift),
          );
          var next = clip.id + 1;
          final out = <Clip>[];
          for (final c in p.arrangement.clips) {
            if (c.trackId != trackId || !c.isAudio || c.muted || c.start >= clip.end || c.end <= clip.start) {
              out.add(c);
              continue;
            }
            final parts = [c];
            for (final cut in [clip.start, clip.end]) {
              final last = parts.removeLast();
              final split = splitClip(last, cut, newId: next, tempo: tempo);
              if (split == null) {
                parts.add(last);
              } else {
                parts
                  ..add(split.$1)
                  ..add(split.$2);
                next++;
              }
            }
            for (final part in parts) {
              final covered = math.min(part.end, clip.end) - math.max(part.start, clip.start);
              out.add(covered * 2 >= part.length ? part.copyWith(muted: true) : part);
            }
          }
          out.add(clip);
          p = p.copyWith(arrangement: p.arrangement.withClips(out), nextId: next);
          n++;
        }
      }
    }
    return p;
  }

  /// Adds finished recordings as one undo step.
  void addRecordedTakes(List<RecordedTake> takes, {double offsetSecs = 0, required double tempo}) =>
      edit(_l.histRecordAudio, (p) => withRecordedTakes(p, takes, offsetSecs: offsetSecs, tempo: tempo));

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
    _addEffect(insert, slot, EffectSlot.create(id, kind));
    return id;
  }

  /// Puts a plugin into a slot; returns the id of the effect.
  int addPluginEffect(int insert, int slot, PluginUse plugin) {
    final id = _pluginId();
    _addEffect(insert, slot, EffectSlot.plugin(id, plugin));
    return id;
  }

  void _addEffect(int insert, int slot, EffectSlot fx) => edit(_l.histAddEffect, (p) {
    if (insert < 0 || insert >= mixerInsertCount || slot < 0 || slot >= fxSlotCount) return p;
    return p.copyWith(mixer: p.mixer.update(insert, (x) => x.withSlot(slot, fx)), nextId: fx.id + 1);
  });

  /// Keeps what automation has to know about a parameter of plugin [key],
  /// before the parameter is automated or linked. No undo step: nothing
  /// changes yet.
  void knowPluginParam(String key, int param, PluginParamRange range) {
    final next = state.mapPlugins((k, use) => k == key ? use.withParam(param, range) : use);
    if (!identical(next, state)) state = next;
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
    (fx) => fx.plugin != null
        ? fx
        : EffectSlot.create(fx.id, fx.kind).copyWith(enabled: fx.enabled, mix: fx.mix).withFile(fx.file),
  );

  /// The file an effect runs (the amp modeler's model); null for none.
  void setEffectFile(int id, String? path) => _effect(_l.histAmpModel, id, (fx) => fx.withFile(path));

  void moveChannel(int channelId, int delta) => moveChannels({channelId}, delta);

  /// Moves channels up or down the rack by [delta] places, keeping their
  /// order; they stop together at the edge.
  void moveChannels(Set<int> ids, int delta) => edit(_l.histMoveChannel, (p) {
    final at = [
      for (final (i, c) in p.channels.indexed)
        if (ids.contains(c.id)) i,
    ];
    if (at.isEmpty) return p;
    final d = delta.clamp(-at.first, p.channels.length - 1 - at.last);
    if (d == 0) return p;
    final list = [
      for (final c in p.channels)
        if (!ids.contains(c.id)) c,
    ];
    // Each lands [d] places from where it was.
    for (final i in at) {
      list.insert(i + d, p.channels[i]);
    }
    return p.copyWith(channels: List.unmodifiable(list));
  });

  // ---- narration ------------------------------------------------------------

  /// What the narration setup names the narrator track, its insert and the
  /// music bus, in the UI language.
  NarrationNames get narrationNames =>
      NarrationNames(track: _l.narrTrackName, narratorInsert: _l.narrInsertName, musicInsert: _l.narrMusicBusName);

  Project _withScript(Project p, NarrationScript s) => identical(s, p.narration) ? p : p.copyWith(narration: s);

  void setNarrationSettings(NarrationSettings Function(NarrationSettings) f, {Object? mergeKey}) => edit(
    _l.histNarrationSettings,
    (p) => _withScript(p, p.narration.copyWith(settings: f(p.narration.settings))),
    mergeKey: mergeKey,
  );

  /// Adds script lines after line [after] (or at the end); returns their
  /// ids.
  List<int> addNarrationLines(List<String> texts, {int? after}) {
    if (texts.isEmpty) return const [];
    final first = state.nextId;
    edit(_l.histNarrationAddLines, (p) {
      final lines = [...p.narration.lines];
      final at = after == null ? lines.length : p.narration.indexOf(after) + 1;
      lines.insertAll(at.clamp(0, lines.length), [
        for (var i = 0; i < texts.length; i++) NarrationLine(id: p.nextId + i, text: texts[i]),
      ]);
      return p.copyWith(
        narration: p.narration.copyWith(lines: List.unmodifiable(lines)),
        nextId: p.nextId + texts.length,
      );
    });
    return [for (var i = 0; i < texts.length; i++) first + i];
  }

  /// Typing in a line: one undo step per line until another edit.
  void setNarrationText(int lineId, String text) => edit(
    _l.histNarrationText,
    (p) => _withScript(p, p.narration.updateLine(lineId, (l) => l.copyWith(text: text))),
    mergeKey: 'narration-text:$lineId',
  );

  /// Removes lines (their clips stay on the playlist).
  void deleteNarrationLines(Iterable<int> ids) {
    final set = ids.toSet();
    if (set.isEmpty) return;
    edit(_l.histNarrationDeleteLines, (p) {
      final lines = [
        for (final l in p.narration.lines)
          if (!set.contains(l.id)) l,
      ];
      if (lines.length == p.narration.lines.length) return p;
      return p.copyWith(narration: p.narration.copyWith(lines: List.unmodifiable(lines)));
    });
  }

  void moveNarrationLine(int id, int delta) => edit(_l.histNarrationMoveLine, (p) {
    final lines = [...p.narration.lines];
    final i = p.narration.indexOf(id);
    final j = (i + delta).clamp(0, lines.length - 1);
    if (i < 0 || i == j) return p;
    lines.insert(j, lines.removeAt(i));
    return p.copyWith(narration: p.narration.copyWith(lines: List.unmodifiable(lines)));
  });

  /// [p] with the clips that played [before]'s takes playing [after]'s
  /// chosen take from its start (position, track, gain and colour kept).
  Project _followTake(Project p, NarrationLine before, NarrationLine after, double tempo) {
    final take = after.take;
    if (take == null) return p;
    final clips = placedClips(p, before);
    if (clips.isEmpty) return p;
    final name = narrationClipName(take.text);
    final byId = <int, Clip>{};
    for (final c in clips) {
      if (c.sampleId == take.sampleId && c.name == name) continue;
      final fresh = c.copyWith(sampleId: take.sampleId, name: name, sourceOffset: 0);
      final length = naturalAudioLength(fresh, take.seconds, tempo);
      byId[c.id] = fresh.copyWith(
        length: length,
        fadeIn: math.min(c.fadeIn, length),
        fadeOut: math.min(c.fadeOut, length),
      );
    }
    if (byId.isEmpty) return p;
    return p.copyWith(arrangement: p.arrangement.withClips([for (final c in p.arrangement.clips) byId[c.id] ?? c]));
  }

  /// Adds a finished take to line [lineId] and chooses it; the line's
  /// clips on the playlist switch to it. Returns the take id, or null when
  /// the line is gone (deleted or undone while the take was made).
  int? addNarrationTake(int lineId, NarrationTake take, {required double tempo}) {
    if (state.narration.line(lineId) == null) return null;
    final id = state.nextId;
    edit(_l.histNarrationTake, (p) {
      final before = p.narration.line(lineId);
      if (before == null) return p;
      final t = take.copyWith(id: p.nextId);
      final after = before.copyWith(takes: List.unmodifiable([...before.takes, t]), selected: t.id);
      final q = p.copyWith(narration: p.narration.updateLine(lineId, (_) => after), nextId: p.nextId + 1);
      return _followTake(q, before, after, tempo);
    });
    return id;
  }

  /// Chooses another take of a line; its clips follow.
  void selectNarrationTake(int lineId, int takeId, {required double tempo}) => edit(_l.histNarrationChooseTake, (p) {
    final before = p.narration.line(lineId);
    if (before == null || before.take?.id == takeId || !before.takes.any((t) => t.id == takeId)) return p;
    final after = before.copyWith(selected: takeId);
    return _followTake(p.copyWith(narration: p.narration.updateLine(lineId, (_) => after)), before, after, tempo);
  });

  /// Forgets a take (its file stays on disk). Clips that played it switch
  /// to the line's remaining choice.
  void deleteNarrationTake(int lineId, int takeId, {required double tempo}) => edit(_l.histNarrationDeleteTake, (p) {
    final before = p.narration.line(lineId);
    if (before == null) return p;
    final takes = [
      for (final t in before.takes)
        if (t.id != takeId) t,
    ];
    if (takes.length == before.takes.length) return p;
    final after = before.copyWith(
      takes: List.unmodifiable(takes),
      selected: before.selected == takeId ? -1 : before.selected,
    );
    return _followTake(p.copyWith(narration: p.narration.updateLine(lineId, (_) => after)), before, after, tempo);
  });

  /// Places the chosen takes of [lineIds] on the narrator track (made with
  /// its insert and voice chain if needed), from tick [from] one after
  /// another or on the markers (see [NarrationSettings.placement] and
  /// [narrationStarts]), as one undo step. Lines without a take or already
  /// on the playlist are left out. Returns the new clip ids: empty when
  /// nothing was placed, or when no mixer insert is free for the narrator.
  ///
  /// [placement] counts instead of the setting when given; with the same
  /// [mergeKey] several calls are one undo step.
  List<int> insertNarration(
    List<int> lineIds, {
    required int from,
    required double tempo,
    NarrationPlacement? placement,
    String? label,
    Object? mergeKey,
  }) {
    final ids = <int>[];
    edit(label ?? _l.histNarrationInsert, mergeKey: mergeKey, (p0) {
      ids.clear();
      final lines = [
        for (final id in lineIds)
          if (p0.narration.line(id) case final l? when l.take != null && placedClips(p0, l).isEmpty) l,
      ];
      if (lines.isEmpty) return p0;
      final p = ensureNarrator(p0, narrationNames);
      final track = narratorTrack(p);
      if (track == null || track.insert <= masterInsert) return p0;
      final s = p.narration.settings;
      final protos = [
        for (final l in lines)
          Clip(
            id: 0,
            trackId: track.id,
            kind: ClipKind.audio,
            start: 0,
            length: 1,
            sampleId: l.take!.sampleId,
            name: narrationClipName(l.take!.text),
          ),
      ];
      final lengths = [
        for (var k = 0; k < lines.length; k++) naturalAudioLength(protos[k], lines[k].take!.seconds, tempo),
      ];
      final starts = narrationStarts(
        lengths: lengths,
        from: from,
        gapTicks: (s.gapSecs * tempo / 60 * ppq).round(),
        markers: (placement ?? s.placement) == NarrationPlacement.markers
            ? [for (final m in p.arrangement.markers) m.tick]
            : const [],
        occupied: [
          for (final c in p.arrangement.clips)
            if (c.trackId == track.id) (c.start, c.end),
        ],
      );
      var next = p.nextId;
      final added = [
        for (var k = 0; k < lines.length; k++) protos[k].copyWith(id: next++, start: starts[k], length: lengths[k]),
      ];
      ids.addAll([for (final c in added) c.id]);
      return p.copyWith(arrangement: p.arrangement.withClips([...p.arrangement.clips, ...added]), nextId: next);
    });
    return ids;
  }

  /// Turns ducking on (setting it up the first time: narrator, music bus,
  /// sidechain) or off (bypassed). False when it could not be set up
  /// because no mixer insert is free.
  bool setNarrationDucking(bool on, {required double depthDb}) {
    if (!on) {
      edit(_l.histNarrationDucking, withoutDucking);
      return true;
    }
    final next = withDucking(state, narrationNames, depthDb: depthDb);
    if (next == null) return false;
    edit(_l.histNarrationDucking, (_) => next);
    return true;
  }

  void setNarrationDuckDepth(double depthDb, {Object? mergeKey}) =>
      edit(_l.histNarrationDucking, (p) => withDuckDepth(p, depthDb), mergeKey: mergeKey);

  /// Moves music that plays straight into the master onto the music bus.
  void routeMusicToDuckBus() => edit(_l.histRouting, routeMusicThroughBus);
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
