import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../engine/engine_api.dart';
import 'arrangement.dart';
import 'automation.dart';
import 'instrument.dart';
import 'mixer.dart';
import 'narration.dart';

export 'arrangement.dart';
export 'automation.dart';
export 'instrument.dart';
export 'mixer.dart';
export 'narration.dart';

/// Ticks per quarter note (shared with the engine).
const int ppq = 960;

/// One step of the step sequencer = a 16th note.
const int stepTicks = ppq ~/ 4;

/// Longest pattern, in steps (32 bars of 4/4).
const int maxPatternSteps = 512;

/// Key that step-sequencer notes use unless their pitch is edited.
const int defaultStepKey = 60;

/// Default note velocity (≈ 100/128, like a typical controller hit).
const double defaultVelocity = 0.78;

enum FilterType {
  off,
  lowPass,
  highPass,
  bandPass,
  notch;

  int get code => index;
}

/// Sampler channel parameters. Values use the engine's units.
@immutable
class ChannelParams {
  const ChannelParams({
    this.volume = 0.78,
    this.pan = 0,
    this.mute = false,
    this.solo = false,
    this.pitch = 0,
    this.rootKey = 60,
    this.oneShot = true,
    this.looped = false,
    this.reverse = false,
    this.attack = 0,
    this.decay = 0,
    this.sustain = 1,
    this.release = 0.01,
    this.filter = FilterType.off,
    this.cutoff = 20000,
    this.resonance = 0,
    this.insert = 0,
  });

  /// 0..1 knob; 0.8 = unity gain.
  final double volume;

  /// −1..1.
  final double pan;
  final bool mute;
  final bool solo;

  /// Transpose in semitones (−48..48).
  final double pitch;
  final int rootKey;
  final bool oneShot;
  final bool looped;
  final bool reverse;

  /// Envelope times in seconds; sustain 0..1.
  final double attack;
  final double decay;
  final double sustain;
  final double release;
  final FilterType filter;

  /// Hz, 20..20000.
  final double cutoff;

  /// 0..1.
  final double resonance;

  /// Mixer insert 0..32 (0 = master).
  final int insert;

  ChannelParams copyWith({
    double? volume,
    double? pan,
    bool? mute,
    bool? solo,
    double? pitch,
    int? rootKey,
    bool? oneShot,
    bool? looped,
    bool? reverse,
    double? attack,
    double? decay,
    double? sustain,
    double? release,
    FilterType? filter,
    double? cutoff,
    double? resonance,
    int? insert,
  }) => ChannelParams(
    volume: volume ?? this.volume,
    pan: pan ?? this.pan,
    mute: mute ?? this.mute,
    solo: solo ?? this.solo,
    pitch: pitch ?? this.pitch,
    rootKey: rootKey ?? this.rootKey,
    oneShot: oneShot ?? this.oneShot,
    looped: looped ?? this.looped,
    reverse: reverse ?? this.reverse,
    attack: attack ?? this.attack,
    decay: decay ?? this.decay,
    sustain: sustain ?? this.sustain,
    release: release ?? this.release,
    filter: filter ?? this.filter,
    cutoff: cutoff ?? this.cutoff,
    resonance: resonance ?? this.resonance,
    insert: insert ?? this.insert,
  );

  ChannelParamsDto toDto() => ChannelParamsDto(
    volume: volume,
    pan: pan,
    mute: mute,
    solo: solo,
    pitch: pitch,
    rootKey: rootKey,
    oneShot: oneShot,
    looped: looped,
    reverse: reverse,
    attack: attack,
    decay: decay,
    sustain: sustain,
    release: release,
    filter: filter.code,
    cutoff: cutoff,
    resonance: resonance,
    insert: insert,
  );

  Map<String, Object?> toJson() => {
    'volume': volume,
    'pan': pan,
    'mute': mute,
    'solo': solo,
    'pitch': pitch,
    'rootKey': rootKey,
    'oneShot': oneShot,
    'looped': looped,
    'reverse': reverse,
    'attack': attack,
    'decay': decay,
    'sustain': sustain,
    'release': release,
    'filter': filter.name,
    'cutoff': cutoff,
    'resonance': resonance,
    'insert': insert,
  };

  static ChannelParams fromJson(Map<String, Object?> j) {
    const d = ChannelParams();
    double n(String k, double def) => (j[k] as num?)?.toDouble() ?? def;
    return ChannelParams(
      volume: n('volume', d.volume),
      pan: n('pan', d.pan),
      mute: j['mute'] as bool? ?? false,
      solo: j['solo'] as bool? ?? false,
      pitch: n('pitch', d.pitch),
      rootKey: (j['rootKey'] as num?)?.toInt() ?? d.rootKey,
      oneShot: j['oneShot'] as bool? ?? d.oneShot,
      looped: j['looped'] as bool? ?? d.looped,
      reverse: j['reverse'] as bool? ?? d.reverse,
      attack: n('attack', d.attack),
      decay: n('decay', d.decay),
      sustain: n('sustain', d.sustain),
      release: n('release', d.release),
      filter: FilterType.values.asNameMap()[j['filter']] ?? FilterType.off,
      cutoff: n('cutoff', d.cutoff),
      resonance: n('resonance', d.resonance),
      insert: (j['insert'] as num?)?.toInt() ?? d.insert,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChannelParams &&
      volume == other.volume &&
      pan == other.pan &&
      mute == other.mute &&
      solo == other.solo &&
      pitch == other.pitch &&
      rootKey == other.rootKey &&
      oneShot == other.oneShot &&
      looped == other.looped &&
      reverse == other.reverse &&
      attack == other.attack &&
      decay == other.decay &&
      sustain == other.sustain &&
      release == other.release &&
      filter == other.filter &&
      cutoff == other.cutoff &&
      resonance == other.resonance &&
      insert == other.insert;

  @override
  int get hashCode => Object.hash(
    volume,
    pan,
    mute,
    solo,
    pitch,
    rootKey,
    oneShot,
    looped,
    reverse,
    attack,
    decay,
    sustain,
    release,
    filter,
    cutoff,
    resonance,
    insert,
  );
}

@immutable
class Note {
  const Note({
    required this.start,
    this.length = stepTicks,
    this.key = defaultStepKey,
    this.velocity = defaultVelocity,
    this.pan = 0,
    this.slide = false,
  });

  final int start;
  final int length;
  final int key;

  /// 0..1.
  final double velocity;

  /// −1..1, added to the channel pan.
  final double pan;

  /// Slide note: glides the sounding notes to [key] over its length.
  final bool slide;

  int get end => start + length;

  Note copyWith({int? start, int? length, int? key, double? velocity, double? pan, bool? slide}) => Note(
    start: start ?? this.start,
    length: length ?? this.length,
    key: key ?? this.key,
    velocity: velocity ?? this.velocity,
    pan: pan ?? this.pan,
    slide: slide ?? this.slide,
  );

  Map<String, Object?> toJson() => {'s': start, 'l': length, 'k': key, 'v': velocity, 'p': pan, if (slide) 'g': true};

  static Note fromJson(Map<String, Object?> j) => Note(
    start: (j['s']! as num).toInt(),
    length: (j['l'] as num?)?.toInt() ?? stepTicks,
    key: (j['k'] as num?)?.toInt() ?? defaultStepKey,
    velocity: (j['v'] as num?)?.toDouble() ?? defaultVelocity,
    pan: (j['p'] as num?)?.toDouble() ?? 0,
    slide: j['g'] as bool? ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is Note &&
      start == other.start &&
      length == other.length &&
      key == other.key &&
      velocity == other.velocity &&
      pan == other.pan &&
      slide == other.slide;

  @override
  int get hashCode => Object.hash(start, length, key, velocity, pan, slide);
}

/// The order of the notes in a pattern: by start, chords from the lowest
/// key up.
int compareNotes(Note a, Note b) {
  final c = a.start.compareTo(b.start);
  return c != 0 ? c : a.key.compareTo(b.key);
}

List<Note> sortNotes(Iterable<Note> notes) => [...notes]..sort(compareNotes);

/// [list] with its notes in order of their start; most are already.
List<Note> _inOrder(List<Note> list) {
  for (var i = 1; i < list.length; i++) {
    if (list[i].start < list[i - 1].start) return sortNotes(list);
  }
  return list;
}

@immutable
class Channel {
  const Channel({
    required this.id,
    required this.name,
    this.sampleId,
    this.color = 0,
    this.group = '',
    this.params = const ChannelParams(),
    this.instrument = const Instrument.sampler(),
  });

  final int id;
  final String name;

  /// Engine sample bank id (`builtin:…` / `file:…`), null = empty.
  final String? sampleId;

  /// Index into the theme palette.
  final int color;

  /// Channel group for filtering ('' = no group).
  final String group;
  final ChannelParams params;
  final Instrument instrument;

  bool get isSampler => instrument.kind == InstrumentKind.sampler;

  Channel copyWith({
    int? id,
    String? name,
    String? sampleId,
    bool clearSample = false,
    int? color,
    String? group,
    ChannelParams? params,
    Instrument? instrument,
  }) => Channel(
    id: id ?? this.id,
    name: name ?? this.name,
    sampleId: clearSample ? null : (sampleId ?? this.sampleId),
    color: color ?? this.color,
    group: group ?? this.group,
    params: params ?? this.params,
    instrument: instrument ?? this.instrument,
  );

  /// Path of a user file sample, null for built-ins.
  String? get filePath => sampleId != null && sampleId!.startsWith('file:') ? sampleId!.substring(5) : null;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'sample': sampleId,
    'color': color,
    'group': group,
    'params': params.toJson(),
    if (!isSampler) 'instrument': instrument.toJson(),
  };

  ChannelSync toSync() => ChannelSync(
    id: id,
    sampleId: isSampler ? sampleId : null,
    params: params.toDto(),
    instrument: instrument.toSync(),
  );

  static Channel fromJson(Map<String, Object?> j) => Channel(
    id: (j['id']! as num).toInt(),
    name: j['name'] as String? ?? '',
    sampleId: j['sample'] as String?,
    color: (j['color'] as num?)?.toInt() ?? 0,
    group: j['group'] as String? ?? '',
    params: ChannelParams.fromJson((j['params'] as Map?)?.cast<String, Object?>() ?? const {}),
    instrument: Instrument.fromJson((j['instrument'] as Map?)?.cast<String, Object?>()),
  );
}

@immutable
class Pattern {
  const Pattern({required this.id, required this.name, this.steps = 16, this.notes = const {}});

  final int id;
  final String name;

  /// Length in 16th steps.
  final int steps;

  /// Notes per channel id, sorted by start.
  final Map<int, List<Note>> notes;

  int get lengthTicks => steps * stepTicks;

  List<Note> notesOf(int channelId) => notes[channelId] ?? const [];

  /// The step-sequencer note at `step`, if any.
  Note? stepNote(int channelId, int step) {
    for (final n in notesOf(channelId)) {
      if (n.start == step * stepTicks) return n;
      if (n.start > step * stepTicks) break;
    }
    return null;
  }

  Pattern copyWith({int? id, String? name, int? steps, Map<int, List<Note>>? notes}) =>
      Pattern(id: id ?? this.id, name: name ?? this.name, steps: steps ?? this.steps, notes: notes ?? this.notes);

  /// Replaces the notes of one channel (kept sorted, empty lists removed).
  Pattern withNotes(int channelId, List<Note> list) {
    final next = Map<int, List<Note>>.of(notes);
    if (list.isEmpty) {
      next.remove(channelId);
    } else {
      next[channelId] = List.unmodifiable(_inOrder(list));
    }
    return copyWith(notes: Map.unmodifiable(next));
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'steps': steps,
    'notes': {
      for (final e in notes.entries) '${e.key}': [for (final n in e.value) n.toJson()],
    },
  };

  static Pattern fromJson(Map<String, Object?> j) {
    final raw = (j['notes'] as Map?)?.cast<String, Object?>() ?? const {};
    return Pattern(
      id: (j['id']! as num).toInt(),
      name: j['name'] as String? ?? '',
      steps: (j['steps'] as num?)?.toInt() ?? 16,
      notes: Map.unmodifiable({
        for (final e in raw.entries)
          int.parse(e.key): List<Note>.unmodifiable(
            _inOrder([for (final n in (e.value! as List)) Note.fromJson((n as Map).cast<String, Object?>())]),
          ),
      }),
    );
  }
}

/// The notes of a list as the engine takes them: one list of numbers per
/// property. They are kept with the notes, because every edit sends the
/// whole project and changes very few of its lists.
class _NoteValues {
  _NoteValues(List<Note> notes)
    : start = Uint32List(notes.length),
      length = Uint32List(notes.length),
      key = Uint8List(notes.length),
      velocity = Float32List(notes.length),
      pan = Float32List(notes.length),
      slide = Uint8List(notes.length) {
    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      start[i] = n.start;
      length[i] = n.length;
      key[i] = n.key;
      velocity[i] = n.velocity;
      pan[i] = n.pan;
      if (n.slide) slide[i] = 1;
    }
  }

  static final Expando<_NoteValues> _known = Expando();

  /// The notes of a pattern never change in place, so a list is converted
  /// once.
  static _NoteValues of(List<Note> notes) => _known[notes] ??= _NoteValues(notes);

  final Uint32List start, length;
  final Uint8List key, slide;
  final Float32List velocity, pan;

  ChannelNotes toSync(int channelId) => ChannelNotes(
    channelId: channelId,
    start: start,
    length: length,
    key: key,
    velocity: velocity,
    pan: pan,
    slide: slide,
  );
}

@immutable
class Project {
  const Project({
    this.channels = const [],
    this.patterns = const [Pattern(id: 1, name: 'Pattern 1')],
    this.currentPattern = 0,
    this.swing = 0,
    this.arrangement = const Arrangement(),
    this.mixer = const Mixer(),
    this.midiLinks = const [],
    this.narration = const NarrationScript(),
    this.nextId = 2,
  });

  final List<Channel> channels;
  final List<Pattern> patterns;
  final int currentPattern;

  /// 0..1.
  final double swing;

  /// The playlist (song mode).
  final Arrangement arrangement;

  /// Inserts, effects and routing.
  final Mixer mixer;

  /// MIDI controllers bound to parameters (one link per controller).
  final List<MidiLink> midiLinks;

  /// The narration script, its takes and voice settings.
  final NarrationScript narration;

  /// Next unused id for channels, patterns, tracks, clips, markers and
  /// effects.
  final int nextId;

  Pattern get pattern => patterns[currentPattern.clamp(0, patterns.length - 1)];

  Channel? channelById(int id) {
    for (final c in channels) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The plugin with the engine's [key] for it (`fx:…`, `ch:…`).
  PluginUse? pluginUse(String key) => switch (key.split(':')) {
    ['fx', final id] when int.tryParse(id) != null => mixer.effect(int.parse(id))?.plugin,
    ['ch', final id] when int.tryParse(id) != null => channelById(int.parse(id))?.instrument.plugin,
    _ => null,
  };

  /// Every plugin, by the engine's key for it.
  Map<String, PluginUse> get plugins => {
    for (final c in channels) channelPluginKey(c.id): ?c.instrument.plugin,
    for (final x in mixer.inserts)
      for (final fx in x.slots)
        if (fx != null) effectPluginKey(fx.id): ?fx.plugin,
  };

  /// This project with each plugin passed through [f]; itself when none
  /// changes.
  Project mapPlugins(PluginUse Function(String key, PluginUse use) f) {
    var moved = false;
    final nextChannels = <Channel>[];
    for (final c in channels) {
      final use = c.instrument.plugin;
      final next = use == null ? null : f(channelPluginKey(c.id), use);
      if (next == use) {
        nextChannels.add(c);
      } else {
        moved = true;
        nextChannels.add(c.copyWith(instrument: c.instrument.copyWith(plugin: next)));
      }
    }
    var m = mixer;
    for (var i = 0; i < mixer.inserts.length; i++) {
      for (var k = 0; k < fxSlotCount; k++) {
        final fx = mixer[i].slot(k);
        final use = fx?.plugin;
        if (fx == null || use == null) continue;
        final next = f(effectPluginKey(fx.id), use);
        if (next != use) m = m.update(i, (x) => x.withSlot(k, fx.copyWith(plugin: next)));
      }
    }
    if (!moved && identical(m, mixer)) return this;
    return copyWith(channels: moved ? List.unmodifiable(nextChannels) : null, mixer: m);
  }

  /// With the settings the plugins have now ([states], by key), for saving.
  /// One that does not run keeps those it was opened with.
  Project withPluginStates(Map<String, Uint8List> states) =>
      mapPlugins((key, use) => states[key] == null ? use : use.copyWith(state: states[key]));

  int indexOfChannel(int id) => channels.indexWhere((c) => c.id == id);

  Pattern? patternById(int id) {
    for (final p in patterns) {
      if (p.id == id) return p;
    }
    return null;
  }

  int indexOfPattern(int id) => patterns.indexWhere((p) => p.id == id);

  bool get anySolo => channels.any((c) => c.params.solo);

  /// Channel groups in first-use order.
  List<String> get groups => [
    for (final g in {for (final c in channels) c.group})
      if (g.isNotEmpty) g,
  ];

  Project copyWith({
    List<Channel>? channels,
    List<Pattern>? patterns,
    int? currentPattern,
    double? swing,
    Arrangement? arrangement,
    Mixer? mixer,
    List<MidiLink>? midiLinks,
    NarrationScript? narration,
    int? nextId,
  }) => Project(
    channels: channels ?? this.channels,
    patterns: patterns ?? this.patterns,
    currentPattern: currentPattern ?? this.currentPattern,
    swing: swing ?? this.swing,
    arrangement: arrangement ?? this.arrangement,
    mixer: mixer ?? this.mixer,
    midiLinks: midiLinks ?? this.midiLinks,
    narration: narration ?? this.narration,
    nextId: nextId ?? this.nextId,
  );

  Project updateChannel(int id, Channel Function(Channel) f) =>
      copyWith(channels: List.unmodifiable([for (final c in channels) c.id == id ? f(c) : c]));

  Project updatePattern(Pattern Function(Pattern) f) {
    final i = currentPattern.clamp(0, patterns.length - 1);
    return copyWith(
      patterns: List.unmodifiable([for (var k = 0; k < patterns.length; k++) k == i ? f(patterns[k]) : patterns[k]]),
    );
  }

  ProjectSync toSync() => ProjectSync(
    channels: [for (final c in channels) c.toSync()],
    patterns: [
      for (final p in patterns)
        PatternSync(
          lengthTicks: BigInt.from(p.lengthTicks),
          channelNotes: [for (final e in p.notes.entries) _NoteValues.of(e.value).toSync(e.key)],
        ),
    ],
    currentPattern: currentPattern,
    swing: swing,
    arrangement: arrangement.toSync(patterns, automation: automationSync(this)),
  );

  Map<String, Object?> toJson() => {
    'channels': [for (final c in channels) c.toJson()],
    'patterns': [for (final p in patterns) p.toJson()],
    'currentPattern': currentPattern,
    'swing': swing,
    'arrangement': arrangement.toJson(),
    'mixer': mixer.toJson(),
    if (midiLinks.isNotEmpty) 'midiLinks': [for (final m in midiLinks) m.toJson()],
    if (!narration.isEmpty) 'narration': narration.toJson(),
    'nextId': nextId,
  };

  static Project fromJson(Map<String, Object?> j) {
    final patterns = [
      for (final p in (j['patterns'] as List? ?? const [])) Pattern.fromJson((p as Map).cast<String, Object?>()),
    ];
    return Project(
      channels: List.unmodifiable([
        for (final c in (j['channels'] as List? ?? const [])) Channel.fromJson((c as Map).cast<String, Object?>()),
      ]),
      patterns: List.unmodifiable(patterns.isEmpty ? const [Pattern(id: 1, name: 'Pattern 1')] : patterns),
      currentPattern: (j['currentPattern'] as num?)?.toInt() ?? 0,
      swing: (j['swing'] as num?)?.toDouble() ?? 0,
      arrangement: Arrangement.fromJson((j['arrangement'] as Map?)?.cast<String, Object?>()),
      mixer: Mixer.fromJson(j['mixer']),
      midiLinks: List.unmodifiable([for (final m in (j['midiLinks'] as List? ?? const [])) ?MidiLink.fromJson(m)]),
      narration: NarrationScript.fromJson(j['narration']),
      nextId: (j['nextId'] as num?)?.toInt() ?? 1000,
    );
  }

  /// Tracks a new project starts with (more are added as needed).
  static const initialTracks = 8;

  /// A new project: four empty drum channels, like a blank drum machine,
  /// and an empty playlist.
  static Project initial() => Project(
    channels: const [
      Channel(id: 1, name: 'Kick', sampleId: 'builtin:kick', color: 0),
      Channel(id: 2, name: 'Clap', sampleId: 'builtin:clap', color: 1),
      Channel(id: 3, name: 'Hat Closed', sampleId: 'builtin:hat_closed', color: 2),
      Channel(id: 4, name: 'Snare', sampleId: 'builtin:snare', color: 3),
    ],
    patterns: const [Pattern(id: 5, name: 'Pattern 1')],
    arrangement: Arrangement(
      tracks: List.unmodifiable([
        for (var i = 0; i < initialTracks; i++) Track(id: 6 + i, name: 'Track ${i + 1}', color: i % 8),
      ]),
    ),
    nextId: 6 + initialTracks,
  );
}
