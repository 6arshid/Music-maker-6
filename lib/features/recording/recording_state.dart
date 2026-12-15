import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/audio_input.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart' show telemetryProvider;
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart' show safeFileName;
import '../project/document.dart';
import '../transport/transport_state.dart';

/// Peak per input channel (0..1), from telemetry.
final inputPeaksProvider = Provider<List<double>>((ref) {
  final f = ref.watch(telemetryProvider).value;
  return f == null ? const [] : List.unmodifiable(f.inputPeaks);
});

/// Audio recording, UI side: tells the engine what to capture (the record
/// filter and the punch range, which is the loop range) and where takes
/// go, and turns finished takes into playlist clips.
class RecordingController {
  RecordingController(this.ref) {
    _subs.add(ref.listen<AsyncValue<TelemetryFrame>>(telemetryProvider, (_, next) => _onFrame(next.value)));
    _subs.add(ref.listen(transportProvider.select((t) => (t.recordAudio, t.punch)), (_, _) => _syncCapture()));
    _subs.add(
      ref.listen(
        projectProvider.select((p) => (p.arrangement.loopStart, p.arrangement.loopEnd)),
        (_, _) => _syncCapture(),
      ),
    );
    _subs.add(ref.listen(audioInputProvider.select((s) => s.folderPath), (_, _) => _syncRecorder()));
    _subs.add(ref.listen(documentProvider.select((d) => d.name), (_, _) => _syncRecorder()));
    _subs.add(
      ref.listen<bool>(transportProvider.select(_recordsAudio), (_, on) {
        if (on) _checkInput();
      }),
    );
    _syncCapture();
    _syncRecorder();
  }

  final Ref ref;
  final List<ProviderSubscription<Object?>> _subs = [];

  EngineApi get _engine => ref.read(engineApiProvider);
  L10n get _l => lookupL10n(Locale(ref.read(settingsProvider).languageCode));

  static bool _recordsAudio(TransportState t) => t.playing && t.recording && t.songMode && t.recordAudio;

  void dispose() {
    for (final s in _subs) {
      s.close();
    }
  }

  /// The punch range when punch is on and a loop range is set.
  (double, double)? get punchRange {
    final t = ref.read(transportProvider);
    final a = ref.read(projectProvider).arrangement;
    return t.punch && a.hasLoopRange ? (a.loopStart.toDouble(), a.loopEnd.toDouble()) : null;
  }

  void _syncCapture() {
    final punch = punchRange;
    _engine.setCapture(audio: ref.read(transportProvider).recordAudio, punchStart: punch?.$1, punchEnd: punch?.$2);
  }

  /// Takes are named after the project ("Song - Take 001 - Insert 03.wav");
  /// untitled, "Recording - Take 001 - ...".
  void _syncRecorder() => _engine.recorderConfigure(
    ref.read(audioInputProvider).folderPath,
    safeFileName(ref.read(documentProvider).name ?? ''),
  );

  /// Recording starts while inputs are set up but cannot record: nothing
  /// armed, or no input device open.
  void _checkInput() {
    final inserts = ref.read(projectProvider).mixer.inserts;
    final input = ref.read(audioInputProvider);
    if (input.disabled || !inserts.any((x) => x.hasInput)) return;
    final notice = ref.read(appNoticeProvider.notifier);
    if (!inserts.any((x) => x.arm && x.hasInput)) {
      notice.warn(_l.recNoArmed);
    } else if (!input.open) {
      notice.warn(_l.recInputClosed);
    }
  }

  void _onFrame(TelemetryFrame? f) {
    if (f == null || f.takesReady == 0) return;
    collect();
  }

  /// Places every finished take (one undo step per batch).
  void collect() {
    final takes = _engine.recorderTake();
    if (takes.isEmpty) return;
    final offset = ref.read(audioInputProvider).offsetMs / 1000;
    final tempo = ref.read(transportProvider).tempo;
    ref.read(projectProvider.notifier).addRecordedTakes(takes, offsetSecs: offset, tempo: tempo);
    final notice = ref.read(appNoticeProvider.notifier);
    for (final t in takes) {
      if (t.error case final e?) {
        notice.warn(_l.recWriteError(e));
      } else if (t.lostFrames > 0 && t.sampleRate > 0) {
        final ms = (t.lostFrames * 1000 / t.sampleRate).ceil();
        notice.warn(_l.recLostAudio(ref.read(settingsProvider).uiDigits('$ms')));
      }
    }
  }
}

final recordingProvider = Provider<RecordingController>((ref) {
  ref.watch(audioInputProvider.notifier);
  final c = RecordingController(ref);
  ref.onDispose(c.dispose);
  return c;
});
