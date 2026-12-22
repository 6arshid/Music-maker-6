import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/services/narration/voicestudio_app.dart';

import 'fake_voicestudio.dart';

const readyStatus = NarrationStatus(
  NarrationServiceState.ready,
  version: '0.6.1',
  device: 'cuda (Test GPU)',
  engine: 'omnivoice',
);

/// Made-up voices, presets and languages.
const testCatalog = NarrationCatalog(
  voices: [
    NarrationVoice(id: 'p-1', name: 'Bahar', language: 'Persian'),
    NarrationVoice(id: 'p-2', name: 'Omid', language: 'Auto'),
    NarrationVoice(id: 'demo-1', name: 'Alloy', language: 'English', demo: true),
  ],
  presets: [
    NarrationPreset(id: 'broadcast', label: 'Broadcast', description: 'Radio voice'),
    NarrationPreset(id: 'raw', label: 'Raw'),
    NarrationPreset(id: 'stadium', label: 'Stadium'),
  ],
  languages: {'english', 'persian'},
);

typedef Speak = Future<NarrationAudio> Function(
  NarrationRequest request,
  NarrationCancel? cancel,
  void Function(NarrationProgress)? onProgress,
);

/// A speech service whose answers the test decides.
class FakeNarration implements NarrationProvider {
  NarrationStatus now = readyStatus;
  NarrationCatalog voices = testCatalog;
  NarrationException? catalogError;

  final requests = <NarrationRequest>[];
  int statusCalls = 0;
  int catalogCalls = 0;

  /// How it speaks; by default at once, a second for every ten letters.
  Speak speak = (r, cancel, onProgress) async => NarrationAudio(
    wav: testWav(seconds: r.text.length / 10),
    seconds: r.text.length / 10,
    seed: 77,
    route: 'fake',
  );

  @override
  String get id => 'fake';

  @override
  Future<NarrationStatus> status() async {
    statusCalls++;
    return now;
  }

  @override
  Future<NarrationCatalog> catalog() async {
    catalogCalls++;
    if (catalogError case final e?) throw e;
    return voices;
  }

  @override
  Future<NarrationAudio> synthesize(
    NarrationRequest request, {
    NarrationCancel? cancel,
    void Function(NarrationProgress progress)? onProgress,
  }) {
    requests.add(request);
    return speak(request, cancel, onProgress);
  }

  @override
  void close() {}
}

/// Speech the test finishes by hand: [finish] or [fail] the oldest one
/// still open. Cancelling ends it too, as the real client does.
class SlowSpeech {
  SlowSpeech(FakeNarration service) {
    service.speak = (r, cancel, onProgress) {
      final done = Completer<NarrationAudio>();
      open.add((r, done, onProgress));
      cancel?.whenCancelled.then((_) {
        if (!done.isCompleted) done.completeError(const NarrationException(NarrationErrorKind.cancelled));
      });
      return done.future;
    };
  }

  final open = <(NarrationRequest, Completer<NarrationAudio>, void Function(NarrationProgress)?)>[];

  void progress(NarrationProgress p) => open.last.$3?.call(p);

  void finish({double seconds = 1, int seed = 77}) {
    final (_, done, _) = open.firstWhere((o) => !o.$2.isCompleted);
    done.complete(
      NarrationAudio(
        wav: testWav(seconds: seconds),
        seconds: seconds,
        seed: seed,
        route: 'fake',
      ),
    );
  }

  void fail(NarrationException e) => open.firstWhere((o) => !o.$2.isCompleted).$2.completeError(e);
}

/// A VoiceStudio installation that is (or is not) on this computer.
class FakeHost {
  FakeHost({this.installed = true, this.os = 'windows'});

  bool installed;
  bool elevated = false;
  final String os;

  /// Set to make starting fail.
  Object? startError;

  /// What was started: the program, and its arguments.
  final started = <(String, List<String>)>[];

  static const program = r'C:\Apps\VoiceStudio\VoiceStudio.exe';

  late final VoiceStudioHost host = VoiceStudioHost(
    os: os,
    environment: {'ProgramFiles': r'C:\Apps', 'USERPROFILE': Directory.systemTemp.path},
    exists: (path) => installed && path == program || path.startsWith(r'D:\picked'),
    run: (exe, args) async => exe == 'whoami'
        ? ProcessResult(1, 0, elevated ? '"x","Label","S-1-16-12288",""' : '"x","Label","S-1-16-8192",""', '')
        : ProcessResult(1, 1, '', ''),
    start: (exe, args, {workingDirectory}) async {
      if (startError case final e?) throw e;
      started.add((exe, args));
    },
  );
}

/// Overrides for [service] and [host]; takes are "written" to [files]
/// instead of the disk.
List<Override> narrationOverrides(FakeNarration service, FakeHost host, {Map<String, Uint8List>? files}) => [
  narrationProviderProvider.overrideWith(
    (ref) => ref.watch(narrationPrefsProvider.select((p) => p.enabled)) ? service : null,
  ),
  voiceStudioHostProvider.overrideWithValue(host.host),
  if (files != null)
    takeWriterProvider.overrideWithValue((wav, {required lineId}) async {
      final path = 'C:/takes/line-$lineId-${files.length + 1}.wav';
      files[path] = wav;
      return path;
    }),
];
