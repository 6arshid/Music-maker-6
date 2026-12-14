import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/engine/engine_sync.dart';
import 'package:music_maker_6/features/piano_roll/note_tools.dart';
import 'package:music_maker_6/features/playlist/audio_clip_dialog.dart';
import 'package:music_maker_6/features/playlist/playlist.dart';
import 'package:music_maker_6/features/playlist/playlist_painters.dart';
import 'package:music_maker_6/features/playlist/playlist_state.dart';
import 'package:music_maker_6/features/playlist/waveform_cache.dart';
import 'package:music_maker_6/features/transport/transport_state.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/project_notifier.dart';
import 'package:music_maker_6/services/file_dialogs.dart';

import '../helpers/test_app.dart';

const bar = ppq * 4;

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  Future<void> pumpPlaylist(
    WidgetTester tester, {
    String lang = 'en',
    String theme = 'dark',
    Size size = const Size(1400, 800),
    String? pickedFile,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = FakeEngineApi();
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, theme: theme),
        engine: engine,
        home: const Material(type: MaterialType.transparency, child: Playlist()),
        extraOverrides: [audioFilePickerProvider.overrideWithValue(({String? title}) async => pickedFile)],
      ),
    );
    await settleSvgs(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(Playlist)));
    // The shell keeps these alive in the app.
    c.read(engineSyncProvider);
    c.read(transportProvider);
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Arrangement arr() => c.read(projectProvider).arrangement;
  int rowOf(Clip clip) => arr().indexOfTrack(clip.trackId);
  int patternId() => c.read(projectProvider).pattern.id;

  Finder grid() => find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PlaylistClipsPainter);
  Finder ruler() => find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PlaylistRulerPainter);

  /// Screen point of [tick] in [row]; [dy] is the height fraction in the
  /// row (below the clip name strip by default).
  Offset at(WidgetTester tester, num tick, int row, {double dy = 0.6}) {
    final g = PlaylistGeometry(c.read(playlistProvider));
    return tester.getTopLeft(grid()) + Offset(g.x(tick), g.y(row) + g.v.trackHeight * dy);
  }

  Offset rulerAt(WidgetTester tester, num tick) {
    final g = PlaylistGeometry(c.read(playlistProvider));
    return tester.getTopLeft(ruler()) + Offset(g.x(tick), 8);
  }

  Clip pattern(int start, {int length = bar}) =>
      Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: start, length: length, patternId: patternId());

  Clip audio(int start, {int length = bar, String sample = 'builtin:crash'}) =>
      Clip(id: 0, trackId: 0, kind: ClipKind.audio, start: start, length: length, sampleId: sample, name: 'Crash');

  Future<void> drag(WidgetTester tester, Offset from, Offset to, {int steps = 4}) async {
    final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= steps; i++) {
      await g.moveTo(Offset.lerp(from, to, i / steps)!);
      await tester.pump();
    }
    await g.up();
    await tester.pump();
  }

  testWidgets('a click places the current pattern on the bar grid and switches to song mode', (tester) async {
    await pumpPlaylist(tester);
    expect(c.read(transportProvider).songMode, isFalse);
    await tester.tapAt(at(tester, 2 * bar + ppq, 1));
    await tester.pump();
    final clip = arr().clips.single;
    expect((clip.start, clip.length, rowOf(clip), clip.patternId), (2 * bar, bar, 1, patternId()));
    expect(c.read(transportProvider).songMode, isTrue);
    expect(engine.calls, contains('songMode:true'));
    expect(c.read(playlistProvider).selection, {clip.id});
    expect(engine.lastSync!.arrangement.patternClips.single.start, 2 * bar);
    pn().undo();
    expect(arr().clips, isEmpty);
  });

  testWidgets('dragging moves clips by the grid and across tracks; Shift-drag copies', (tester) async {
    await pumpPlaylist(tester);
    pn().addClips([pattern(0)], [0]);
    await tester.pump();
    await drag(tester, at(tester, ppq, 0), at(tester, ppq + 2.2 * bar, 2));
    final moved = arr().clips.single;
    expect((moved.start, rowOf(moved)), (2 * bar, 2));
    pn().undo();
    expect((arr().clips.single.start, rowOf(arr().clips.single)), (0, 0), reason: 'one undo step');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await drag(tester, at(tester, 2 * ppq, 0), at(tester, 2 * ppq + bar, 0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(arr().clips.map((x) => x.start), [0, bar]);
    expect(c.read(playlistProvider).selection, {arr().clips.last.id}, reason: 'the copy is selected');
    pn().undo();
    expect(arr().clips, hasLength(1));
  });

  testWidgets('dragging below the last track adds tracks', (tester) async {
    await pumpPlaylist(tester);
    pn().addClips([pattern(0)], [6]);
    await tester.pump();
    await drag(tester, at(tester, ppq, 6), at(tester, ppq, 9));
    expect(arr().tracks, hasLength(10));
    expect(rowOf(arr().clips.single), 9);
  });

  testWidgets('edges resize and trim; Alt on the right edge stretches audio', (tester) async {
    await pumpPlaylist(tester);
    pn().addClips([pattern(0), audio(0)], [0, 1]);
    await tester.pump();
    final px = c.read(playlistProvider).pxPerTick;
    final right = at(tester, bar, 0) - const Offset(3, 0);
    await drag(tester, right, right + Offset(bar * px, 0));
    expect(arr().clips.firstWhere((x) => x.isPattern).length, 2 * bar);

    c.read(playlistProvider.notifier).set((v) => v.copyWith(snap: SnapMode.beat));
    await tester.pump();
    final left = at(tester, 0, 0) + const Offset(3, 0);
    await drag(tester, left, left + Offset(ppq * px, 0));
    final trimmed = arr().clips.firstWhere((x) => x.isPattern);
    expect((trimmed.start, trimmed.length, trimmed.offset), (ppq, 2 * bar - ppq, ppq));

    c.read(playlistProvider.notifier).set((v) => v.copyWith(snap: SnapMode.bar));
    await tester.pump();
    final audioEdge = at(tester, bar, 1) - const Offset(3, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
    await drag(tester, audioEdge, audioEdge + Offset(bar * px, 0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
    final stretched = arr().clips.firstWhere((x) => x.isAudio);
    expect((stretched.length, stretched.timeRatio, stretched.mode), (2 * bar, 2.0, StretchMode.stretch));
  });

  testWidgets('fade handles set audio fades', (tester) async {
    await pumpPlaylist(tester);
    pn().addClips([audio(0, length: 2 * bar)], [0]);
    await tester.pump();
    final handle = at(tester, 0, 0, dy: 0) + const Offset(3, 17);
    final px = c.read(playlistProvider).pxPerTick;
    await drag(tester, handle, handle + Offset(ppq * px - 3, 0));
    expect(arr().clips.single.fadeIn, closeTo(ppq, 60));
    final out = at(tester, 2 * bar, 0, dy: 0) + const Offset(-3, 17);
    await drag(tester, out, out - Offset(2 * ppq * px - 3, 0));
    expect(arr().clips.single.fadeOut, closeTo(2 * ppq, 60));
    expect(arr().clips.single.start, 0, reason: 'fade drags do not move the clip');
  });

  testWidgets('paint repeats the pattern along a drag; select draws a marquee', (tester) async {
    await pumpPlaylist(tester);
    c.read(playlistProvider.notifier).set((v) => v.copyWith(tool: PlaylistTool.paint));
    await tester.pump();
    await drag(tester, at(tester, 10, 3), at(tester, 3 * bar + ppq, 3), steps: 2);
    expect(arr().clips.map((x) => x.start), [0, bar, 2 * bar, 3 * bar]);
    pn().undo();
    expect(arr().clips, isEmpty, reason: 'one paint stroke is one undo step');
    pn().redo();

    c.read(playlistProvider.notifier)
      ..clearSelection()
      ..set((v) => v.copyWith(tool: PlaylistTool.select));
    await tester.pump();
    await drag(tester, at(tester, bar + ppq, 2, dy: 0.1), at(tester, 2 * bar + ppq, 4));
    expect(c.read(playlistProvider).selection, {arr().clips[1].id, arr().clips[2].id});
  });

  testWidgets('slice cuts, erase deletes, keys duplicate, select all and delete', (tester) async {
    await pumpPlaylist(tester);
    pn().addClips([pattern(0, length: 2 * bar)], [0]);
    await tester.pump();
    final vn = c.read(playlistProvider.notifier);
    vn.set((v) => v.copyWith(tool: PlaylistTool.slice));
    await tester.pump();
    await tester.tapAt(at(tester, bar + 200, 0));
    await tester.pump();
    expect(arr().clips.map((x) => (x.start, x.length)), [(0, bar), (bar, bar)]);

    vn.set((v) => v.copyWith(tool: PlaylistTool.erase));
    await tester.pump();
    await tester.tapAt(at(tester, bar + ppq, 0));
    await tester.pump();
    expect(arr().clips.map((x) => x.start), [0]);

    vn.set((v) => v.copyWith(tool: PlaylistTool.draw));
    await tester.pump();
    await tester.tapAt(at(tester, ppq, 0));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(arr().clips.map((x) => x.start), [0, bar]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(rowOf(arr().clips.last), 1, reason: 'the duplicate moved down a track');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(arr().clips, isEmpty);
  });

  testWidgets('the clip menu mutes, colors and makes a pattern unique', (tester) async {
    await pumpPlaylist(tester);
    pn().addClips([pattern(0), pattern(bar)], [0, 0]);
    await tester.pump();
    await tester.tapAt(at(tester, ppq, 0), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mute'));
    await tester.pumpAndSettle();
    expect(arr().clips.first.muted, isTrue);
    expect(arr().clips.last.muted, isFalse);

    await tester.tapAt(at(tester, bar + ppq, 0), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make unique'));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).patterns, hasLength(2));
    expect(arr().clips.last.patternId, isNot(arr().clips.first.patternId));
  });

  testWidgets('double-clicking a pattern clip opens its pattern', (tester) async {
    await pumpPlaylist(tester);
    pn().addPattern();
    final second = patternId();
    pn().selectPattern(0);
    pn().addClips([pattern(0).copyWith(patternId: second)], [0]);
    await tester.pump();
    await tester.tapAt(at(tester, ppq, 0));
    await tester.tapAt(at(tester, ppq, 0));
    await tester.pump();
    expect(c.read(projectProvider).pattern.id, second);
  });

  testWidgets('the ruler locates in song mode, drags a loop range and adds markers', (tester) async {
    await pumpPlaylist(tester);
    engine.calls.clear();
    await tester.tapAt(rulerAt(tester, 2 * bar + ppq + 100));
    await tester.pump();
    expect(engine.calls, containsAllInOrder(['songMode:true', 'position:${(2 * bar + ppq).toDouble()}']));

    await drag(tester, rulerAt(tester, bar + 200), rulerAt(tester, 2 * bar + ppq));
    expect((arr().loopStart, arr().loopEnd), (bar, 3 * bar));
    pn().undo();
    expect(arr().hasLoopRange, isFalse, reason: 'one drag, one undo step');

    final markerRow = tester.getTopLeft(ruler()) + Offset(0, tester.getSize(ruler()).height - 5);
    final g = PlaylistGeometry(c.read(playlistProvider));
    await tester.tapAt(Offset(markerRow.dx + g.x(bar), markerRow.dy), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add marker here'));
    await tester.pumpAndSettle();
    expect(arr().markers.single.tick, bar);
    // Dragging the flag moves the marker.
    final flag = Offset(markerRow.dx + g.x(bar) + 10, markerRow.dy);
    await drag(tester, flag, flag + Offset(bar * g.v.pxPerTick, 0));
    expect(arr().markers.single.tick, 2 * bar);
  });

  testWidgets('track headers mute, solo, rename and add tracks', (tester) async {
    await pumpPlaylist(tester);
    await tester.tap(find.text('M').first);
    await tester.pump();
    expect(arr().tracks.first.mute, isTrue);
    await tester.tap(find.text('S').at(1));
    await tester.pump();
    expect(arr().tracks[1].solo, isTrue);
    expect(engine.lastSync!.arrangement.tracks[1].solo, isTrue);

    await tester.tap(find.text('Track 3'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Track 3'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Bass');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(arr().tracks[2].name, 'Bass');

    await tester.tap(find.text('Track').last);
    await tester.pump();
    expect(arr().tracks, hasLength(9));
  });

  testWidgets('an imported audio file is placed at its natural length and edited in its dialog', (tester) async {
    await pumpPlaylist(tester, pickedFile: 'C:/loops/beat.wav');
    await tester.tap(find.text('Pattern 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import audio file…'));
    await tester.pumpAndSettle();
    expect(c.read(playlistProvider).audioSource, 'file:C:/loops/beat.wav');
    expect(find.text('beat'), findsOneWidget, reason: 'the toolbar shows the source');

    await tester.tapAt(at(tester, bar, 0));
    await tester.pump();
    final clip = arr().clips.single;
    expect(clip.isAudio, isTrue);
    expect(clip.length, (130 / 60 * ppq).round(), reason: 'one second at 130 BPM');
    expect(clip.name, 'beat');

    await tester.tapAt(at(tester, bar, 0) + const Offset(20, 0));
    await tester.tapAt(at(tester, bar, 0) + const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(find.byType(AudioClipDialog), findsOneWidget);
    await tester.tap(find.text('Varispeed'));
    await tester.pump();
    expect(arr().clips.single.mode, StretchMode.resample);
    await tester.tap(find.text('Follow tempo'));
    await tester.pump();
    expect(arr().clips.single.sourceBpm, 130);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    final reset = arr().clips.single;
    expect((reset.mode, reset.sourceBpm, reset.gainDb), (StretchMode.off, 0.0, 0.0));
  });

  testWidgets('the view follows the play position in song mode', (tester) async {
    await pumpPlaylist(tester);
    c.read(transportProvider.notifier).setSongMode(true);
    await tester.pump();
    engine.telemetryController.add(
      TelemetryFrame(
        positionTicks: 200.0 * bar,
        playing: true,
        countIn: false,
        cpuLoad: 0,
        voices: 0,
        meters: Float32List(0),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final v = c.read(playlistProvider);
    final x = PlaylistGeometry(v).x(200 * bar);
    expect(x, inInclusiveRange(0, tester.getSize(grid()).width * 0.2));
  });

  testWidgets('the waveform cache asks for the level that fits the zoom, once', (tester) async {
    await pumpPlaylist(tester);
    final cache = c.read(waveformCacheProvider);
    expect(cache.levelFor(10), 0);
    expect(cache.levelFor(600), 2);
    expect(cache.levelFor(1e9), FakeEngineApi.peakLevels.length - 1);
    expect(cache.peaks('builtin:crash', 600), isNull);
    await tester.pump();
    expect(cache.peaks('builtin:crash', 600)!.$1, 2);
    // Until the finer level arrives, the loaded one stands in.
    expect(cache.peaks('builtin:crash', 40)!.$1, 2);
    await tester.pump();
    expect(cache.peaks('builtin:crash', 40)!.$1, 0);
    expect(engine.calls.where((x) => x.startsWith('peaks:builtin:crash:2')), hasLength(1));
  });

  testWidgets('150 tracks with 3000 clips paint and scroll', (tester) async {
    await pumpPlaylist(tester);
    final pid = patternId();
    pn().toggleStep(1, 0);
    pn().toggleStep(2, 4);
    pn().addClips(
      [
        for (var i = 0; i < 3000; i++)
          i.isEven
              ? Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: (i ~/ 150) * bar, length: bar, patternId: pid)
              : audio((i ~/ 150) * bar),
      ],
      [for (var i = 0; i < 3000; i++) i % 150],
    );
    await tester.pump();
    final sw = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(position: tester.getCenter(grid()), scrollDelta: const Offset(0, 600)),
      );
      await tester.pump();
    }
    expect(sw.elapsedMilliseconds, lessThan(10000));
    final v = c.read(playlistProvider);
    final maxY = (150 + PlaylistView.spareRows) * v.trackHeight - tester.getSize(grid()).height;
    expect(v.scrollY, closeTo(maxY, 1), reason: 'scrolling stops at the last track');
    expect(tester.takeException(), isNull);
  });

  Future<void> sampleSong(WidgetTester tester) async {
    engine.loadedSeconds = 7.4;
    await engine.loadSample('C:/loops/Pad.wav');
    final p = pn();
    final pid = patternId();
    for (final s in [0, 4, 8, 12]) {
      p.toggleStep(1, s);
    }
    for (final s in [4, 12]) {
      p.toggleStep(2, s);
    }
    for (var s = 0; s < 16; s += 2) {
      p.toggleStep(3, s);
    }
    p.addPattern();
    final bass = patternId();
    final ch = p.addInstrumentChannel(Instrument.trio(), 'Bass');
    p.setNotes(ch, [
      for (var i = 0; i < 8; i++) Note(start: i * ppq ~/ 2, length: ppq ~/ 2, key: [36, 36, 43, 41, 36, 48, 46, 43][i]),
    ]);
    final tracks = arr().tracks;
    p.addClips(
      [
        for (var b = 0; b < 8; b++) pattern(b * bar).copyWith(patternId: pid),
        for (var b = 2; b < 8; b += 2) pattern(b * bar, length: 2 * bar).copyWith(patternId: bass),
        audio(
          4 * bar,
          length: 4 * bar,
          sample: 'file:C:/loops/Pad.wav',
        ).copyWith(name: 'Pad', fadeIn: ppq, fadeOut: 2 * ppq, gainDb: -2),
        pattern(9 * bar).copyWith(patternId: pid, muted: true),
      ],
      [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 2, 3],
    );
    p.renameTrack(tracks[0].id, 'Drums');
    p.renameTrack(tracks[1].id, 'Bass');
    p.renameTrack(tracks[2].id, 'Pad');
    p.toggleTrackMute(tracks[3].id);
    p.addMarker(0, name: 'Intro');
    p.addMarker(4 * bar, name: 'Drop');
    p.setLoopRange(4 * bar, 8 * bar);
    c.read(playlistProvider.notifier).select([arr().clips.firstWhere((x) => x.isAudio).id]);
    await tester.pump();
    await tester.pump();
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    testWidgets('a song lays out · $theme · $lang', (tester) async {
      await pumpPlaylist(tester, lang: lang, theme: theme, size: const Size(1200, 520));
      await sampleSong(tester);
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(Playlist), matchesGoldenFile('../../docs/design/playlist_${theme}_$lang.png'));
    });
  }
}
