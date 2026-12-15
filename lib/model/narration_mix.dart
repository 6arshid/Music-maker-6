import 'dart:math' as math;

import 'arrange_tools.dart';
import 'project.dart';

/// Where narration lives in the mix, as pure functions on a [Project]:
///
/// - the narrator track (the track marked [Track.narrator]) plays into its
///   own insert, which starts with a voice chain — high-pass at 80 Hz
///   (Contour), gentle compression (Press) and a de-esser (Tame) — and
///   feeds the master;
/// - ducking puts the music on a "Music" bus whose first effect is a
///   sidechain compressor (Tide) keyed by the narrator insert: while the
///   narrator speaks the music goes down by the ducking amount.
///
/// Everything is ordinary mixer state, so it shows (and can be changed) in
/// the mixer, is saved with the project and can be undone.

/// Names given to what narration creates (localized by the caller).
class NarrationNames {
  const NarrationNames({required this.track, required this.narratorInsert, required this.musicInsert});

  final String track;
  final String narratorInsert;
  final String musicInsert;
}

/// Palette colours of the narrator track / insert and of the music bus.
const int narratorColor = 1;
const int musicBusColor = 0;

/// Ducking amount limits (dB) and the default.
const double minDuckDb = 1;
const double maxDuckDb = 30;
const double defaultDuckDb = 10;

/// The high-pass of the voice chain.
const double narratorHighPassHz = 80;

/// The narrator track, if there is one.
Track? narratorTrack(Project p) {
  for (final t in p.arrangement.tracks) {
    if (t.narrator) return t;
  }
  return null;
}

/// The narrator track's insert, −1 when there is none (or it plays
/// straight into the master).
int narratorInsertOf(Project p) {
  final t = narratorTrack(p);
  return t == null || t.insert <= masterInsert ? -1 : t.insert;
}

/// The insert the narrator ducks: one it sends a sidechain feed to whose
/// effects include a Tide listening to its sidechain. −1 when none.
int musicBusOf(Project p) => _ducker(p)?.$1 ?? -1;

/// The ducking compressor: (insert, slot, effect).
(int, int, EffectSlot)? _ducker(Project p) {
  final n = narratorInsertOf(p);
  if (n < 0) return null;
  for (final r in p.mixer[n].routes) {
    if (!r.sidechain || r.to <= masterInsert || r.to == n) continue;
    final x = p.mixer[r.to];
    for (var s = 0; s < fxSlotCount; s++) {
      final fx = x.slot(s);
      if (fx != null && fx.kind == FxKind.tide && fx.i(TideP.source) == 0) return (r.to, s, fx);
    }
  }
  return null;
}

/// The ducking compressor, if ducking is set up.
EffectSlot? duckerOf(Project p) => _ducker(p)?.$3;

/// Ducking is set up and not bypassed.
bool duckingOn(Project p) => duckerOf(p)?.enabled ?? false;

/// The ducking amount in dB (the default when not set up).
double duckDepthOf(Project p) => duckerOf(p)?.v(TideP.depth) ?? defaultDuckDb;

/// The voice chain of a new narrator insert, with effect ids from [firstId].
List<EffectSlot> narratorChain(int firstId) => [
  EffectSlot.create(firstId, FxKind.contour).withParams({
    ContourP.band(0, ContourP.on): 1,
    ContourP.band(0, ContourP.type): 3, // low cut
    ContourP.band(0, ContourP.freq): narratorHighPassHz,
    ContourP.band(0, ContourP.slope): 1, // 24 dB/oct
  }),
  EffectSlot.create(firstId + 1, FxKind.press).withParams({
    PressP.threshold: -20,
    PressP.ratio: 2.5,
    PressP.attack: 10,
    PressP.release: 150,
    PressP.knee: 6,
    PressP.makeup: 2,
    PressP.detect: 1, // RMS
  }),
  EffectSlot.create(firstId + 2, FxKind.tame).withParams({TameP.range: 6}),
];

/// The ducking compressor of a new music bus.
EffectSlot duckerEffect(int id, double depthDb) => EffectSlot.create(id, FxKind.tide).withParams({
  TideP.source: 0, // sidechain
  TideP.threshold: -40,
  TideP.depth: depthDb.clamp(minDuckDb, maxDuckDb),
  TideP.attack: 20,
  TideP.hold: 200,
  TideP.release: 500,
  TideP.keyHpf: 120,
});

/// Inserts that something uses: channels, tracks, settings, effects,
/// routes into them, automation and MIDI links. An insert with nothing
/// but one feed at unity (to the master, or to the music bus once ducking
/// is set up) is free.
Set<int> usedInserts(Project p) {
  final used = <int>{masterInsert};
  for (final c in p.channels) {
    used.add(c.params.insert);
  }
  for (final t in p.arrangement.tracks) {
    used.add(t.insert);
  }
  for (var i = 1; i < p.mixer.inserts.length; i++) {
    final x = p.mixer[i];
    final pristine =
        x.routes.length == 1 &&
        !x.routes.first.sidechain &&
        x.routes.first.level == 1 &&
        x.name.isEmpty &&
        x.color < 0 &&
        x.volume == unityVolume &&
        x.pan == 0 &&
        x.width == 1 &&
        !x.invert &&
        !x.mute &&
        !x.solo &&
        x.effectCount == 0 &&
        !x.hasInput &&
        !x.arm &&
        !x.monitor;
    if (!pristine) used.add(i);
    used.addAll([for (final r in x.routes) r.to]);
  }
  void target(String? key) {
    if (key == null) return;
    final m = RegExp(r'^(?:ins|send):(\d+)(?::(\d+))?').firstMatch(key);
    if (m == null) return;
    used.add(int.parse(m.group(1)!));
    if (m.group(2) != null) used.add(int.parse(m.group(2)!));
  }

  for (final c in p.arrangement.clips) {
    if (c.isAutomation) target(c.target);
  }
  for (final l in p.midiLinks) {
    target(l.target);
  }
  return used;
}

/// The highest free insert (not in [exclude]), −1 when all are used.
int freeInsert(Project p, {Set<int> exclude = const {}}) {
  final used = usedInserts(p);
  for (var i = p.mixer.inserts.length - 1; i > masterInsert; i--) {
    if (!used.contains(i) && !exclude.contains(i)) return i;
  }
  return -1;
}

/// [p] with a narrator track (the first track) playing into a free insert
/// with the voice chain. An existing narrator track is kept as it is; one
/// that plays into the master gets an insert. Unchanged (identical) when
/// there is nothing to do or no insert is free.
Project ensureNarrator(Project p, NarrationNames names) {
  final existing = narratorTrack(p);
  if (existing != null && existing.insert > masterInsert) return p;
  final insert = freeInsert(p);
  if (insert < 0) return p;
  var next = p.nextId;
  final a = p.arrangement;
  final Arrangement arrangement;
  if (existing != null) {
    arrangement = a.updateTrack(existing.id, (t) => t.copyWith(insert: insert));
  } else {
    final track = Track(id: next++, name: names.track, color: narratorColor, insert: insert, narrator: true);
    arrangement = a.copyWith(tracks: List.unmodifiable([track, ...a.tracks]));
  }
  final chain = narratorChain(next);
  next += chain.length;
  final mixer = p.mixer.update(
    insert,
    (x) => x.copyWith(
      name: names.narratorInsert,
      color: narratorColor,
      routes: const [MixerRoute(to: masterInsert)],
      slots: List.unmodifiable([for (var s = 0; s < fxSlotCount; s++) s < chain.length ? chain[s] : null]),
    ),
  );
  return p.copyWith(arrangement: arrangement, mixer: mixer, nextId: next);
}

/// What still plays straight into the master while ducking is set up, so
/// the narrator cannot duck it.
typedef DuckBypass = ({List<int> channels, List<int> tracks, List<int> inserts});

DuckBypass duckBypass(Project p) {
  final bus = musicBusOf(p);
  if (bus < 0) return (channels: const [], tracks: const [], inserts: const []);
  final n = narratorInsertOf(p);
  final audioTracks = {
    for (final c in p.arrangement.clips)
      if (c.isAudio) c.trackId,
  };
  final usedInserts = <int>{
    for (final c in p.channels) c.params.insert,
    for (final t in p.arrangement.tracks)
      if (audioTracks.contains(t.id)) t.insert,
    for (var i = 1; i < p.mixer.inserts.length; i++)
      if (p.mixer[i].hasInput) i,
  };
  return (
    channels: [
      for (final c in p.channels)
        if (c.params.insert == masterInsert) c.id,
    ],
    tracks: [
      for (final t in p.arrangement.tracks)
        if (!t.narrator && t.insert == masterInsert && audioTracks.contains(t.id)) t.id,
    ],
    inserts: [
      for (var i = 1; i < p.mixer.inserts.length; i++)
        if (i != n &&
            i != bus &&
            !_hears(p.mixer, n, i) &&
            p.mixer[i].audioRoutes.any((r) => r.to == masterInsert) &&
            _hasSource(p, i, usedInserts))
          i,
    ],
  );
}

/// Whether insert [from] plays into insert [to], directly or through
/// others. Sidechain feeds do not count: they steer, but are not heard.
bool _hears(Mixer m, int from, int to) {
  final seen = <int>{};
  final stack = [from];
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    if (i == to) return true;
    if (!seen.add(i)) continue;
    stack.addAll([for (final r in m[i].audioRoutes) r.to]);
  }
  return false;
}

/// Whether anything plays into insert [i] (directly or through others).
bool _hasSource(Project p, int i, Set<int> direct) {
  if (direct.contains(i)) return true;
  for (final s in p.mixer.sourcesOf(i)) {
    final r = p.mixer[s].route(i);
    if (r != null && !r.sidechain && s != i && _hasSource(p, s, direct)) return true;
  }
  return false;
}

/// [p] with music that plays straight into the master moved onto the
/// music bus: channels and audio tracks on the master, and inserts that
/// feed the master (except the narrator, the bus and inserts the narrator
/// feeds, such as its own reverb).
Project routeMusicThroughBus(Project p) {
  final bus = musicBusOf(p);
  if (bus < 0) return p;
  final n = narratorInsertOf(p);
  var changed = false;
  final channels = [
    for (final c in p.channels)
      if (c.params.insert == masterInsert)
        () {
          changed = true;
          return c.copyWith(params: c.params.copyWith(insert: bus));
        }()
      else
        c,
  ];
  final a = p.arrangement;
  final tracks = [
    for (final t in a.tracks)
      if (!t.narrator && t.insert == masterInsert)
        () {
          changed = true;
          return t.copyWith(insert: bus);
        }()
      else
        t,
  ];
  var mixer = p.mixer;
  for (var i = 1; i < mixer.inserts.length; i++) {
    if (i == n || i == bus || _hears(mixer, n, i)) continue;
    final toMaster = mixer[i].route(masterInsert);
    if (toMaster == null || toMaster.sidechain || mixer[i].route(bus) != null) continue;
    final rerouted = List<MixerRoute>.unmodifiable([
      for (final r in mixer[i].routes) r.to == masterInsert ? MixerRoute(to: bus, level: r.level) : r,
    ]);
    final without = mixer.update(
      i,
      (x) => x.copyWith(routes: List.unmodifiable(x.routes.where((r) => r.to != masterInsert))),
    );
    if (!without.canRoute(i, bus)) continue;
    mixer = without.update(i, (x) => x.copyWith(routes: rerouted));
    changed = true;
  }
  if (!changed) return p;
  return p.copyWith(
    channels: List.unmodifiable(channels),
    arrangement: a.copyWith(tracks: List.unmodifiable(tracks)),
    mixer: mixer,
  );
}

/// [p] with ducking on at [depthDb]: makes the narrator if needed, then
/// either turns the existing ducking compressor on (puts it back when it
/// was taken off the music bus), or sets up a music bus (a free insert
/// into the master, with the compressor) keyed by the narrator and moves
/// the music onto it. Null when no insert is free.
Project? withDucking(Project p, NarrationNames names, {required double depthDb}) {
  final depth = depthDb.clamp(minDuckDb, maxDuckDb).toDouble();
  var q = ensureNarrator(p, names);
  final n = narratorInsertOf(q);
  if (n < 0) return null;
  final found = _ducker(q);
  if (found != null) {
    final (insert, slot, fx) = found;
    final next = fx.copyWith(enabled: true).withParam(TideP.depth, depth);
    return next == fx ? q : q.copyWith(mixer: q.mixer.update(insert, (x) => x.withSlot(slot, next)));
  }
  final id = q.nextId;
  for (final r in q.mixer[n].routes) {
    final x = q.mixer[r.to];
    final slot = x.slots.indexOf(null);
    if (!r.sidechain || r.to == masterInsert || x.name != names.musicInsert || slot < 0) continue;
    q = q.copyWith(mixer: q.mixer.update(r.to, (x) => x.withSlot(slot, duckerEffect(id, depth))), nextId: id + 1);
    return routeMusicThroughBus(q);
  }
  final bus = freeInsert(q, exclude: {n});
  if (bus < 0) return null;
  var mixer = q.mixer.update(
    bus,
    (x) => x.copyWith(
      name: names.musicInsert,
      color: musicBusColor,
      routes: const [MixerRoute(to: masterInsert)],
      slots: List.unmodifiable([for (var s = 0; s < fxSlotCount; s++) s == 0 ? duckerEffect(id, depth) : null]),
    ),
  );
  if (!mixer.canRoute(n, bus)) return null;
  mixer = mixer.update(
    n,
    (x) => x.copyWith(routes: List.unmodifiable([...x.routes, MixerRoute(to: bus, sidechain: true)])),
  );
  q = q.copyWith(mixer: mixer, nextId: id + 1);
  return routeMusicThroughBus(q);
}

/// [p] with the ducking compressor bypassed (routing stays, so turning it
/// back on is instant). Identical when ducking is not set up.
Project withoutDucking(Project p) {
  final found = _ducker(p);
  if (found == null || !found.$3.enabled) return p;
  final (insert, slot, fx) = found;
  return p.copyWith(mixer: p.mixer.update(insert, (x) => x.withSlot(slot, fx.copyWith(enabled: false))));
}

/// [p] with the ducking amount set. Identical when ducking is not set up.
Project withDuckDepth(Project p, double depthDb) {
  final found = _ducker(p);
  if (found == null) return p;
  final (insert, slot, fx) = found;
  final next = fx.withParam(TideP.depth, depthDb.clamp(minDuckDb, maxDuckDb).toDouble());
  return next == fx ? p : p.copyWith(mixer: p.mixer.update(insert, (x) => x.withSlot(slot, next)));
}

// ---- placing lines ----------------------------------------------------------

/// Clips of [line] on the playlist (audio clips playing one of its takes).
List<Clip> placedClips(Project p, NarrationLine line) {
  if (line.takes.isEmpty) return const [];
  final ids = {for (final t in line.takes) t.sampleId};
  return [
    for (final c in p.arrangement.clips)
      if (c.isAudio && ids.contains(c.sampleId)) c,
  ];
}

/// A clip name: the start of the text, on one line (cut between code
/// points, so a letter is never split).
String narrationClipName(String text, {int max = 40}) {
  final one = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = one.runes.toList();
  if (runes.length <= max) return one;
  return '${String.fromCharCodes(runes.take(max - 1)).trimRight()}…';
}

/// Start ticks for clips of the given lengths (in ticks), none of which
/// starts while another clip of the track ([occupied], as start and end
/// ticks) is still speaking:
///
/// - the first line starts at [from] — or, when a clip is there already,
///   in the first gap after it that is long enough — and the others follow
///   one after another with [gapTicks] between them;
/// - with [markers], line n starts on the n-th free marker at or after
///   [from] (exactly, also when the line before runs past it); lines left
///   over after the last marker follow one another.
List<int> narrationStarts({
  required List<int> lengths,
  required int from,
  required int gapTicks,
  List<int> markers = const [],
  List<(int, int)> occupied = const [],
}) {
  final busy = [...occupied]..sort((a, b) => a.$1.compareTo(b.$1));
  final gap = math.max(0, gapTicks);
  bool covered(int tick) => busy.any((o) => tick >= o.$1 && tick < o.$2);
  final marks = [
    for (final m in [...markers]..sort())
      if (m >= from && !covered(m)) m,
  ];
  // [chosen]: the tick comes from the user, so it only moves when a clip
  // covers it; otherwise the whole clip has to fit.
  int place(int want, int length, {required bool chosen}) {
    var start = want;
    var moved = !chosen;
    for (final (s, e) in busy) {
      if (start >= e) continue;
      if (start < s && !(moved && start + length > s)) break;
      start = e + gap;
      moved = true;
    }
    return start;
  }

  final out = <int>[];
  var at = math.max(0, from);
  for (var k = 0; k < lengths.length; k++) {
    final length = math.max(minClipTicks, lengths[k]);
    final start = k < marks.length ? marks[k] : place(at, length, chosen: k == 0);
    out.add(start);
    at = start + length + gap;
  }
  return out;
}
