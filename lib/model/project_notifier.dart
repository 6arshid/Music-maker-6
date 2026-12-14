import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/digits.dart';
import '../core/settings/app_settings.dart';
import '../l10n/app_localizations.dart';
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

  @override
  Project build() => _localizedInitial();

  L10n get _l => lookupL10n(Locale(ref.read(settingsProvider).languageCode));

  /// Localized digits for generated names ("Pattern 2" / «الگو ۲»).
  String _digits(String s) => Digits.localize(s, ref.read(settingsProvider).languageCode);

  Project _localizedInitial() {
    final l = _l;
    final p = Project.initial();
    return p.copyWith(
      channels: [for (final c in p.channels) c.copyWith(name: builtinSoundName(l, c.sampleId!) ?? c.name)],
      patterns: [p.patterns.first.copyWith(name: _digits(l.patternName(1)))],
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

  void deletePattern() => edit(_l.histDeletePattern, (p) {
    if (p.patterns.length <= 1) return p;
    final list = [...p.patterns]..removeAt(p.currentPattern);
    return p.copyWith(
      patterns: List.unmodifiable(list),
      currentPattern: (p.currentPattern - 1).clamp(0, list.length - 1),
    );
  });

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
