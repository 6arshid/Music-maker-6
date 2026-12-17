import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../../model/narration_mix.dart';
import '../../model/project.dart';
import 'note_text.dart';
import 'tool_args.dart';

/// What the assistant's tools do to a project, as pure functions. Each
/// returns the changed project and a short report for the model, or throws
/// a [ToolError] that says what to do differently; nothing is half done.
typedef SongEdit = ({Project project, String report});

/// Names given to what the tools create (localized by the caller).
class SongNames {
  const SongNames({required this.reverb, required this.echo, required this.track, required this.pattern});

  final String reverb;
  final String echo;
  final String Function(int n) track;
  final String Function(int n) pattern;
}

/// The engine's own drum sounds, as the tools call them.
const drumSounds = [
  'kick',
  'kick_punch',
  'snare',
  'clap',
  'rim',
  'hat_closed',
  'hat_open',
  'shaker',
  'tom_low',
  'tom_mid',
  'tom_high',
  'cowbell',
  'crash',
];

/// Every sound the assistant can give to a channel.
final List<String> assistantSounds = [
  for (final d in drumSounds) 'drum:$d',
  for (final s in trioPresets) 'trio:${s.name}',
  for (final s in orbitPresets) 'orbit:${s.name}',
];

const _maxChannels = 64;
const _maxPatterns = 200;
const _maxClips = 4000;
const _maxBar = 2000;

/// The sound of [c] as the tools call it.
String soundOf(Channel c) {
  final i = c.instrument;
  return switch (i.kind) {
    InstrumentKind.trio => 'trio:${i.patchName.isEmpty ? 'custom' : i.patchName}',
    InstrumentKind.orbit => 'orbit:${i.patchName.isEmpty ? 'custom' : i.patchName}',
    InstrumentKind.kit => 'kit',
    InstrumentKind.soundFont => 'soundfont:${i.presetName}',
    InstrumentKind.plugin => 'plugin:${i.plugin?.name ?? ''}',
    InstrumentKind.sampler => switch (c.sampleId) {
      null => 'empty',
      final id when id.startsWith('builtin:') => 'drum:${id.substring(8)}',
      // Only the name: where the user's files are is nobody's business.
      _ => 'sample:${p.basename(c.filePath ?? c.name)}',
    },
  };
}

/// A channel made to play [sound]; its id, name, colour and mix stay.
Channel _withSound(Channel c, String sound) {
  final colon = sound.indexOf(':');
  final kind = colon < 0 ? '' : sound.substring(0, colon).trim().toLowerCase();
  final name = sound.substring(colon + 1).trim().toLowerCase();
  SynthPreset? preset(List<SynthPreset> list) => list.where((s) => s.name.toLowerCase() == name).firstOrNull;
  if (kind == 'drum' && drumSounds.contains(name)) {
    return Channel(
      id: c.id,
      name: c.name,
      sampleId: 'builtin:$name',
      color: c.color,
      group: c.group,
      params: c.params.copyWith(oneShot: true, rootKey: defaultStepKey),
    );
  }
  final instrument = switch (kind) {
    'trio' => switch (preset(trioPresets)) {
      final s? => Instrument.trio(s.values, s.name),
      _ => null,
    },
    'orbit' => switch (preset(orbitPresets)) {
      final s? => Instrument.orbit(s.values, s.name),
      _ => null,
    },
    _ => null,
  };
  if (instrument == null) throw ToolError('There is no sound "$sound". The sounds are: ${assistantSounds.join(', ')}.');
  return Channel(
    id: c.id,
    name: c.name,
    color: c.color,
    group: c.group,
    params: c.params.copyWith(oneShot: false),
    instrument: instrument,
  );
}

Channel _channelOf(Project q, int id, String where) =>
    q.channelById(id) ??
    (throw ToolError(
      '$where: there is no channel $id. The channels are: '
      '${q.channels.isEmpty ? 'none yet' : q.channels.map((c) => '${c.id} (${c.name})').join(', ')}.',
    ));

Pattern _patternOf(Project q, int id, String where) =>
    q.patternById(id) ??
    (throw ToolError(
      '$where: there is no pattern $id. The patterns are: '
      '${q.patterns.map((x) => '${x.id} (${x.name})').join(', ')}.',
    ));

// ---- channels -------------------------------------------------------------------

SongEdit addChannels(Project q, ToolArgs args, SongNames names) {
  final wanted = args.objects('channels');
  if (wanted.isEmpty) throw const ToolError('"channels" is empty.');
  if (q.channels.length + wanted.length > _maxChannels) {
    throw const ToolError('That would be more than $_maxChannels channels. Use the ones that are there.');
  }
  final made = <int>[];
  for (final a in wanted) {
    final id = q.nextId;
    final sound = a.textOf('sound');
    final drum = sound.trim().toLowerCase().startsWith('drum:');
    final blank = Channel(
      id: id,
      name: a.text('name')?.trim() ?? sound.substring(sound.indexOf(':') + 1).trim(),
      color: q.channels.length % 8,
      // Synths are louder than the drums at the same setting.
      params: ChannelParams(volume: drum ? 0.78 : 0.6),
    );
    q = q.copyWith(channels: List.unmodifiable([...q.channels, _withSound(blank, sound)]), nextId: id + 1);
    q = _mixChannel(q, id, a, names);
    made.add(id);
  }
  return (
    // With ducking set up, new music gives way to the narrator too.
    project: routeMusicThroughBus(q),
    report: 'Added: ${made.map((id) => '${q.channelById(id)!.name} = channel $id').join(', ')}.',
  );
}

SongEdit setChannels(Project q, ToolArgs args, SongNames names) {
  final wanted = args.objects('channels');
  if (wanted.isEmpty) throw const ToolError('"channels" is empty.');
  for (final a in wanted) {
    final id = a.integerOf('channel');
    _channelOf(q, id, '"${a.where}channel"');
    final name = a.text('name')?.trim() ?? '';
    if (name.isNotEmpty) q = q.updateChannel(id, (c) => c.copyWith(name: name));
    if (a.text('sound') case final sound?) q = q.updateChannel(id, (c) => _withSound(c, sound));
    q = _mixChannel(q, id, a, names);
  }
  return (project: q, report: 'Done.');
}

/// Level, place and effects of one channel.
Project _mixChannel(Project q, int id, ToolArgs a, SongNames names) {
  final volume = a.number('volume', min: 0, max: 100);
  final pan = a.number('pan', min: -100, max: 100);
  q = q.updateChannel(
    id,
    (c) => c.copyWith(
      params: c.params.copyWith(
        volume: volume == null ? null : volume / 100,
        pan: pan == null ? null : pan / 100,
        mute: a.flag('mute'),
        solo: a.flag('solo'),
      ),
    ),
  );
  if (a.number('reverb', min: 0, max: 100) case final v?) q = _send(q, id, FxKind.nave, v / 100, names);
  if (a.number('echo', min: 0, max: 100) case final v?) q = _send(q, id, FxKind.relay, v / 100, names);
  return q;
}

/// Sends the channel to the reverb or echo that all channels share, by
/// [amount]. The channel gets a mixer insert of its own for it, and the
/// shared effect one too, when they have none yet.
Project _send(Project q, int channelId, int kind, double amount, SongNames names) {
  const full = ToolError('Every mixer insert is in use, so there is none free for this effect.');
  var from = q.channelById(channelId)!.params.insert;
  if (from <= masterInsert || from == musicBusOf(q)) {
    if (amount == 0) return q;
    from = _firstFree(q);
    if (from < 0) throw full;
    final name = q.channelById(channelId)!.name;
    q = q
        .copyWith(mixer: q.mixer.update(from, (x) => x.copyWith(name: name)))
        .updateChannel(channelId, (c) => c.copyWith(params: c.params.copyWith(insert: from)));
  }
  var to = _sharedEffect(q, kind);
  if (to < 0) {
    if (amount == 0) return routeMusicThroughBus(q);
    to = _firstFree(q);
    if (to < 0) throw full;
    final fx = EffectSlot.create(q.nextId, kind).withParams(
      kind == FxKind.nave
          ? {NaveP.mix: 1, NaveP.size: 0.7, NaveP.decay: 2.6, NaveP.lowCut: 220}
          : {RelayP.mix: 1, RelayP.divL: 6, RelayP.divR: 5, RelayP.feedback: 0.38, RelayP.lowCut: 300},
    );
    q = q.copyWith(
      mixer: q.mixer.update(
        to,
        (x) => x.copyWith(name: kind == FxKind.nave ? names.reverb : names.echo).withSlot(0, fx),
      ),
      nextId: q.nextId + 1,
    );
  }
  final rest = [
    for (final r in q.mixer[from].routes)
      if (r.to != to) r,
  ];
  var mixer = q.mixer.update(from, (x) => x.copyWith(routes: List.unmodifiable(rest)));
  if (amount > 0) {
    if (!mixer.canRoute(from, to)) throw const ToolError('The mixer routing of this channel does not allow it.');
    mixer = mixer.update(
      from,
      (x) => x.copyWith(
        routes: List.unmodifiable([...rest, MixerRoute(to: to, level: amount)]),
      ),
    );
  }
  // With ducking set up, what is new in the mixer gives way to the
  // narrator as the rest does.
  return routeMusicThroughBus(q.copyWith(mixer: mixer));
}

/// The insert that holds nothing but the shared effect of [kind], −1 when
/// there is none.
int _sharedEffect(Project q, int kind) {
  final direct = {for (final c in q.channels) c.params.insert, for (final t in q.arrangement.tracks) t.insert};
  final mix = kind == FxKind.nave ? NaveP.mix : RelayP.mix;
  for (var i = 1; i < q.mixer.inserts.length; i++) {
    final fx = q.mixer[i].slot(0);
    if (fx != null && fx.kind == kind && fx.enabled && fx.v(mix) >= 0.999 && !direct.contains(i)) return i;
  }
  return -1;
}

int _firstFree(Project q) {
  final used = usedInserts(q);
  for (var i = 1; i < q.mixer.inserts.length; i++) {
    if (!used.contains(i)) return i;
  }
  return -1;
}

/// A limiter at the end of the master, so a full mix does not clip.
Project withLimiter(Project q, {required bool on}) {
  final master = q.mixer[masterInsert];
  final at = master.slots.lastIndexWhere((s) => s?.kind == FxKind.ceiling);
  if (!on) {
    return at < 0 ? q : q.copyWith(mixer: q.mixer.update(masterInsert, (x) => x.withSlot(at, null)));
  }
  if (at >= 0) {
    final fx = master.slot(at)!;
    return fx.enabled
        ? q
        : q.copyWith(mixer: q.mixer.update(masterInsert, (x) => x.withSlot(at, fx.copyWith(enabled: true))));
  }
  final last = master.slots.lastIndexWhere((s) => s != null);
  if (last + 1 >= fxSlotCount) throw const ToolError('The master has no free effect slot for a limiter.');
  final fx = EffectSlot.create(q.nextId, FxKind.ceiling).withParams({CeilingP.ceiling: -1});
  return q.copyWith(mixer: q.mixer.update(masterInsert, (x) => x.withSlot(last + 1, fx)), nextId: q.nextId + 1);
}

// ---- patterns -------------------------------------------------------------------

/// Writes a new pattern, or changes parts of an existing one.
SongEdit writePattern(Project q, ToolArgs args, SongNames names, {required int barTicks}) {
  final id = args.integer('pattern');
  final old = id == null ? null : _patternOf(q, id, '"pattern"');
  if (old == null && q.patterns.length >= _maxPatterns) {
    throw const ToolError('There are already $_maxPatterns patterns. Change or delete some.');
  }
  final bars = args.number('bars', min: 0.0625, max: maxPatternSteps * stepTicks / barTicks);
  final steps = bars == null
      ? old?.steps ?? (barTicks / stepTicks).round()
      : (bars * barTicks / stepTicks).round().clamp(1, maxPatternSteps);
  final name = args.text('name')?.trim() ?? '';
  var pattern = old ?? Pattern(id: q.nextId, name: names.pattern(q.patterns.length + 1));
  pattern = pattern.copyWith(steps: steps, name: name.isEmpty ? null : name);

  final parts = args.objects('parts');
  if (parts.isEmpty && old == null) throw const ToolError('"parts" is empty: a new pattern needs notes.');
  final counts = <String>[];
  final seen = <int>{};
  for (final a in parts) {
    final c = _channelOf(q, a.integerOf('channel'), '"${a.where}channel"');
    final notes = a.text('notes');
    final grid = a.text('grid');
    if (notes == null && grid == null) throw ToolError('"${a.where}" needs "notes" or "grid".');
    final List<Note> list;
    try {
      list = [
        if (notes != null) ...parseNotes(notes, steps),
        if (grid != null) ...parseGrid(grid, steps, key: parsePitch(a.text('pitch') ?? '$defaultStepKey')),
      ];
    } on ToolError catch (e) {
      throw ToolError('${c.name} ("${a.where}"): ${e.message}');
    }
    // Two parts for one channel belong together.
    final all = seen.add(c.id) ? list : [...pattern.notesOf(c.id), ...list];
    pattern = pattern.withNotes(c.id, sortNotes(all));
    counts.add('${c.name} ${pattern.notesOf(c.id).length}');
  }

  final at = old == null ? q.patterns.length : q.indexOfPattern(old.id);
  return (
    project: q.copyWith(
      patterns: List.unmodifiable([
        for (final x in q.patterns) x.id == pattern.id ? pattern : x,
        if (old == null) pattern,
      ]),
      currentPattern: at,
      nextId: old == null ? q.nextId + 1 : null,
    ),
    report:
        'Pattern ${pattern.id} "${pattern.name}", ${shortNumber(steps * stepTicks / barTicks)} bars'
        '${counts.isEmpty ? '' : '; notes: ${counts.join(', ')}'}.',
  );
}

/// The notes of one pattern, in the form [writePattern] takes.
Map<String, Object?> describePattern(Project q, int id, {required int barTicks}) {
  final x = _patternOf(q, id, '"pattern"');
  return {
    'pattern': x.id,
    'name': x.name,
    'bars': _round(x.lengthTicks / barTicks),
    'parts': [
      for (final c in q.channels)
        if (x.notesOf(c.id).isNotEmpty) {'channel': c.id, 'name': c.name, 'notes': writeNotes(x.notesOf(c.id))},
    ],
  };
}

// ---- playlist -------------------------------------------------------------------

/// Places patterns on the playlist; bars count from 1.
SongEdit arrange(Project q, ToolArgs args, SongNames names, {required int barTicks}) {
  final placed = args.objects('clips');
  final markers = args.objects('markers');
  final replace = args.flag('replace') ?? false;
  if (placed.isEmpty && markers.isEmpty && !replace) throw const ToolError('There is nothing to place.');
  if (replace) {
    final a = q.arrangement;
    q = q.copyWith(
      arrangement: a.withClips(a.clips.where((c) => !c.isPattern)).copyWith(markers: markers.isEmpty ? null : const []),
    );
  }

  final clips = [...q.arrangement.clips];
  final tracks = [...q.arrangement.tracks];
  var next = q.nextId;
  int addTrack() {
    tracks.add(Track(id: next++, name: names.track(tracks.length + 1), color: tracks.length % 8));
    return tracks.length - 1;
  }

  bool free(Track t, int start, int end) => !clips.any((c) => c.trackId == t.id && c.start < end && c.end > start);
  for (final a in placed) {
    final x = _patternOf(q, a.integerOf('pattern'), '"${a.where}pattern"');
    final bar = a.number('start_bar', min: 1, max: _maxBar.toDouble()) ?? 1.0;
    final start = ((bar - 1) * barTicks).round();
    final bars = a.number('bars', min: 0.0625, max: _maxBar.toDouble());
    final int end = bars == null ? start + x.lengthTicks : start + math.max(1, (bars * barTicks).round());
    final row = a.number('track', min: 1, max: 200)?.round();
    final Track track;
    if (row != null) {
      while (tracks.length < row) {
        addTrack();
      }
      track = tracks[row - 1];
      if (track.narrator) {
        throw ToolError('Track $row is the narrator\'s. Leave "track" out, or use another one.');
      }
    } else {
      // Where the pattern already plays, else an empty track, else a new
      // one.
      final own = tracks.where(
        (t) => !t.narrator && clips.any((c) => c.trackId == t.id && c.patternId == x.id && c.isPattern),
      );
      final empty = tracks.where((t) => !t.narrator && !clips.any((c) => c.trackId == t.id));
      track = own.where((t) => free(t, start, end)).firstOrNull ?? empty.firstOrNull ?? tracks[addTrack()];
    }
    for (var at = start; at < end; at += x.lengthTicks) {
      clips.add(
        Clip(
          id: next++,
          trackId: track.id,
          kind: ClipKind.pattern,
          patternId: x.id,
          start: at,
          length: math.min(x.lengthTicks, end - at),
        ),
      );
      if (clips.length > _maxClips) throw const ToolError('That would be too many clips. Use longer patterns.');
    }
  }
  final marks = [...q.arrangement.markers];
  for (final a in markers) {
    final bar = a.number('bar', min: 1, max: _maxBar.toDouble()) ?? 1.0;
    marks.add(Marker(id: next++, tick: ((bar - 1) * barTicks).round(), name: a.textOf('name').trim()));
  }
  final arrangement = q.arrangement.copyWith(tracks: List.unmodifiable(tracks)).withClips(clips).withMarkers(marks);
  return (
    project: q.copyWith(arrangement: arrangement, nextId: next),
    report: 'The song is now ${shortNumber(arrangement.end / barTicks)} bars long.',
  );
}

// ---- deleting -------------------------------------------------------------------

SongEdit deleteItems(Project q, ToolArgs args, SongNames names) {
  final channels = args.integers('channels').toSet();
  final patterns = args.integers('patterns').toSet();
  final markers = args.integers('markers').toSet();
  final lines = args.integers('narration_lines').toSet();
  final audio = args.integers('audio_clips').toSet();
  if ([channels, patterns, markers, lines, audio].every((x) => x.isEmpty)) {
    throw const ToolError('Say what to delete: ids of channels, patterns, markers, narration_lines or audio_clips.');
  }
  for (final id in channels) {
    _channelOf(q, id, '"channels"');
  }
  for (final id in patterns) {
    _patternOf(q, id, '"patterns"');
  }
  for (final id in lines) {
    if (q.narration.line(id) == null) throw ToolError('"narration_lines": there is no line $id.');
  }
  for (final id in audio) {
    if (!q.arrangement.clips.any((c) => c.isAudio && c.id == id)) {
      throw ToolError('"audio_clips": there is no audio clip $id.');
    }
  }
  var left = [
    for (final x in q.patterns)
      if (!patterns.contains(x.id)) channels.fold(x, (x, c) => x.notesOf(c).isEmpty ? x : x.withNotes(c, const [])),
  ];
  var next = q.nextId;
  // A project always has a pattern.
  if (left.isEmpty) left = [Pattern(id: next++, name: names.pattern(1))];
  final a = q.arrangement;
  // The clips a deleted line made go with it.
  final gone = {
    ...audio,
    for (final l in q.narration.lines)
      if (lines.contains(l.id)) ...placedClips(q, l).map((c) => c.id),
  };
  return (
    project: q.copyWith(
      channels: List.unmodifiable(q.channels.where((c) => !channels.contains(c.id))),
      patterns: List.unmodifiable(left),
      currentPattern: math.max(0, left.indexWhere((x) => x.id == q.pattern.id)),
      arrangement: a
          .withClips(a.clips.where((c) => !(c.isPattern && patterns.contains(c.patternId)) && !gone.contains(c.id)))
          .withMarkers(a.markers.where((m) => !markers.contains(m.id))),
      narration: lines.isEmpty
          ? null
          : q.narration.copyWith(lines: List.unmodifiable(q.narration.lines.where((l) => !lines.contains(l.id)))),
      nextId: next,
    ),
    report: 'Deleted.',
  );
}

/// Takes all the music away: channels, patterns, their clips, automation,
/// markers and the mixer settings that went with them. The narration and
/// recorded audio stay.
SongEdit clearSong(Project q, SongNames names) {
  final a = q.arrangement;
  final keep = {
    masterInsert,
    narratorInsertOf(q),
    musicBusOf(q),
    for (final t in a.tracks) t.insert,
    for (var i = 1; i < q.mixer.inserts.length; i++)
      if (q.mixer[i].hasInput) i,
  };
  return (
    project: q.copyWith(
      channels: const [],
      patterns: List.unmodifiable([Pattern(id: q.nextId, name: names.pattern(1))]),
      currentPattern: 0,
      swing: 0,
      arrangement: a.withClips(a.clips.where((c) => c.isAudio)).withMarkers(const []),
      mixer: Mixer(
        inserts: List.unmodifiable([
          for (final (i, x) in q.mixer.inserts.indexed)
            if (keep.contains(i) || keep.any((k) => k > masterInsert && q.mixer.feeds(k, i)))
              x
            else
              const MixerInsert(),
        ]),
      ),
      nextId: q.nextId + 1,
    ),
    report: 'The music is gone; the narration and recorded audio are still there. Add channels first.',
  );
}

// ---- looking --------------------------------------------------------------------

/// The project in a few words, for the model.
Map<String, Object?> describeProject(Project q, {required int barTicks}) {
  final a = q.arrangement;
  num bar(int tick) => _round(tick / barTicks + 1);
  // Repetitions next to each other are one entry.
  final runs = <({int track, int pattern, int start, int end})>[];
  final open = <(int, int), int>{};
  for (final c in a.clips.where((c) => c.isPattern)) {
    final key = (c.trackId, c.patternId);
    final i = open[key];
    if (i != null && runs[i].end == c.start) {
      final r = runs[i];
      runs[i] = (track: r.track, pattern: r.pattern, start: r.start, end: c.end);
    } else {
      open[key] = runs.length;
      runs.add((track: a.indexOfTrack(c.trackId) + 1, pattern: c.patternId, start: c.start, end: c.end));
    }
  }
  final audio = a.clips.where((c) => c.isAudio);
  return {
    'swing': (q.swing * 100).round(),
    'length_bars': _round(a.end / barTicks),
    'channels': [
      for (final c in q.channels)
        {
          'channel': c.id,
          'name': c.name,
          'sound': soundOf(c),
          'volume': (c.params.volume * 100).round(),
          if (c.params.pan != 0) 'pan': (c.params.pan * 100).round(),
          if (c.params.mute) 'mute': true,
          if (c.params.solo) 'solo': true,
        },
    ],
    'patterns': [
      for (final x in q.patterns)
        {
          'pattern': x.id,
          'name': x.name,
          'bars': _round(x.lengthTicks / barTicks),
          'notes_per_channel': {for (final e in x.notes.entries) '${e.key}': e.value.length},
        },
    ],
    'playlist': [
      for (final r in runs)
        {
          'pattern': r.pattern,
          'track': r.track,
          'start_bar': bar(r.start),
          'bars': _round((r.end - r.start) / barTicks),
        },
    ],
    if (audio.isNotEmpty)
      'audio_clips': [
        for (final c in audio)
          {
            'clip': c.id,
            'name': c.name,
            'track': a.indexOfTrack(c.trackId) + 1,
            'start_bar': bar(c.start),
            'bars': _round((c.end - c.start) / barTicks),
          },
      ],
    if (a.markers.isNotEmpty)
      'markers': [
        for (final m in a.markers) {'marker': m.id, 'bar': bar(m.tick), 'name': m.name},
      ],
    if (q.narration.lines.isNotEmpty)
      'narration': [
        for (final l in q.narration.lines)
          {
            'line': l.id,
            'text': l.text,
            'spoken': l.take != null && !l.outdated,
            if (l.take case final t?) 'seconds': _round(t.seconds),
            if (placedClips(q, l).firstOrNull case final c?) 'at_bar': bar(c.start),
          },
      ],
  };
}

/// [v] with at most three decimals, and none when it is whole.
num _round(double v) {
  final r = (v * 1000).round() / 1000;
  return r == r.roundToDouble() ? r.round() : r;
}
