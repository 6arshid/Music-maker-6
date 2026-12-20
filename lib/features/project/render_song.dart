import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../core/fs.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../model/project_notifier.dart';
import '../../src/rust/api/export.dart' as xport;
import '../transport/transport_state.dart';
import 'export_options.dart';

/// Reads a provider: `ref.read` of a widget or of a provider.
typedef Read = T Function<T>(ProviderListenable<T> provider);

/// Asked now and then while a render runs; true stops it.
typedef StopAsked = bool Function();

class RenderException implements Exception {
  RenderException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Renders the open song as the engine has it into `<base>.wav` (32-bit
/// float unless [formats] say otherwise), and the stems of [stemInserts] into `<base> - <insert>.wav`.
/// Waits until the engine has the latest changes, and until the render is
/// done. Throws [RenderException].
Future<xport.ExportStatus> renderSong(
  Read read, {
  required String base,
  ExportRange range = ExportRange.song,
  List<int> stemInserts = const [],
  int sampleRate = 44100,
  bool tail = true,
  bool normalize = false,
  List<xport.ExportFormat> formats = const [xport.ExportFormat.wav32F],
  void Function(double progress)? onProgress,
  StopAsked? stop,
}) async {
  final engine = read(engineApiProvider);
  if (engine.info == null) throw RenderException('engine');
  final transport = read(transportProvider.notifier);
  if (read(transportProvider).playing) transport.stop();
  final sync = read(engineSyncProvider);
  for (var i = 0; i < 300 && !sync.settled; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  // Another export may be running (the export dialog).
  for (var i = 0; i < 600; i++) {
    final ph = engine.exportStatus().phase;
    if (ph != xport.ExportPhase.rendering && ph != xport.ExportPhase.tail && ph != xport.ExportPhase.encoding) break;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final project = read(projectProvider);
  final song = transport.song;
  final (start, end) = rangeTicks(project, song, range);
  if (end <= start) throw RenderException('empty');
  fs.file('$base.wav').parent.createSync(recursive: true);
  final job = xport.ExportJob(
    sampleRate: sampleRate,
    songMode: range != ExportRange.pattern,
    startTicks: start.toDouble(),
    endTicks: end.toDouble(),
    loops: 1,
    tail: tail,
    normalize: normalize,
    formats: formats,
    mp3Kbps: 320,
    ffmpeg: null,
    mixPath: base,
    stems: [for (final i in stemInserts) xport.ExportStem(insert: i, path: '$base - ${i.toString().padLeft(2, '0')}')],
    title: '',
  );
  try {
    engine.exportStart(job);
  } on Exception catch (e) {
    throw RenderException(e is EngineException ? e.message : '$e');
  }
  while (true) {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final st = engine.exportStatus();
    onProgress?.call(st.progress);
    if (stop != null && stop()) engine.exportCancel();
    switch (st.phase) {
      case xport.ExportPhase.done:
        return st;
      case xport.ExportPhase.failed:
        throw RenderException(st.error ?? 'failed');
      case xport.ExportPhase.cancelled:
        throw RenderException('cancelled');
      default:
    }
  }
}
