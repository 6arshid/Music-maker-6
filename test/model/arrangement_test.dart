import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/settings/app_settings.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/model/arrange_tools.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

const bar = ppq * 4;

Clip patternClip(int start, {int length = bar, int pattern = 5, int track = 6, int id = 0, int offset = 0}) => Clip(
  id: id,
  trackId: track,
  kind: ClipKind.pattern,
  start: start,
  length: length,
  patternId: pattern,
  offset: offset,
);

Clip audioClip(int start, {int length = bar, int track = 6, int id = 0}) => Clip(
  id: id,
  trackId: track,
  kind: ClipKind.audio,
  start: start,
  length: length,
  sampleId: 'file:C:/a.wav',
  name: 'a',
);

void main() {
  group('clip timing mirrors the engine', () {
    test('modes', () {
      const c = Clip(id: 1, trackId: 6, kind: ClipKind.audio, start: 0, length: bar, pitch: 12, timeRatio: 2);
      expect(c.sourceRate(120), 1, reason: 'original speed ignores pitch and ratio for timing');
      expect(c.copyWith(mode: StretchMode.resample).sourceRate(120), closeTo(1.0, 1e-9), reason: '2 / 2');
      expect(c.copyWith(mode: StretchMode.stretch).sourceRate(120), closeTo(0.5, 1e-9));
    });

    test('tempo lock scales the ratio and clamps it', () {
      const c = Clip(id: 1, trackId: 6, kind: ClipKind.audio, start: 0, length: bar, sourceBpm: 120);
      expect(c.effectiveRatio(120), 1);
      expect(c.effectiveRatio(60), 2, reason: 'half the tempo: twice as long');
      expect(c.effectiveRatio(1000), minTimeRatio);
      expect(c.copyWith(timeRatio: 4).effectiveRatio(30), maxTimeRatio);
    });

    test('ticks and seconds convert both ways', () {
      const c = Clip(
        id: 1,
        trackId: 6,
        kind: ClipKind.audio,
        start: 0,
        length: bar,
        mode: StretchMode.stretch,
        timeRatio: 2,
      );
      // 120 BPM: one beat = 0.5 s timeline = 0.25 s of source at ratio 2.
      expect(c.sourceSeconds(ppq, 120), closeTo(0.25, 1e-9));
      expect(c.ticksFor(0.25, 120), closeTo(ppq, 1e-6));
    });
  });

  group('arrange tools', () {
    test('trimStart moves the left edge and keeps the content in place', () {
      final p = patternClip(bar, length: 2 * bar);
      final t = trimStart(p, bar + ppq, tempo: 120, patternLength: bar);
      expect((t.start, t.length, t.offset), (bar + ppq, 2 * bar - ppq, ppq));
      // Un-trimming past the pattern start wraps around the loop.
      final u = trimStart(p, bar - ppq, tempo: 120, patternLength: bar);
      expect((u.start, u.length, u.offset), (bar - ppq, 2 * bar + ppq, bar - ppq));
      // Never shorter than the minimum.
      expect(trimStart(p, 10 * bar, tempo: 120, patternLength: bar).length, minClipTicks);
    });

    test('trimStart on audio moves the source offset and stops at the file start', () {
      final a = audioClip(bar);
      final t = trimStart(a, bar + ppq, tempo: 120);
      expect(t.sourceOffset, closeTo(0.5, 1e-9), reason: 'one beat at 120 BPM');
      final back = trimStart(t, 0, tempo: 120);
      expect(back.start, bar, reason: 'the audio starts at the original start');
      expect(back.sourceOffset, closeTo(0, 1e-9));
    });

    test('setEnd and stretchTo', () {
      final a = audioClip(0).copyWith(fadeOut: ppq);
      expect(setEnd(a, 2 * bar).length, 2 * bar);
      expect(setEnd(a, 5).length, minClipTicks);
      expect(setEnd(a, 5).fadeOut, minClipTicks, reason: 'fades stay inside the clip');
      final s = stretchTo(a, 2 * bar);
      expect((s.length, s.timeRatio, s.mode), (2 * bar, 2.0, StretchMode.stretch));
      expect(s.fadeOut, 2 * ppq, reason: 'fades stretch along');
      final capped = stretchTo(a, 100 * bar);
      expect(capped.timeRatio, maxTimeRatio);
      expect(capped.length, 4 * bar);
      expect(stretchTo(patternClip(0), 3 * bar).length, 3 * bar, reason: 'patterns just resize');
    });

    test('splitClip cuts in two with matching content', () {
      final a = audioClip(0, length: 2 * bar).copyWith(fadeIn: ppq, fadeOut: ppq);
      final parts = splitClip(a, bar, newId: 99, tempo: 120)!;
      expect((parts.$1.start, parts.$1.length, parts.$1.fadeOut, parts.$1.fadeIn), (0, bar, 0, ppq));
      expect((parts.$2.id, parts.$2.start, parts.$2.length, parts.$2.fadeIn), (99, bar, bar, 0));
      expect(parts.$2.sourceOffset, closeTo(2.0, 1e-9), reason: 'one bar at 120 BPM');
      expect(splitClip(a, 10, newId: 99, tempo: 120), isNull);
      expect(splitClip(a, 3 * bar, newId: 99, tempo: 120), isNull);
      final p = splitClip(patternClip(0, length: 2 * bar), bar + ppq, newId: 7, tempo: 120, patternLength: bar)!;
      expect(p.$2.offset, ppq);
    });

    test('naturalAudioLength and duplicateAfter', () {
      final a = audioClip(0);
      expect(naturalAudioLength(a, 2, 120), 4 * ppq, reason: '2 s at 120 BPM = 4 beats');
      expect(naturalAudioLength(a.copyWith(sourceOffset: 1), 2, 120), 2 * ppq);
      final copies = duplicateAfter([patternClip(0, id: 1), patternClip(ppq, length: ppq, id: 2)], bar, 10);
      expect(copies.map((c) => (c.id, c.start)), [(10, bar), (11, bar + ppq)]);
    });
  });

  group('arrangement data', () {
    final arr = Arrangement(
      tracks: const [
        Track(id: 6, name: 'Drums', color: 2, insert: 3),
        Track(id: 7, name: 'Vox', mute: true, solo: true),
      ],
      clips: sortClips([
        audioClip(bar, track: 7, id: 21).copyWith(gainDb: -6, pitch: 3, mode: StretchMode.stretch, sourceBpm: 98),
        patternClip(0, id: 20, offset: ppq),
      ]),
      markers: const [Marker(id: 30, tick: bar, name: 'Verse')],
      loopStart: bar,
      loopEnd: 3 * bar,
    );

    test('JSON round trip', () {
      final back = Arrangement.fromJson((jsonDecode(jsonEncode(arr.toJson())) as Map).cast<String, Object?>());
      expect(back, arr);
      expect(Arrangement.fromJson(null), const Arrangement());
    });

    test('toSync uses track and pattern indexes and skips unknown ones', () {
      final patterns = [const Pattern(id: 4, name: 'A'), const Pattern(id: 5, name: 'B')];
      final orphan = arr.withClips([
        ...arr.clips,
        patternClip(0, id: 22, pattern: 99),
        patternClip(0, id: 23, track: 99),
      ]);
      final s = orphan.toSync(patterns);
      expect(s.tracks.map((t) => (t.mute, t.solo, t.insert)), [(false, false, 3), (true, true, 0)]);
      expect(s.patternClips.single.pattern, 1);
      expect(s.patternClips.single.offset, ppq);
      final a = s.audioClips.single;
      expect((a.id, a.track, a.start, a.gainDb, a.mode, a.sourceBpm), (21, 1, bar, -6.0, 2, 98.0));
      expect((s.loopStart, s.loopEnd), (bar, 3 * bar));
    });

    test('a project keeps its arrangement through JSON and sends it to the engine', () {
      final p = Project.initial();
      expect(p.arrangement.tracks, hasLength(Project.initialTracks));
      final withClips = p.copyWith(
        arrangement: p.arrangement.withClips([
          patternClip(0, pattern: p.pattern.id, track: p.arrangement.tracks[0].id),
        ]),
      );
      final back = Project.fromJson((jsonDecode(jsonEncode(withClips.toJson())) as Map).cast<String, Object?>());
      expect(back.arrangement, withClips.arrangement);
      expect(back.toSync().arrangement.patternClips, hasLength(1));
    });
  });

  group('project notifier', () {
    late ProviderContainer c;
    late ProjectNotifier pn;
    Project p() => c.read(projectProvider);
    Arrangement a() => p().arrangement;

    setUp(() async {
      final prefs = await testPrefs();
      c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          engineApiProvider.overrideWithValue(FakeEngineApi()),
        ],
      );
      pn = c.read(projectProvider.notifier);
    });
    tearDown(() => c.dispose());

    test('the new project has eight named tracks', () {
      expect(a().tracks.map((t) => t.name), [for (var i = 1; i <= 8; i++) 'Track $i']);
    });

    test('clips placed past the last track add tracks; undo removes them again', () {
      final ids = pn.addClips([patternClip(0, pattern: p().pattern.id)], [10]);
      expect(a().tracks, hasLength(11));
      expect(a().clipById(ids.single)!.trackId, a().tracks[10].id);
      pn.undo();
      expect(a().tracks, hasLength(8));
      expect(a().clips, isEmpty);
    });

    test('moves with one merge key are one undo step', () {
      final id = pn.addClips([patternClip(0, pattern: p().pattern.id)], [0]).single;
      final c0 = a().clipById(id)!;
      pn.updateClips(
        [c0.copyWith(start: bar)],
        rows: {id: 1},
        mergeKey: 'drag',
      );
      pn.updateClips(
        [c0.copyWith(start: 2 * bar)],
        rows: {id: 2},
        mergeKey: 'drag',
      );
      pn.seal();
      expect((a().clipById(id)!.start, a().clipById(id)!.trackId), (2 * bar, a().tracks[2].id));
      pn.undo();
      expect((a().clipById(id)!.start, a().clipById(id)!.trackId), (0, a().tracks[0].id));
    });

    test('split, mute, color, delete', () {
      final id = pn.addClips([patternClip(0, length: 2 * bar, pattern: p().pattern.id)], [0]).single;
      final made = pn.splitClips([id], bar, tempo: 120);
      expect(made, hasLength(1));
      expect(a().clips.map((c) => (c.start, c.length)), [(0, bar), (bar, bar)]);
      pn.setClipsMuted([id], true);
      pn.setClipsColor(made, 3);
      expect(a().clipById(id)!.muted, isTrue);
      expect(a().clipById(made.single)!.color, 3);
      pn.deleteClips([id, ...made]);
      expect(a().clips, isEmpty);
    });

    test('make unique copies the pattern for one clip', () {
      final pid = p().pattern.id;
      pn.toggleStep(1, 0);
      final ids = pn.addClips([patternClip(0, pattern: pid), patternClip(bar, pattern: pid)], [0, 0]);
      final copy = pn.makeUnique(ids.last)!;
      expect(p().patterns, hasLength(2));
      expect(p().patternById(copy)!.notesOf(1), p().patternById(pid)!.notesOf(1));
      expect(a().clipById(ids.first)!.patternId, pid);
      expect(a().clipById(ids.last)!.patternId, copy);
    });

    test('deleting a pattern or a track removes its clips', () {
      pn.addPattern();
      final second = p().pattern.id;
      pn.addClips([patternClip(0, pattern: second), patternClip(0, pattern: p().patterns.first.id)], [0, 1]);
      pn.deletePattern();
      expect(a().clips.map((c) => c.patternId), [p().patterns.first.id]);
      pn.deleteTracks([a().tracks[1].id]);
      expect(a().clips, isEmpty);
      expect(a().tracks, hasLength(7));
    });

    test('tracks: add after, rename, color, insert, mute, exclusive solo, move', () {
      final first = a().tracks.first.id;
      final added = pn.addTrack(after: first);
      expect(a().tracks[1].id, added);
      pn.renameTrack(added, '  Bass ');
      pn.setTrackColor(added, 4);
      pn.setTrackInsert(added, 40);
      expect((a().tracks[1].name, a().tracks[1].color, a().tracks[1].insert), ('Bass', 4, 32));
      pn.toggleTrackMute(added);
      expect(a().tracks[1].mute, isTrue);
      pn.toggleTrackSolo(first);
      pn.toggleTrackSolo(added);
      expect(a().tracks.where((t) => t.solo).map((t) => t.id), [added]);
      pn.toggleTrackSolo(added);
      expect(a().anySolo, isFalse);
      pn.moveTrack(added, -1);
      expect(a().tracks.first.id, added);
    });

    test('markers and the loop range', () {
      final m = pn.addMarker(bar);
      expect(a().markers.single.name, 'Marker 1');
      pn.renameMarker(m, 'Chorus');
      pn.moveMarker(m, -5);
      expect((a().markers.single.name, a().markers.single.tick), ('Chorus', 0));
      pn.deleteMarker(m);
      expect(a().markers, isEmpty);
      pn.setLoopRange(bar, 3 * bar);
      expect((a().loopStart, a().loopEnd, a().hasLoopRange), (bar, 3 * bar, true));
      pn.setLoopRange(2 * bar, bar);
      expect(a().hasLoopRange, isFalse, reason: 'an empty range loops the whole song');
    });

    test('audio clip settings change through setClip', () {
      final id = pn.addClips([audioClip(0)], [0]).single;
      pn.setClip(id, (c) => c.copyWith(gainDb: -3), mergeKey: 'k');
      pn.setClip(id, (c) => c.copyWith(gainDb: -9), mergeKey: 'k');
      pn.seal();
      expect(a().clipById(id)!.gainDb, -9);
      pn.undo();
      expect(a().clipById(id)!.gainDb, 0);
    });

    test('a long arrangement stays sorted and fast to edit', () {
      final clips = [for (var i = 0; i < 2000; i++) patternClip((i * 7919) % 400 * bar, pattern: p().pattern.id)];
      final rows = [for (var i = 0; i < 2000; i++) i % 150];
      final sw = Stopwatch()..start();
      pn.addClips(clips, rows);
      expect(sw.elapsedMilliseconds, lessThan(2000));
      final starts = a().clips.map((c) => c.start).toList();
      for (var i = 1; i < starts.length; i++) {
        expect(starts[i] >= starts[i - 1], isTrue);
      }
      expect(a().tracks, hasLength(150));
      expect(a().end, starts.reduce(math.max) + bar);
    });
  });
}
