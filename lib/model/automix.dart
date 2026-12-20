import 'dart:math' as math;

import 'music_theory.dart' show isPitched;
import 'preset_library.dart';
import 'project.dart';

/// What a mixer insert carries, for mixing it.
enum MixRole { kick, snare, hats, perc, drums, bass, keys, pad, lead, vocal, audio }

/// One way of mixing a song.
class MixStyle {
  const MixStyle(
    this.id,
    this.name, {
    this.levels = const {},
    this.reverb = 1,
    this.space = 0.5,
    this.delay = 1,
    this.bright = 0,
    this.squeeze = 1,
    this.width = 1,
    this.lowEnd = 0,
  });

  final String id;

  /// Display name (our own words).
  final String name;

  /// Level changes per role, dB.
  final Map<MixRole, double> levels;

  /// Reverb send scale and room size 0..1.
  final double reverb;
  final double space;
  final double delay;

  /// High-shelf tilt on melodic parts, dB.
  final double bright;

  /// Compression amount scale.
  final double squeeze;
  final double width;

  /// Low-shelf on kick and bass, dB.
  final double lowEnd;
}

const List<MixStyle> mixStyles = [
  MixStyle('balanced', 'Balanced'),
  MixStyle('pop', 'Pop', levels: {MixRole.vocal: 1.5, MixRole.lead: 1}, bright: 1.5, squeeze: 1.2),
  MixStyle(
    'hiphop',
    'Hip-hop',
    levels: {MixRole.kick: 1.5, MixRole.snare: 1.5, MixRole.bass: 1, MixRole.vocal: 1.5, MixRole.pad: -2},
    reverb: 0.6,
    space: 0.35,
    lowEnd: 1.5,
    squeeze: 1.2,
  ),
  MixStyle(
    'trap',
    'Trap',
    levels: {MixRole.bass: 2, MixRole.hats: 1, MixRole.kick: 0.5, MixRole.keys: -1.5},
    reverb: 0.7,
    lowEnd: 2.5,
    bright: 1,
  ),
  MixStyle(
    'edm',
    'Big room',
    levels: {MixRole.kick: 2, MixRole.lead: 1, MixRole.pad: 1},
    reverb: 1.2,
    space: 0.7,
    width: 1.25,
    squeeze: 1.4,
    bright: 1.5,
  ),
  MixStyle(
    'house',
    'House',
    levels: {MixRole.kick: 1.5, MixRole.hats: 0.5, MixRole.bass: 0.5},
    reverb: 0.9,
    squeeze: 1.2,
  ),
  MixStyle(
    'techno',
    'Techno',
    levels: {MixRole.kick: 2.5, MixRole.perc: 1, MixRole.lead: -1, MixRole.vocal: -2},
    reverb: 0.8,
    space: 0.6,
    delay: 1.4,
    squeeze: 1.3,
  ),
  MixStyle(
    'rock',
    'Rock',
    levels: {MixRole.snare: 2, MixRole.audio: 1, MixRole.vocal: 1, MixRole.pad: -2},
    reverb: 0.7,
    space: 0.4,
    squeeze: 1.3,
    bright: 1,
  ),
  MixStyle(
    'metal',
    'Heavy',
    levels: {MixRole.kick: 1.5, MixRole.snare: 1.5, MixRole.audio: 1.5, MixRole.pad: -3},
    reverb: 0.5,
    space: 0.3,
    squeeze: 1.6,
    bright: 2,
  ),
  MixStyle(
    'jazz',
    'Jazz',
    levels: {MixRole.kick: -2, MixRole.hats: 1, MixRole.bass: 0.5, MixRole.keys: 1},
    reverb: 1.1,
    space: 0.45,
    squeeze: 0.5,
    width: 1.1,
  ),
  MixStyle(
    'acoustic',
    'Acoustic',
    levels: {MixRole.vocal: 1, MixRole.audio: 1, MixRole.kick: -2},
    reverb: 1,
    space: 0.4,
    squeeze: 0.6,
    bright: 0.5,
  ),
  MixStyle(
    'lofi',
    'Lo-fi',
    levels: {MixRole.hats: -2, MixRole.keys: 1, MixRole.kick: 0.5},
    reverb: 0.9,
    space: 0.45,
    bright: -3,
    squeeze: 1.2,
    width: 0.85,
  ),
  MixStyle(
    'ambient',
    'Ambient',
    levels: {MixRole.pad: 2.5, MixRole.kick: -3, MixRole.snare: -3},
    reverb: 1.8,
    space: 0.9,
    delay: 1.5,
    squeeze: 0.4,
    width: 1.35,
  ),
  MixStyle(
    'cinematic',
    'Cinematic',
    levels: {MixRole.pad: 2, MixRole.perc: 1, MixRole.lead: 1},
    reverb: 1.6,
    space: 0.85,
    squeeze: 0.6,
    width: 1.3,
    lowEnd: 1,
  ),
  MixStyle(
    'rnb',
    'Smooth R&B',
    levels: {MixRole.vocal: 2, MixRole.bass: 1, MixRole.hats: -1},
    reverb: 1.1,
    space: 0.5,
    lowEnd: 1,
    bright: 0.5,
  ),
  MixStyle(
    'reggae',
    'Reggae',
    levels: {MixRole.bass: 2.5, MixRole.keys: -1, MixRole.snare: 1},
    reverb: 1,
    delay: 1.6,
    lowEnd: 1.5,
    squeeze: 0.8,
  ),
  MixStyle(
    'latin',
    'Latin',
    levels: {MixRole.perc: 2, MixRole.hats: 0.5, MixRole.bass: 0.5},
    reverb: 0.9,
    width: 1.15,
    bright: 1,
  ),
  MixStyle('funk', 'Funk', levels: {MixRole.bass: 1.5, MixRole.snare: 1, MixRole.keys: 0.5}, reverb: 0.6, space: 0.35),
  MixStyle(
    'ballad',
    'Ballad',
    levels: {MixRole.vocal: 2, MixRole.keys: 1, MixRole.kick: -2, MixRole.hats: -2},
    reverb: 1.4,
    space: 0.7,
    squeeze: 0.7,
  ),
  MixStyle(
    'vocal',
    'Voice first',
    levels: {MixRole.vocal: 3.5, MixRole.lead: -2, MixRole.pad: -2, MixRole.keys: -1},
    reverb: 0.7,
    space: 0.4,
    squeeze: 1.1,
  ),
];

MixStyle mixStyleById(String id) => mixStyles.firstWhere((s) => s.id == id, orElse: () => mixStyles.first);

/// Where a mix role sits: loudness relative to the others (LUFS), pan, low
/// cut, compression (threshold below its level, ratio), sends.
class _RoleMix {
  const _RoleMix(
    this.lufs, {
    this.pan = 0,
    this.lowCut = 30,
    this.comp,
    this.reverb = 0,
    this.delay = 0,
    this.presence = 0,
    this.width = 1,
  });
  final double lufs;
  final double pan;
  final double lowCut;
  final (double, double)? comp;
  final double reverb;
  final double delay;
  final double presence;
  final double width;
}

const _roles = <MixRole, _RoleMix>{
  MixRole.kick: _RoleMix(-15, lowCut: 30, comp: (6, 4), reverb: 0),
  MixRole.snare: _RoleMix(-18, lowCut: 90, comp: (6, 4), reverb: 0.18, presence: 1.5),
  MixRole.hats: _RoleMix(-25, pan: 0.25, lowCut: 300, reverb: 0.06, width: 1.2),
  MixRole.perc: _RoleMix(-24, pan: -0.3, lowCut: 150, reverb: 0.14),
  MixRole.drums: _RoleMix(-15, lowCut: 30, comp: (6, 3), reverb: 0.08),
  MixRole.bass: _RoleMix(-17, lowCut: 30, comp: (8, 4), width: 0.6),
  MixRole.keys: _RoleMix(-21, pan: -0.2, lowCut: 120, comp: (4, 2), reverb: 0.2, delay: 0.05, width: 1.1),
  MixRole.pad: _RoleMix(-24, lowCut: 160, reverb: 0.3, width: 1.4),
  MixRole.lead: _RoleMix(-19, pan: 0.1, lowCut: 150, comp: (5, 3), reverb: 0.22, delay: 0.15, presence: 1),
  MixRole.vocal: _RoleMix(-16, lowCut: 90, comp: (8, 3.5), reverb: 0.2, delay: 0.1, presence: 2),
  MixRole.audio: _RoleMix(-20, pan: 0.15, lowCut: 70, comp: (4, 2.5), reverb: 0.15),
};

const _vocalWords = ['vocal', 'vox', 'voice', 'sing', 'lead vox', 'وکال', 'خواننده', 'آواز', 'صدا', 'گوینده', 'narrat'];

/// The role of channel [c] from its sound and its notes.
MixRole channelRole(Channel c, List<Note> notes) {
  final id = c.sampleId ?? '';
  final name = c.name.toLowerCase();
  if (c.instrument.kind == InstrumentKind.kit) return MixRole.drums;
  if (!isPitched(c)) {
    final lane = id.startsWith('builtin:') ? id.substring(8) : name;
    if (lane.contains('kick') || lane.contains('کیک') || RegExp(r'\bbd\b').hasMatch(lane)) return MixRole.kick;
    if (lane.contains('snare') || lane.contains('clap') || lane.contains('rim') || lane.contains('اسنیر')) {
      return MixRole.snare;
    }
    if (lane.contains('hat') ||
        lane.contains('shaker') ||
        lane.contains('crash') ||
        lane.contains('ride') ||
        lane.contains('cym')) {
      return MixRole.hats;
    }
    return MixRole.perc;
  }
  if (name.contains('bass') || name.contains('بیس') || name.contains('808')) return MixRole.bass;
  final patch = c.instrument.patchName;
  if (patch.isNotEmpty) {
    final orbit = c.instrument.kind == InstrumentKind.orbit;
    for (final p in orbit ? orbitLibrary : trioLibrary) {
      if (p.name != patch) continue;
      switch (p.category) {
        case PresetCategory.bass:
          return MixRole.bass;
        case PresetCategory.pad || PresetCategory.strings:
          return MixRole.pad;
        case PresetCategory.keys || PresetCategory.organ || PresetCategory.brass:
          return MixRole.keys;
        case PresetCategory.lead || PresetCategory.pluck || PresetCategory.arp || PresetCategory.bells:
          return MixRole.lead;
        case PresetCategory.percussion:
          return MixRole.perc;
        case PresetCategory.fx:
          return MixRole.pad;
      }
    }
  }
  if (notes.isEmpty) return MixRole.keys;
  final avg = notes.fold(0, (s, n) => s + n.key) / notes.length;
  if (avg < 50) return MixRole.bass;
  final starts = <int>{for (final n in notes) n.start};
  final poly = notes.length / math.max(1, starts.length);
  final avgLen = notes.fold(0, (s, n) => s + n.length) / notes.length;
  if (poly >= 2.5 && avgLen >= ppq * 2) return MixRole.pad;
  if (poly >= 1.8) return MixRole.keys;
  return MixRole.lead;
}

/// The role of audio track [t] from its name.
MixRole trackRole(Track t) {
  final n = t.name.toLowerCase();
  if (t.narrator || _vocalWords.any(n.contains)) return MixRole.vocal;
  if (n.contains('drum') || n.contains('درام') || n.contains('beat')) return MixRole.drums;
  if (n.contains('bass') || n.contains('بیس')) return MixRole.bass;
  return MixRole.audio;
}

/// A source of sound in the mix and the insert it plays through.
class MixSource {
  const MixSource({required this.name, required this.role, required this.insert, this.channelId, this.trackId});
  final String name;
  final MixRole role;
  final int insert;
  final int? channelId;
  final int? trackId;
}

/// Every channel with notes and every track with audio clips.
List<MixSource> mixSources(Project p) {
  final notesOf = <int, List<Note>>{};
  for (final pat in p.patterns) {
    for (final e in pat.notes.entries) {
      (notesOf[e.key] ??= []).addAll(e.value);
    }
  }
  final audioTracks = {
    for (final c in p.arrangement.clips)
      if (c.isAudio) c.trackId,
  };
  return [
    for (final c in p.channels)
      if ((notesOf[c.id] ?? const []).isNotEmpty)
        MixSource(name: c.name, role: channelRole(c, notesOf[c.id]!), insert: c.params.insert, channelId: c.id),
    for (final t in p.arrangement.tracks)
      if (audioTracks.contains(t.id)) MixSource(name: t.name, role: trackRole(t), insert: t.insert, trackId: t.id),
  ];
}

/// An insert the mix sets up, with the role it carries.
typedef MixedInsert = ({int insert, MixRole role, String name});

/// The result of [planMix]: the project with routing, effects, sends and
/// pans, and the inserts to set levels on.
typedef MixPlan = ({Project project, List<MixedInsert> inserts, int? reverb, int? delay});

EffectSlot fxSlot(int id, String name, Map<String, double> values) {
  final kind = fxKindSpecs.indexWhere((s) => s.name == name);
  final fx = EffectSlot.create(id, kind);
  final keys = [for (final p in fx.spec.params) p.key];
  final params = [...fx.params];
  for (final e in values.entries) {
    final i = keys.indexOf(e.key);
    if (i >= 0) params[i] = e.value;
  }
  return EffectSlot(id: fx.id, kind: kind, params: List.unmodifiable(params));
}

bool _blank(MixerInsert x) => x.slots.every((s) => s == null) && x.name.isEmpty && x.routes.length == 1;

/// Plans a mix of [p] in [style]: sources that play into the master get an
/// insert of their own; each mixed insert gets EQ and compression for its
/// role (its own effects stay, ours go into free slots and replace an
/// earlier auto-mix); a reverb and a delay insert are fed by sends. Levels
/// are set by the caller ([levelsFor]).
MixPlan planMix(Project p, MixStyle style, {required String reverbName, required String delayName}) {
  var next = p.nextId;
  var mixer = p.mixer;
  final sources = mixSources(p);
  final used = <int>{for (final c in p.channels) c.params.insert, for (final t in p.arrangement.tracks) t.insert}
    ..remove(masterInsert);
  int? freeInsert() {
    for (var i = 1; i < mixer.inserts.length; i++) {
      if (!used.contains(i) && _blank(mixer[i])) {
        used.add(i);
        return i;
      }
    }
    return null;
  }

  // Inserts shared by sources of different roles or the master: give each
  // source its own where there is room.
  final byInsert = <int, List<MixSource>>{};
  for (final s in sources) {
    (byInsert[s.insert] ??= []).add(s);
  }
  var channels = [...p.channels];
  var tracks = [...p.arrangement.tracks];
  final routed = <MixSource>[];
  for (final s in sources) {
    final share = byInsert[s.insert]!;
    final mixed = share.map((x) => x.role).toSet().length > 1;
    if (s.insert != masterInsert && !mixed) {
      routed.add(s);
      continue;
    }
    final to = freeInsert();
    if (to == null) {
      routed.add(s);
      continue;
    }
    if (s.channelId != null) {
      channels = [
        for (final c in channels) c.id == s.channelId ? c.copyWith(params: c.params.copyWith(insert: to)) : c,
      ];
    } else {
      tracks = [for (final t in tracks) t.id == s.trackId ? t.copyWith(insert: to) : t];
    }
    mixer = mixer.update(to, (x) => x.copyWith(name: s.name));
    routed.add(MixSource(name: s.name, role: s.role, insert: to, channelId: s.channelId, trackId: s.trackId));
  }

  // Send buses (reuse those of an earlier auto-mix by name).
  int? bus(String name, EffectSlot Function(int id) make) {
    for (var i = 1; i < mixer.inserts.length; i++) {
      if (mixer[i].name == name) {
        final fx = make(mixer[i].slot(0)?.id ?? next++);
        mixer = mixer.update(i, (x) => x.withSlot(0, fx));
        used.add(i);
        return i;
      }
    }
    final i = freeInsert();
    if (i == null) return null;
    mixer = mixer.update(i, (x) => x.copyWith(name: name).withSlot(0, make(next++)));
    return i;
  }

  final reverb = bus(
    reverbName,
    (id) => fxSlot(id, 'Nave', {
      'mix': 1,
      'size': 0.35 + style.space * 0.6,
      'decay': 0.8 + style.space * 3.2,
      'predelay': 10 + style.space * 30,
      'lowCut': 200,
      'highCut': style.bright < -1 ? 5000 : 9000,
    }),
  );
  final delay = bus(
    delayName,
    (id) => fxSlot(id, 'Relay', {'mix': 1, 'sync': 1, 'feedback': 0.3, 'lowCut': 250, 'highCut': 6000}),
  );

  // Per-insert processing, by the role that dominates it.
  final roles = <int, List<MixSource>>{};
  for (final s in routed) {
    if (s.insert == masterInsert) continue;
    (roles[s.insert] ??= []).add(s);
  }
  final inserts = <MixedInsert>[];
  final spread = <MixRole, int>{};
  for (final e in roles.entries) {
    final role = _dominant(e.value);
    final rm = _roles[role]!;
    final i = e.key;
    // Pan: alternate sides for repeated roles so they do not pile up.
    final n = spread[role] = (spread[role] ?? 0) + 1;
    final side = n.isOdd ? 1 : -1;
    final pan = (rm.pan * side * (1 + (n - 1) ~/ 2 * 0.4)).clamp(-0.8, 0.8).toDouble();
    final eq = fxSlot(_autoId(mixer[i], 'Contour') ?? next++, 'Contour', {
      'b1On': 1,
      'b1Type': 3,
      'b1Freq': rm.lowCut,
      'b1Slope': 1,
      // Low end on kick and bass.
      'b2On': (role == MixRole.kick || role == MixRole.bass) && style.lowEnd != 0 ? 1 : 0,
      'b2Type': 1,
      'b2Freq': 90,
      'b2Gain': style.lowEnd,
      // Mud out of the mids for everything but bass.
      'b4On': role == MixRole.bass || role == MixRole.kick ? 0 : 1,
      'b4Type': 0,
      'b4Freq': 320,
      'b4Gain': -1.5,
      'b4Q': 1,
      'b5On': rm.presence > 0 ? 1 : 0,
      'b5Type': 0,
      'b5Freq': role == MixRole.snare ? 2000 : 3500,
      'b5Gain': rm.presence,
      'b5Q': 0.9,
      'b7On': 1,
      'b7Type': 2,
      'b7Freq': 10000,
      'b7Gain': role == MixRole.bass || role == MixRole.kick ? 0 : style.bright,
    });
    final comp = rm.comp;
    final press = comp == null
        ? null
        : fxSlot(_autoId(mixer[i], 'Press') ?? next++, 'Press', {
            'threshold': -(comp.$1 * style.squeeze).clamp(2, 24) - 6,
            'ratio': (comp.$2 * (0.6 + 0.4 * style.squeeze)).clamp(1.2, 10),
            'attack': role == MixRole.kick || role == MixRole.snare ? 15 : 8,
            'release': 120,
            'knee': 6,
            'makeup': (comp.$1 * style.squeeze * 0.35).clamp(0, 6),
          });
    mixer = mixer.update(i, (x) {
      var out = _place(x, eq);
      if (press != null) out = _place(out, press);
      final routes = [
        for (final r in out.routes)
          if (r.to != reverb && r.to != delay) r,
        if (reverb != null && rm.reverb * style.reverb > 0.01)
          MixerRoute(to: reverb, level: (rm.reverb * style.reverb).clamp(0, 0.8).toDouble()),
        if (delay != null && rm.delay * style.delay > 0.01)
          MixerRoute(to: delay, level: (rm.delay * style.delay).clamp(0, 0.6).toDouble()),
      ];
      return out.copyWith(
        pan: pan,
        width: (rm.width * style.width).clamp(0.0, 2.0).toDouble(),
        routes: List.unmodifiable(routes),
      );
    });
    inserts.add((insert: i, role: role, name: e.value.first.name));
  }
  final project = p.copyWith(
    channels: List.unmodifiable(channels),
    arrangement: p.arrangement.copyWith(tracks: List.unmodifiable(tracks)),
    mixer: mixer,
    nextId: next,
  );
  return (project: project, inserts: inserts, reverb: reverb, delay: delay);
}

MixRole _dominant(List<MixSource> s) {
  final count = <MixRole, int>{};
  for (final x in s) {
    count[x.role] = (count[x.role] ?? 0) + 1;
  }
  if (count.length > 1 && count.keys.every((r) => _drumRoles.contains(r))) return MixRole.drums;
  return count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

const _drumRoles = {MixRole.kick, MixRole.snare, MixRole.hats, MixRole.perc, MixRole.drums};

/// The id of the auto-mix effect of [kind] already on [x] (from the last
/// slots, where auto-mix puts its effects).
int? _autoId(MixerInsert x, String kind) {
  for (var s = fxSlotCount - 1; s >= fxSlotCount - 3; s--) {
    final fx = x.slot(s);
    if (fx != null && fx.spec.name == kind) return fx.id;
  }
  return null;
}

/// Puts [fx] where an effect with its id is, else into the first free one
/// of the last three slots (left as is when none is free).
MixerInsert _place(MixerInsert x, EffectSlot fx) {
  for (var s = 0; s < fxSlotCount; s++) {
    if (x.slot(s)?.id == fx.id) return x.withSlot(s, fx);
  }
  for (var s = fxSlotCount - 3; s < fxSlotCount; s++) {
    if (x.slot(s) == null) return x.withSlot(s, fx);
  }
  return x;
}

/// Target loudness of [role] in [style], LUFS.
double targetLufs(MixRole role, MixStyle style) => _roles[role]!.lufs + (style.levels[role] ?? 0);

/// Fader positions for [inserts] measured at unity ([measured], LUFS), so
/// each lands on its target; silent inserts keep their fader.
Map<int, double> levelsFor(List<MixedInsert> inserts, Map<int, double> measured, MixStyle style) => {
  for (final x in inserts)
    if ((measured[x.insert] ?? -70) > -60)
      x.insert: (unityVolume * math.sqrt(math.pow(10, (targetLufs(x.role, style) - measured[x.insert]!) / 20)))
          .clamp(0.05, 1.0)
          .toDouble(),
};
