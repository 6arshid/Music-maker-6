// Measures how fluently the app draws a project that is far too large
// (see stress_project.dart): it opens it in the real app with the real
// engine, plays, scrolls, zooms and edits, and writes the frame times of
// every scene to a file.
//
//   flutter build windows --release -t tool/perf/main.dart
//   $env:MM6_PERF_OUT = 'C:\temp\perf.txt'
//   build\windows\x64\runner\Release\edner_records_6.exe
//
// The app closes by itself. Build it again without -t afterwards: both
// builds share the output folder. Settings, projects and recordings of the
// user are not touched, and the master is muted.

// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/audio_device.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll_state.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/project/project_lifecycle.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stress_project.dart';

late final IOSink _out;

void _log(String s) => _out.writeln(s);

String _ms(num us) => (us / 1000).toStringAsFixed(1).padLeft(6);

String _line(List<int> us) {
  if (us.isEmpty) return '     -';
  us.sort();
  return '${_ms(us.reduce((a, b) => a + b) / us.length)} ${_ms(us[us.length ~/ 2])} '
      '${_ms(us[(us.length * 0.95).floor()])} ${_ms(us.last)}';
}

final _timings = <FrameTiming>[];

/// Runs [each] in every frame for [d] (or just waits) and writes down what
/// the frames took.
Future<void> _scene(
  ProviderContainer c,
  String name, {
  Duration d = const Duration(seconds: 3),
  void Function(int i)? each,
}) async {
  // The frames of the change of scene do not count.
  await Future<void>.delayed(const Duration(milliseconds: 600));
  _timings.clear();
  final from = Timeline.now;
  final watch = Stopwatch()..start();
  if (each == null) {
    await Future<void>.delayed(d);
  } else {
    final done = Completer<void>();
    var i = 0;
    late final Ticker ticker;
    ticker = Ticker((_) {
      if (watch.elapsed < d) {
        each(i++);
      } else if (!done.isCompleted) {
        ticker.stop();
        done.complete();
      }
    });
    unawaited(ticker.start());
    await done.future;
    ticker.dispose();
  }
  final to = Timeline.now;
  // Timings arrive in batches, up to a second late.
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  final frames = _timings.where((t) {
    final at = t.timestampInMicroseconds(FramePhase.vsyncStart);
    return at >= from && at <= to;
  }).toList();
  final build = [for (final t in frames) t.buildDuration.inMicroseconds];
  final raster = [for (final t in frames) t.rasterDuration.inMicroseconds];
  final slow = frames.where((t) => math.max(t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds) > 16667);
  final load = c.read(telemetryProvider).value?.cpuLoad ?? 0;
  _log(
    '${name.padRight(34)} ${(frames.length * 1e6 / (to - from)).toStringAsFixed(0).padLeft(4)} '
    '${slow.length.toString().padLeft(5)} | ${_line(build)} | ${_line(raster)} | '
    '${(load * 100).toStringAsFixed(0).padLeft(4)}% ${(ProcessInfo.currentRss / 1048576).toStringAsFixed(0).padLeft(5)} MB',
  );
}

Future<void> main() async {
  final path = Platform.environment['MM6_PERF_OUT'];
  _out = path == null ? stdout : File(path).openWrite();
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({'settings.language': 'en', 'settings.theme': 'dark'});
  final prefs = await SharedPreferences.getInstance();
  final engine = await RustEngineApi.load();
  final tmp = Directory.systemTemp.createTempSync('mm6_perf');
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      engineApiProvider.overrideWithValue(engine),
      startupTasksProvider.overrideWithValue(false),
      appDirsProvider.overrideWithValue(
        AppDirs(support: '${tmp.path}/s', cache: '${tmp.path}/c', documents: '${tmp.path}/d'),
      ),
    ],
  );
  await c.read(audioDeviceProvider.notifier).startSaved();
  SchedulerBinding.instance.addTimingsCallback(_timings.addAll);
  runApp(UncontrolledProviderScope(container: c, child: const Mm6App()));
  await Future<void>.delayed(const Duration(seconds: 2));

  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final pn = c.read(projectProvider.notifier);
  final ts = c.read(transportProvider.notifier);
  final ws = c.read(workspaceProvider.notifier);
  final pl = c.read(playlistProvider.notifier);
  final pr = c.read(pianoRollProvider.notifier);
  final sub = c.listen(telemetryProvider, (_, _) {});
  Project project() => c.read(projectProvider);

  final Size(width: w, height: h) = view.physicalSize;
  _log(
    'window ${w.round()} x ${h.round()} at ${view.devicePixelRatio}, '
    'display ${view.display.refreshRate.round()} Hz',
  );
  final load = Stopwatch()..start();
  pn
    ..replace(stressProject())
    ..setInsertVolume(0, 0); // Someone may be sitting in front of this computer.
  final replaced = load.elapsedMilliseconds;
  await WidgetsBinding.instance.endOfFrame;
  final p = project();
  _log(
    '${p.channels.length} channels, ${p.pattern.notes.values.fold(0, (n, x) => n + x.length)} notes in a pattern, '
    '${p.arrangement.tracks.length} tracks, ${p.arrangement.clips.length} clips; '
    'opened in $replaced ms, drawn after ${load.elapsedMilliseconds} ms',
  );

  // What an edit costs before anything is drawn: the engine gets the whole
  // project (see EngineSync).
  Future<void> send(String name, Project p) async {
    final watch = Stopwatch()..start();
    final sync = p.toSync();
    final made = watch.elapsedMicroseconds;
    final arrives = engine.syncProject(sync);
    final sent = watch.elapsedMicroseconds;
    await arrives;
    final all = watch.elapsedMicroseconds;
    _log('$name: described in ${_ms(made)} ms, sent in ${_ms(sent - made)} ms, taken over after ${_ms(all)} ms');
  }

  for (var i = 0; i < 3; i++) {
    final notes = [for (final n in p.pattern.notesOf(p.channels[stressLead].id)) n.copyWith(start: n.start + i)];
    final edited = p.updatePattern((x) => x.withNotes(p.channels[stressLead].id, notes));
    await send('an edit of ${notes.length} notes', edited);
    await send('an edit of something else', edited);
  }
  await send('back to the project as it was', p);

  _log(
    '${''.padRight(34)}  fps  slow |  build: avg, median, 95 %, max |  raster: avg, median, 95 %, max | engine memory',
  );

  Future<void> scene(String name, {Duration d = const Duration(seconds: 3), void Function(int)? each}) =>
      _scene(c, name, d: d, each: each);

  await scene('all panels, at rest');
  ts
    ..setSongMode(true)
    ..togglePlay();
  await scene('all panels, song plays');

  // Playlist.
  ws.toggleMaximize(PanelId.playlist);
  await scene('playlist, song plays');
  pl.set((v) => v.copyWith(follow: false));
  await scene('playlist, scroll sideways', each: (i) => pl.scrollTo(i * 14.0, c.read(playlistProvider).scrollY));
  await scene('playlist, scroll down', each: (i) => pl.scrollTo(0, i * 12.0 % 4000));
  pl.fit(p.arrangement.end, p.arrangement.tracks.length);
  await scene('playlist, everything in view');
  await scene('playlist, zoom', each: (i) => pl.zoomX(i % 120 < 60 ? 1.05 : 1 / 1.05, 400));
  pl
    ..set((v) => v.copyWith(pxPerTick: 0.02, trackHeight: 44))
    ..scrollTo(0, 0);
  final moved = p.arrangement.clips.take(60).toList();
  await scene(
    'playlist, drag 60 clips',
    each: (i) => pn.updateClips([for (final x in moved) x.copyWith(start: x.start + i * 240)], mergeKey: 'perf'),
  );
  pn.undo();
  ts.stop();

  // Piano roll with the dense channel.
  ws.toggleMaximize(PanelId.playlist);
  final lead = p.channels[stressLead].id;
  c.read(rackViewProvider.notifier).select(lead);
  ws
    ..show(PanelId.pianoRoll)
    ..toggleMaximize(PanelId.pianoRoll);
  ts.setSongMode(false);
  await scene('piano roll, at rest');
  ts.togglePlay();
  await scene('piano roll, pattern plays');
  final size = pr.viewport;
  await scene('piano roll, scroll', each: (i) => pr.scrollTo(i * 14.0, 500 + i % 100, size.width, size.height));
  pr.fit(p.pattern.lengthTicks, low: 30, high: 90);
  await scene('piano roll, everything in view');
  await scene('piano roll, zoom', each: (i) => pr.zoomX(i % 120 < 60 ? 1.04 : 1 / 1.04, 400));
  pr
    ..set((v) => v.copyWith(pxPerTick: 0.12, keyHeight: 14))
    ..scrollTo(0, 600, size.width, size.height);
  final notes = p.pattern.notesOf(lead);
  final group = notes.take(400).toList();
  final rest = notes.skip(400).toList();
  await scene(
    'piano roll, drag 400 notes',
    each: (i) {
      final next = [for (final n in group) n.copyWith(start: n.start + i * 60)];
      pn.setNotes(lead, [...next, ...rest], mergeKey: 'perf');
      pr.select(next);
    },
  );
  pn.undo();
  ws.toggleMaximize(PanelId.pianoRoll);

  // Channel rack and mixer.
  ws.toggleMaximize(PanelId.channelRack);
  await scene('rack, pattern plays');
  final rack = c.read(rackViewProvider.notifier).scroller;
  await scene('rack, scroll', each: (i) => rack?.jumpTo(i * 9.0 % math.max(1, rack.position.maxScrollExtent)));
  await scene(
    'rack, paint steps',
    each: (i) => pn.setStep(p.channels[i ~/ 16 % 8].id, i % 64, i % 2 == 0, mergeKey: 'perf'),
  );
  pn.undo();
  ws
    ..toggleMaximize(PanelId.channelRack)
    ..toggleMaximize(PanelId.mixer);
  await scene('mixer, pattern plays');
  await scene('mixer, move a fader', each: (i) => pn.setInsertVolume(3, (i % 100) / 100));
  ts.stop();

  sub.close();
  _log('end');
  await _out.flush();
  if (path != null) await _out.close();
  try {
    tmp.deleteSync(recursive: true);
  } on FileSystemException {
    // Still in use: the system cleans its temporary folder.
  }
  exit(0);
}
