import 'dart:io';

import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/song_settings.dart';

/// The native engine a build left behind, for tests that have to hear
/// something. `MM6_ENGINE` can name another one.
String? builtEngine() {
  final places = [
    Platform.environment['MM6_ENGINE'],
    'build/windows/x64/runner/Release/mm6_engine.dll',
    'build/windows/x64/runner/Debug/mm6_engine.dll',
    'build/linux/x64/release/bundle/lib/libmm6_engine.so',
  ];
  for (final x in places) {
    if (x != null && File(x).existsSync()) return File(x).absolute.path;
  }
  return null;
}

/// Loads the engine at [path] into this test. No audio device is opened.
Future<EngineApi> loadRealEngine(String path) async {
  final engine = await RustEngineApi.load(library: path);
  if (engine.info == null) throw StateError('$path did not load: ${engine.loadError}');
  return engine;
}

/// Renders the song of [project] to [pathWithoutExtension].wav and waits
/// for the report.
Future<ExportStatus> renderSong(
  EngineApi engine,
  Project project,
  SongSettings song,
  String pathWithoutExtension, {
  ExportFormat format = ExportFormat.wav24,
}) async {
  engine
    ..setTempo(song.tempo)
    ..setSignature(song.beatsPerBar, song.beatUnit);
  final missing = await engine.syncProject(project.toSync());
  if (missing.isNotEmpty) throw StateError('missing samples: $missing');
  engine
    ..syncMixer(project.mixer.toSync())
    ..exportStart(
      ExportJob(
        sampleRate: 44100,
        songMode: true,
        startTicks: 0,
        endTicks: 0,
        loops: 1,
        tail: true,
        normalize: false,
        formats: [format],
        mp3Kbps: 320,
        mixPath: pathWithoutExtension,
        stems: const [],
        title: '',
      ),
    );
  while (true) {
    final s = engine.exportStatus();
    switch (s.phase) {
      case ExportPhase.done:
        return s;
      case ExportPhase.failed || ExportPhase.cancelled:
        throw StateError('export ${s.phase.name}: ${s.error}');
      default:
        await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}
