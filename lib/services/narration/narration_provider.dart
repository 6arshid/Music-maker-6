import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../model/narration.dart';

/// A speech service the narration panel can use. VoiceStudio is the first
/// one; another service (a cloud one, for example) only has to implement
/// this interface.
abstract interface class NarrationProvider {
  /// Stable id, stored with every take ('voicestudio').
  String get id;

  /// Whether the service answers, and what it runs.
  Future<NarrationStatus> status();

  /// Voices, effect presets and what the service supports.
  /// Throws [NarrationException].
  Future<NarrationCatalog> catalog();

  /// Speaks [request] and resolves to WAV audio. Waits while the service is
  /// busy (as it asks), reports [onProgress], and stops when [cancel] is
  /// triggered. Throws [NarrationException].
  Future<NarrationAudio> synthesize(
    NarrationRequest request, {
    NarrationCancel? cancel,
    void Function(NarrationProgress progress)? onProgress,
  });

  /// Closes connections; the provider is not used afterwards.
  void close();
}

enum NarrationServiceState {
  /// Nothing answers at the address.
  offline,

  /// It answers but is still loading (models, engines).
  starting,

  /// Ready to speak.
  ready,

  /// It refuses the API key (or wants one).
  denied,
}

@immutable
class NarrationStatus {
  const NarrationStatus(this.state, {this.version = '', this.device = '', this.engine = '', this.detail = ''});

  static const offline = NarrationStatus(NarrationServiceState.offline);

  final NarrationServiceState state;
  final String version;

  /// Where it runs ("cuda (…GPU)", "cpu").
  final String device;
  final String engine;

  /// Startup step or error text from the service.
  final String detail;

  bool get ready => state == NarrationServiceState.ready;
  bool get answers => state != NarrationServiceState.offline;

  @override
  bool operator ==(Object other) =>
      other is NarrationStatus &&
      state == other.state &&
      version == other.version &&
      device == other.device &&
      engine == other.engine &&
      detail == other.detail;

  @override
  int get hashCode => Object.hash(state, version, device, engine, detail);

  @override
  String toString() => 'NarrationStatus(${state.name}, $version, $detail)';
}

/// A voice of the service.
@immutable
class NarrationVoice {
  const NarrationVoice({required this.id, required this.name, this.language = '', this.demo = false});

  final String id;
  final String name;

  /// As the service names it ("English", "Auto"); may be empty.
  final String language;

  /// A sample voice that ships with the service.
  final bool demo;

  @override
  bool operator ==(Object other) =>
      other is NarrationVoice &&
      id == other.id &&
      name == other.name &&
      language == other.language &&
      demo == other.demo;

  @override
  int get hashCode => Object.hash(id, name, language, demo);
}

/// An effect chain the service applies to its output.
@immutable
class NarrationPreset {
  const NarrationPreset({required this.id, required this.label, this.description = ''});

  final String id;
  final String label;
  final String description;

  @override
  bool operator ==(Object other) =>
      other is NarrationPreset && id == other.id && label == other.label && description == other.description;

  @override
  int get hashCode => Object.hash(id, label, description);
}

@immutable
class NarrationCatalog {
  const NarrationCatalog({
    this.voices = const [],
    this.presets = const [],
    this.languages = const {},
    this.supportsSteps = true,
    this.supportsPresets = true,
    this.supportsSeed = true,
    this.supportsSpeed = true,
    this.maxChars = 0,
  });

  final List<NarrationVoice> voices;
  final List<NarrationPreset> presets;

  /// Lower-case names of the languages the active engine speaks; empty =
  /// not reported.
  final Set<String> languages;

  /// Which settings the service takes (others are ignored).
  final bool supportsSteps;
  final bool supportsPresets;
  final bool supportsSeed;
  final bool supportsSpeed;

  /// Longest text per request (0 = no known limit).
  final int maxChars;

  NarrationVoice? voice(String id) {
    for (final v in voices) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// Whether the engine says it speaks [language] (true when unknown).
  bool speaks(NarrationLanguage language) => switch (language) {
    NarrationLanguage.auto => true,
    NarrationLanguage.persian => languages.isEmpty || languages.contains('persian') || languages.contains('farsi'),
    NarrationLanguage.english => languages.isEmpty || languages.contains('english'),
  };
}

/// What to speak, with the voice settings.
@immutable
class NarrationRequest {
  const NarrationRequest({
    required this.text,
    this.language = NarrationLanguage.auto,
    this.voiceId = '',
    this.speed = 1,
    this.steps = NarrationSettings.defaultSteps,
    this.seed = -1,
    this.preset = NarrationSettings.defaultPreset,
  });

  factory NarrationRequest.from(String text, NarrationSettings s) => NarrationRequest(
    text: text,
    language: s.language,
    voiceId: s.voiceId,
    speed: s.speed,
    steps: s.steps,
    seed: s.seed,
    preset: s.preset,
  );

  final String text;
  final NarrationLanguage language;

  /// '' = the service's default voice.
  final String voiceId;
  final double speed;
  final int steps;

  /// −1 = the service picks one.
  final int seed;
  final String preset;
}

/// Speech as a WAV file.
@immutable
class NarrationAudio {
  const NarrationAudio({required this.wav, required this.seconds, this.seed = -1, this.route = ''});

  final Uint8List wav;
  final double seconds;

  /// The seed the service used (−1 = not reported).
  final int seed;

  /// Which route of the service made it.
  final String route;
}

enum NarrationPhase {
  /// Sending the request.
  connecting,

  /// The service is busy and asked to come back later.
  waiting,

  /// The service is speaking.
  generating,

  /// The audio is coming in.
  receiving,
}

@immutable
class NarrationProgress {
  const NarrationProgress(
    this.phase, {
    this.retryAt,
    this.received = 0,
    this.total = -1,
    this.attempt = 1,
    this.expected,
  });

  final NarrationPhase phase;

  /// When the next attempt starts ([NarrationPhase.waiting]).
  final DateTime? retryAt;

  /// How long [NarrationPhase.generating] will probably take (from earlier
  /// takes); null when nothing is known yet.
  final Duration? expected;

  /// Audio bytes received so far, and the total (−1 = unknown).
  final int received;
  final int total;
  final int attempt;

  /// 0..1 while receiving with a known size, else null.
  double? get fraction => phase == NarrationPhase.receiving && total > 0 ? (received / total).clamp(0.0, 1.0) : null;
}

/// Cancels a request: [cancel] stops it wherever it is (connecting,
/// waiting to retry, generating or receiving).
class NarrationCancel {
  final _done = Completer<void>();

  bool get cancelled => _done.isCompleted;
  Future<void> get whenCancelled => _done.future;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

enum NarrationErrorKind {
  /// Nothing answers at the address (not running, wrong address).
  offline,

  /// The API key is missing or wrong.
  unauthorized,

  /// The service refused the request (bad settings, text too long).
  rejected,

  /// Still busy after waiting as long as allowed.
  busy,

  /// No answer in time.
  timeout,

  /// Stopped by the user.
  cancelled,

  /// The answer is not a WAV file.
  badAudio,

  /// An error on the service's side.
  server,

  /// The audio came, but could not be written to disk.
  save,
}

class NarrationException implements Exception {
  const NarrationException(this.kind, [this.message = '', this.status = 0]);

  final NarrationErrorKind kind;

  /// What the service said (may be empty).
  final String message;

  /// HTTP status, 0 when there was no answer.
  final int status;

  @override
  String toString() => 'NarrationException(${kind.name}${status > 0 ? ' $status' : ''}: $message)';
}
