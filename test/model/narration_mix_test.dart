import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/model/narration_mix.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

const names = NarrationNames(track: 'Narrator', narratorInsert: 'Narrator', musicInsert: 'Music');

/// Every id a project hands out.
List<int> allIds(Project p) => [
  for (final c in p.channels) c.id,
  for (final pat in p.patterns) pat.id,
  for (final t in p.arrangement.tracks) t.id,
  for (final c in p.arrangement.clips) c.id,
  for (final l in p.narration.lines) ...[l.id, for (final t in l.takes) t.id],
  for (final x in p.mixer.inserts)
    for (final s in x.slots) ?s?.id,
];

void expectSoundIds(Project p) {
  final ids = allIds(p);
  expect(ids.toSet(), hasLength(ids.length), reason: 'ids are unique');
  expect(ids.every((i) => i < p.nextId), isTrue, reason: 'nextId is past all ids');
}

Project withInserts(Project p, Map<int, MixerInsert Function(MixerInsert)> f) {
  var m = p.mixer;
  for (final e in f.entries) {
    m = m.update(e.key, e.value);
  }
  return p.copyWith(mixer: m);
}

void main() {
  group('the narrator track', () {
    test('is the first track, plays into a free insert with the voice chain', () {
      final p0 = Project.initial();
      final p = ensureNarrator(p0, names);
      final t = p.arrangement.tracks.first;
      expect(t.narrator, isTrue);
      expect(t.name, 'Narrator');
      expect(t.insert, mixerInsertCount - 1);
      expect(p.arrangement.tracks.length, p0.arrangement.tracks.length + 1);
      expect(narratorTrack(p), t);
      expect(narratorInsertOf(p), t.insert);

      final x = p.mixer[t.insert];
      expect(x.name, 'Narrator');
      expect(x.routes, const [MixerRoute(to: masterInsert)]);
      final fx = [for (final s in x.slots) ?s];
      expect([for (final f in fx) f.kind], [FxKind.contour, FxKind.press, FxKind.tame]);
      // High-pass at 80 Hz, 24 dB/oct.
      expect(fx[0].v(ContourP.band(0, ContourP.on)), 1);
      expect(fx[0].v(ContourP.band(0, ContourP.type)), 3);
      expect(fx[0].v(ContourP.band(0, ContourP.freq)), 80);
      expect(fx[0].v(ContourP.band(0, ContourP.slope)), 1);
      // Gentle compression.
      expect(fx[1].v(PressP.ratio), lessThanOrEqualTo(3));
      expectSoundIds(p);
    });

    test('is made once; a narrator on the master gets an insert', () {
      final p = ensureNarrator(Project.initial(), names);
      expect(identical(ensureNarrator(p, names), p), isTrue);
      final t = narratorTrack(p)!;
      final moved = p.copyWith(arrangement: p.arrangement.updateTrack(t.id, (x) => x.copyWith(insert: 0, name: 'VO')));
      expect(narratorInsertOf(moved), -1);
      final fixed = ensureNarrator(moved, names);
      expect(narratorTrack(fixed)!.name, 'VO', reason: 'its name is the user\'s');
      expect(narratorInsertOf(fixed), greaterThan(0));
      expect(fixed.arrangement.tracks.length, p.arrangement.tracks.length);
      expectSoundIds(fixed);
    });

    test('never takes an insert that something uses', () {
      const last = mixerInsertCount - 1;
      var p = Project.initial();
      p = p.copyWith(
        channels: [p.channels.first.copyWith(params: p.channels.first.params.copyWith(insert: last))],
        arrangement: p.arrangement.updateTrack(p.arrangement.tracks.first.id, (t) => t.copyWith(insert: last - 1)),
        midiLinks: const [MidiLink(source: 7, target: 'ins:${last - 2}:vol')],
      );
      p = withInserts(p, {
        last - 3: (x) => x.copyWith(name: 'Keep me'),
        1: (x) => x.copyWith(
          routes: const [
            MixerRoute(to: masterInsert),
            MixerRoute(to: last - 4),
          ],
        ),
        last - 5: (x) => x.withSlot(0, EffectSlot.create(900, FxKind.nave)),
        last - 6: (x) => x.copyWith(inputLeft: 0),
        last - 7: (x) => x.copyWith(volume: 0.5),
      });
      expect(freeInsert(p), last - 8);
      expect(narratorInsertOf(ensureNarrator(p, names)), last - 8);
    });

    test('without a free insert nothing changes', () {
      final p = withInserts(Project.initial(), {
        for (var i = 1; i < mixerInsertCount; i++) i: (x) => x.copyWith(name: 'Used'),
      });
      expect(freeInsert(p), -1);
      expect(identical(ensureNarrator(p, names), p), isTrue);
      expect(withDucking(p, names, depthDb: 10), isNull);
    });
  });

  group('ducking', () {
    test('keys a compressor on a music bus from the narrator and moves the music there', () {
      var p = Project.initial();
      // Channel 2 on insert 3, which feeds the master at half level;
      // insert 4 is a reverb the narrator is sent to later.
      p = p.copyWith(
        channels: [for (final c in p.channels) c.id == 2 ? c.copyWith(params: c.params.copyWith(insert: 3)) : c],
      );
      p = withInserts(p, {
        3: (x) => x.copyWith(
          name: 'Claps',
          routes: const [MixerRoute(to: masterInsert, level: 0.5)],
        ),
      });
      final q = withDucking(p, names, depthDb: 12)!;
      final n = narratorInsertOf(q);
      final bus = musicBusOf(q);
      expect(n, greaterThan(0));
      expect(bus, greaterThan(0));
      expect(bus, isNot(n));
      expect(q.mixer[bus].name, 'Music');
      expect(q.mixer[bus].routes, const [MixerRoute(to: masterInsert)]);

      final tide = duckerOf(q)!;
      expect(tide.kind, FxKind.tide);
      expect(tide.i(TideP.source), 0, reason: 'listens to its sidechain');
      expect(tide.v(TideP.depth), 12);
      expect(duckingOn(q), isTrue);
      expect(duckDepthOf(q), 12);

      expect(q.mixer[n].route(bus)!.sidechain, isTrue);
      expect(q.mixer[n].route(masterInsert)!.sidechain, isFalse, reason: 'the narrator itself is not ducked');
      for (final c in q.channels) {
        expect(c.params.insert, c.id == 2 ? 3 : bus);
      }
      expect(q.mixer[3].routes, [MixerRoute(to: bus, level: 0.5)], reason: 'levels stay');
      for (final t in q.arrangement.tracks) {
        expect(t.insert, t.narrator ? n : bus);
      }
      expect(duckBypass(q), (channels: isEmpty, tracks: isEmpty, inserts: isEmpty).matches);
      expectSoundIds(q);
      // It survives saving.
      final back = Project.fromJson(q.toJson());
      expect(duckDepthOf(back), 12);
      expect(musicBusOf(back), bus);
    });

    test('off bypasses the compressor, on again brings it back as it was', () {
      final on = withDucking(Project.initial(), names, depthDb: 8)!;
      final off = withoutDucking(on);
      expect(duckingOn(off), isFalse);
      expect(duckerOf(off), isNotNull);
      expect(duckDepthOf(off), 8);
      expect(identical(withoutDucking(off), off), isTrue);
      final again = withDucking(off, names, depthDb: 8)!;
      expect(again.mixer.toJson(), on.mixer.toJson());
      expect(identical(withDucking(on, names, depthDb: 8), on), isTrue);
    });

    test('the amount stays within its limits and can be changed', () {
      final p = withDucking(Project.initial(), names, depthDb: 500)!;
      expect(duckDepthOf(p), maxDuckDb);
      expect(duckDepthOf(withDuckDepth(p, 6.5)), 6.5);
      expect(duckDepthOf(withDuckDepth(p, -3)), minDuckDb);
      final plain = Project.initial();
      expect(identical(withDuckDepth(plain, 6), plain), isTrue);
      expect(duckDepthOf(plain), defaultDuckDb);
    });

    test('music added later that plays straight into the master is found and moved', () {
      final p = withDucking(Project.initial(), names, depthDb: 10)!;
      final bus = musicBusOf(p);
      final n = narratorInsertOf(p);
      const late_ = Channel(id: 500, name: 'Late', sampleId: 'builtin:kick', color: 0);
      const lateTrack = Track(id: 501, name: 'Guitar');
      var q = p.copyWith(
        channels: [
          ...p.channels,
          late_,
          late_.copyWith(id: 502, params: late_.params.copyWith(insert: 7)),
        ],
        arrangement: p.arrangement.copyWith(
          tracks: [...p.arrangement.tracks, lateTrack],
          clips: const [
            Clip(id: 503, trackId: 501, kind: ClipKind.audio, start: 0, length: 960, sampleId: 'file:C:/g.wav'),
          ],
        ),
        nextId: 504,
      );
      // The narrator's own reverb (insert 9) is not music.
      q = withInserts(q, {
        n: (x) => x.copyWith(routes: [...x.routes, const MixerRoute(to: 9, level: 0.3)]),
        9: (x) => x.copyWith(routes: const [MixerRoute(to: masterInsert)]),
        // Routed back to the master by hand.
        7: (x) => x.copyWith(routes: const [MixerRoute(to: masterInsert)]),
        // So is this one, but nothing plays into it.
        8: (x) => x.copyWith(routes: const [MixerRoute(to: masterInsert)]),
      });
      final b = duckBypass(q);
      expect(b.channels, [500]);
      expect(b.tracks, [501]);
      expect(b.inserts, [7]);

      final fixed = routeMusicThroughBus(q);
      expect(fixed.channels.firstWhere((c) => c.id == 500).params.insert, bus);
      expect(fixed.arrangement.tracks.last.insert, bus);
      expect(fixed.mixer[7].routes, [MixerRoute(to: bus)]);
      expect(fixed.mixer[9].routes, const [MixerRoute(to: masterInsert)]);
      expect(duckBypass(fixed).channels, isEmpty);
      expect(duckBypass(fixed).tracks, isEmpty);
      expect(duckBypass(fixed).inserts, isEmpty);
      expect(identical(routeMusicThroughBus(fixed), fixed), isTrue);
    });

    test('a removed compressor is put back on the same bus', () {
      final p = withDucking(Project.initial(), names, depthDb: 10)!;
      final bus = musicBusOf(p);
      final bare = withInserts(p, {bus: (x) => x.withSlot(0, null)});
      expect(duckerOf(bare), isNull);
      expect(duckingOn(bare), isFalse);
      final again = withDucking(bare, names, depthDb: 14)!;
      expect(musicBusOf(again), bus);
      expect(duckDepthOf(again), 14);
      expectSoundIds(again);
    });

    test('a renamed bus without its compressor becomes music like any other', () {
      final p = withDucking(Project.initial(), names, depthDb: 10)!;
      final old = musicBusOf(p);
      final bare = withInserts(p, {old: (x) => x.withSlot(0, null).copyWith(name: 'My bus')});
      final again = withDucking(bare, names, depthDb: 10)!;
      final bus = musicBusOf(again);
      expect(bus, isNot(old));
      expect(again.mixer[old].route(bus), isNotNull, reason: 'what it carries is ducked');
      expect(again.mixer[old].route(masterInsert), isNull);
      expect(duckBypass(again).inserts, isEmpty);
    });

    test('an insert that the music bus feeds is not routed back into it', () {
      final p = withDucking(Project.initial(), names, depthDb: 10)!;
      final bus = musicBusOf(p);
      final q = withInserts(p, {
        bus: (x) => x.copyWith(routes: const [MixerRoute(to: 12)]),
        12: (x) => x.copyWith(
          name: 'After the bus',
          routes: const [MixerRoute(to: masterInsert)],
        ),
      });
      final r = routeMusicThroughBus(q);
      expect(r.mixer[12].routes, const [MixerRoute(to: masterInsert)]);
    });
  });

  group('where lines start', () {
    test('one after another, with the gap between', () {
      expect(narrationStarts(lengths: [1000, 500, 800], from: 960, gapTicks: 240), [960, 2200, 2940]);
      expect(narrationStarts(lengths: [5], from: -40, gapTicks: -5), [0]);
    });

    test('after a clip that is already speaking there', () {
      expect(narrationStarts(lengths: [1000], from: 500, gapTicks: 100, occupied: [(0, 700)]), [800]);
      // The gap after it is too short: after the next one.
      expect(narrationStarts(lengths: [1000], from: 500, gapTicks: 100, occupied: [(1200, 2000), (0, 700)]), [2100]);
      // From a free tick it stays there, as the user asked.
      expect(narrationStarts(lengths: [1000], from: 800, gapTicks: 100, occupied: [(1200, 2000)]), [800]);
    });

    test('later lines go around clips that are in the way', () {
      expect(narrationStarts(lengths: [400, 400, 400], from: 0, gapTicks: 100, occupied: [(700, 1500)]), [
        0,
        1600,
        2100,
      ]);
      expect(narrationStarts(lengths: [400, 150], from: 0, gapTicks: 50, occupied: [(700, 1500)]), [0, 450]);
    });

    test('on the markers from the playhead on, the rest after the last one', () {
      expect(narrationStarts(lengths: [100, 100, 100, 100], from: 900, gapTicks: 10, markers: [3840, 0, 960, 1920]), [
        960,
        1920,
        3840,
        3950,
      ]);
      // Exactly on the markers, also when a line runs past the next one.
      expect(narrationStarts(lengths: [5000, 100], from: 0, gapTicks: 10, markers: [0, 960]), [0, 960]);
      // A marker inside a clip is skipped.
      expect(
        narrationStarts(lengths: [100, 100], from: 0, gapTicks: 10, markers: [0, 960, 1920], occupied: [(900, 1000)]),
        [0, 1920],
      );
      expect(narrationStarts(lengths: [100], from: 5000, gapTicks: 10, markers: [0, 960]), [5000]);
    });
  });

  group('commands', () {
    late ProviderContainer c;
    late ProjectNotifier pn;
    Project p() => c.read(projectProvider);

    NarrationTake take(String file, {String text = 'hello', double seconds = 2}) =>
        NarrationTake(id: 0, sampleId: 'file:$file', text: text, seconds: seconds);

    setUp(() async {
      c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(await testPrefs()),
          engineApiProvider.overrideWithValue(FakeEngineApi()),
        ],
      );
      pn = c.read(projectProvider.notifier);
    });
    tearDown(() => c.dispose());

    test('lines are added, edited, moved and deleted as undo steps', () {
      final before = p();
      final ids = pn.addNarrationLines(['one', 'two', 'three']);
      expect(p().narration.lines.map((l) => l.text), ['one', 'two', 'three']);
      expect(p().narration.lines.map((l) => l.id), ids);
      final more = pn.addNarrationLines(['after one'], after: ids.first);
      expect(p().narration.lines.map((l) => l.id), [ids[0], more.single, ids[1], ids[2]]);
      expect(pn.addNarrationLines(const []), isEmpty);

      pn.setNarrationText(ids[1], 'tw');
      pn.setNarrationText(ids[1], 'two!');
      expect(p().narration.line(ids[1])!.text, 'two!');
      pn.undo();
      expect(p().narration.line(ids[1])!.text, 'two', reason: 'typing in a line is one step');
      pn.redo();

      pn.moveNarrationLine(ids[2], -3);
      expect(p().narration.lines.first.id, ids[2]);
      pn.moveNarrationLine(ids[2], -1);
      expect(p().narration.lines.first.id, ids[2]);

      pn.deleteNarrationLines([ids[0], 999]);
      expect(p().narration.line(ids[0]), isNull);
      expectSoundIds(p());
      while (pn.undo()) {}
      expect(p(), before);
    });

    test('takes: the new one is chosen; choosing and deleting', () {
      final id = pn.addNarrationLines(['hello']).single;
      final a = pn.addNarrationTake(id, take('C:/a.wav'), tempo: 120)!;
      final b = pn.addNarrationTake(id, take('C:/b.wav'), tempo: 120)!;
      expect(p().narration.line(id)!.take!.id, b);
      pn.selectNarrationTake(id, a, tempo: 120);
      expect(p().narration.line(id)!.take!.id, a);
      pn.deleteNarrationTake(id, a, tempo: 120);
      expect(p().narration.line(id)!.takes.map((t) => t.id), [b]);
      expect(p().narration.line(id)!.take!.id, b);
      expect(pn.addNarrationTake(12345, take('C:/c.wav'), tempo: 120), isNull, reason: 'the line is gone');
      expectSoundIds(p());
    });

    test('inserting places clips on the narrator track in one undo step', () {
      final ids = pn.addNarrationLines(['one', 'two', 'no take']);
      pn.addNarrationTake(ids[0], take('C:/1.wav', text: 'one', seconds: 2), tempo: 120);
      pn.addNarrationTake(ids[1], take('C:/2.wav', text: 'two', seconds: 1), tempo: 120);
      pn.setNarrationSettings((s) => s.copyWith(gapSecs: 0.5));
      final before = p();
      final clips = pn.insertNarration(ids, from: 1920, tempo: 120);
      expect(clips, hasLength(2));
      final track = narratorTrack(p())!;
      final placed = [for (final id in clips) p().arrangement.clipById(id)!];
      // 120 BPM: 1 s = 2 beats = 1920 ticks.
      expect([for (final x in placed) (x.start, x.length)], [(1920, 3840), (1920 + 3840 + 960, 1920)]);
      expect(placed.every((x) => x.trackId == track.id && x.isAudio), isTrue);
      expect([for (final x in placed) x.name], ['one', 'two']);
      expect(placedClips(p(), p().narration.line(ids[0])!).single.id, clips[0]);
      expectSoundIds(p());

      expect(pn.insertNarration(ids, from: 0, tempo: 120), isEmpty, reason: 'already there');
      pn.undo();
      expect(p(), before);
    });

    test('a line never starts inside another narrator clip', () {
      final ids = pn.addNarrationLines(['one', 'two']);
      pn.addNarrationTake(ids[0], take('C:/1.wav', seconds: 2), tempo: 120);
      pn.addNarrationTake(ids[1], take('C:/2.wav', seconds: 2), tempo: 120);
      final a = pn.insertNarration([ids[0]], from: 0, tempo: 120).single;
      final b = pn.insertNarration([ids[1]], from: 960, tempo: 120).single;
      final first = p().arrangement.clipById(a)!;
      expect(p().arrangement.clipById(b)!.start, first.end + 960);
    });

    test('on the markers', () {
      pn.edit('markers', (x) {
        return x.copyWith(
          arrangement: x.arrangement.copyWith(
            markers: const [
              Marker(id: 900, tick: 3840, name: 'A'),
              Marker(id: 901, tick: 7680, name: 'B'),
            ],
          ),
          nextId: 902,
        );
      });
      final ids = pn.addNarrationLines(['one', 'two', 'three']);
      for (final id in ids) {
        pn.addNarrationTake(id, take('C:/$id.wav', seconds: 1), tempo: 120);
      }
      pn.setNarrationSettings((s) => s.copyWith(placement: NarrationPlacement.markers, gapSecs: 0));
      final clips = pn.insertNarration(ids, from: 100, tempo: 120);
      expect([for (final id in clips) p().arrangement.clipById(id)!.start], [3840, 7680, 7680 + 1920]);
    });

    test('a new or another take moves into the clip that is already placed', () {
      final id = pn.addNarrationLines(['hello']).single;
      final a = pn.addNarrationTake(id, take('C:/a.wav', seconds: 2), tempo: 120)!;
      final clip = pn.insertNarration([id], from: 960, tempo: 120).single;
      pn.edit('trim', (x) {
        final c = x.arrangement.clipById(clip)!;
        return x.copyWith(
          arrangement: x.arrangement.withClips([c.copyWith(sourceOffset: 0.5, gainDb: -3, fadeOut: 2400)]),
        );
      });
      pn.addNarrationTake(id, take('C:/b.wav', text: 'hello there', seconds: 1), tempo: 120);
      var x = p().arrangement.clipById(clip)!;
      expect(x.sampleId, 'file:C:/b.wav');
      expect(x.name, 'hello there');
      expect((x.start, x.length), (960, 1920), reason: 'same place, as long as the new take');
      expect(x.sourceOffset, 0);
      expect(x.gainDb, -3, reason: 'what the user set stays');
      expect(x.fadeOut, lessThanOrEqualTo(x.length));
      pn.selectNarrationTake(id, a, tempo: 120);
      x = p().arrangement.clipById(clip)!;
      expect((x.sampleId, x.length), ('file:C:/a.wav', 3840));
      pn.undo();
      expect(p().arrangement.clipById(clip)!.sampleId, 'file:C:/b.wav');
    });

    test('ducking on, amount, off and back are undoable', () {
      final before = p();
      expect(pn.setNarrationDucking(true, depthDb: 9), isTrue);
      expect(duckingOn(p()), isTrue);
      pn.setNarrationDuckDepth(12, mergeKey: 'd');
      pn.setNarrationDuckDepth(15, mergeKey: 'd');
      expect(duckDepthOf(p()), 15);
      pn.undo();
      expect(duckDepthOf(p()), 9);
      pn.setNarrationDucking(false, depthDb: 9);
      expect(duckingOn(p()), isFalse);
      while (pn.undo()) {}
      expect(p(), before);
    });

    test('without a free insert the user is told, not given half a setup', () {
      pn.edit(
        'fill',
        (x) => withInserts(x, {for (var i = 1; i < mixerInsertCount; i++) i: (y) => y.copyWith(pan: 0.5)}),
      );
      final id = pn.addNarrationLines(['hello']).single;
      pn.addNarrationTake(id, take('C:/a.wav'), tempo: 120);
      final before = p();
      expect(pn.insertNarration([id], from: 0, tempo: 120), isEmpty);
      expect(pn.setNarrationDucking(true, depthDb: 9), isFalse);
      expect(p(), before);
    });
  });
}

extension on ({Matcher channels, Matcher tracks, Matcher inserts}) {
  /// All three lists of a [DuckBypass] at once.
  Matcher get matches => isA<DuckBypass>()
      .having((b) => b.channels, 'channels', channels)
      .having((b) => b.tracks, 'tracks', tracks)
      .having((b) => b.inserts, 'inserts', inserts);
}
