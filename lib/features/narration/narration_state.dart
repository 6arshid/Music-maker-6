import 'dart:async';

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/fs.dart';
import '../../engine/engine_api.dart';
import '../../model/narration.dart';
import '../../model/project_notifier.dart';
import '../../services/narration/cloud_voices.dart';
import '../../services/narration/narration_provider.dart';
import '../../services/narration/voicestudio_app.dart';
import '../../services/narration/voicestudio_client.dart';
import '../assistant/ai_prefs.dart';
import '../browser/browser_state.dart';
import '../transport/transport_state.dart';
import 'narration_prefs.dart';

export '../../services/narration/narration_provider.dart';
export 'narration_prefs.dart';

/// The speech service, made again when the address or key change; null
/// while narration is off.
final narrationProviderProvider = Provider<NarrationProvider?>((ref) {
  final (enabled, cloud) = ref.watch(narrationPrefsProvider.select((p) => (p.enabled, p.cloud)));
  if (!enabled) return null;
  if (cloud != null) {
    final voices = ref.watch(cloudVoicesFactoryProvider)(
      cloud,
      ref.watch(aiPrefsProvider.select((p) => p.keyOf(cloud))),
    );
    ref.onDispose(voices.close);
    return voices;
  }
  final (base, key) = ref.watch(narrationPrefsProvider.select((p) => (p.base, p.apiKey)));
  final client = VoiceStudioClient(base: base, apiKey: key);
  ref.onDispose(client.close);
  return client;
});

/// Makes the voices of a service on the internet; replaced in tests.
final cloudVoicesFactoryProvider = Provider<NarrationProvider Function(AiService service, String key)>(
  (ref) => createCloudVoices,
);

/// Finding and starting VoiceStudio; replaced in tests.
final voiceStudioHostProvider = Provider<VoiceStudioHost>((ref) => VoiceStudioHost());

/// How long a started VoiceStudio is waited for (its models load first).
const voiceStudioStartTimeout = Duration(minutes: 5);

/// What is known about the speech service.
@immutable
class NarrationServiceView {
  const NarrationServiceView({
    this.status,
    this.install,
    this.located = false,
    this.catalog,
    this.catalogError,
    this.checking = false,
    this.launchStarted,
    this.launchFailed = false,
  });

  /// Null until it was asked.
  final NarrationStatus? status;

  /// The installation on this computer, if found.
  final VoiceStudioInstall? install;

  /// The installation was looked for.
  final bool located;

  /// Voices and presets (once it is ready).
  final NarrationCatalog? catalog;
  final NarrationException? catalogError;
  final bool checking;

  /// Started by this app and not ready yet.
  final DateTime? launchStarted;

  /// The last start did not come up in time (or could not run).
  final bool launchFailed;

  bool get ready => status?.ready ?? false;
  bool get launching => launchStarted != null;
  bool get installed => install != null;

  NarrationServiceView copyWith({
    NarrationStatus? status,
    VoiceStudioInstall? install,
    bool clearInstall = false,
    bool? located,
    NarrationCatalog? catalog,
    bool clearCatalog = false,
    NarrationException? catalogError,
    bool clearCatalogError = false,
    bool? checking,
    DateTime? launchStarted,
    bool clearLaunch = false,
    bool? launchFailed,
  }) => NarrationServiceView(
    status: status ?? this.status,
    install: clearInstall ? null : (install ?? this.install),
    located: located ?? this.located,
    catalog: clearCatalog ? null : (catalog ?? this.catalog),
    catalogError: clearCatalogError ? null : (catalogError ?? this.catalogError),
    checking: checking ?? this.checking,
    launchStarted: clearLaunch ? null : (launchStarted ?? this.launchStarted),
    launchFailed: launchFailed ?? this.launchFailed,
  );
}

final narrationServiceProvider = NotifierProvider<NarrationServiceNotifier, NarrationServiceView>(
  NarrationServiceNotifier.new,
);

/// Asks the service how it is while something that shows it is open
/// ([attach] / [detach]), finds the installation, loads voices and presets,
/// and starts VoiceStudio on request.
class NarrationServiceNotifier extends Notifier<NarrationServiceView> {
  Timer? _poll;
  int _watchers = 0;

  /// Counts questions; an answer to an older one is dropped.
  int _gen = 0;
  Future<bool>? _launch;

  /// The newest [refresh] and its [_gen].
  Future<void> _asked = Future.value();
  int _askedGen = 0;
  int _asking = 0;

  static const pollEvery = Duration(seconds: 5);

  @override
  NarrationServiceView build() {
    ref.watch(narrationProviderProvider);
    // Another address or key: what was going on was about the old one.
    _gen++;
    _launch = null;
    ref.onDispose(() {
      _poll?.cancel();
      _poll = null;
    });
    if (_watchers > 0) {
      Future.microtask(() {
        if (ref.mounted) refresh();
      });
      _startPoll();
    }
    return const NarrationServiceView();
  }

  NarrationProvider? get _provider => ref.read(narrationProviderProvider);

  /// Something that shows the status opened.
  void attach() {
    _watchers++;
    unawaited(refresh());
    if (_watchers == 1) _startPoll();
  }

  void detach() {
    _watchers = math.max(0, _watchers - 1);
    if (_watchers == 0) {
      _poll?.cancel();
      _poll = null;
    }
  }

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(pollEvery, (_) {
      if (ref.mounted && _asking == 0) refresh(quiet: true);
    });
  }

  /// Asks for the status; looks for the installation when nothing answers
  /// (once, or again with [locate]); loads the catalog when the service
  /// becomes ready (or again with [reload]). Does nothing while a start is
  /// being waited for: that asks by itself. Completes when the newest
  /// question asked by then is answered. [quiet] does not show as
  /// [NarrationServiceView.checking].
  Future<void> refresh({bool locate = false, bool reload = false, bool quiet = false}) async {
    final provider = _provider;
    if (provider == null || state.launching) return;
    final gen = ++_gen;
    _asking++;
    final run = _refresh(provider, gen, locate: locate, reload: reload, quiet: quiet);
    _asked = run;
    _askedGen = gen;
    try {
      await run;
    } finally {
      _asking--;
    }
    if (_askedGen > gen) await _asked;
  }

  Future<void> _refresh(
    NarrationProvider provider,
    int gen, {
    required bool locate,
    required bool reload,
    required bool quiet,
  }) async {
    if (!quiet) state = state.copyWith(checking: true);
    final status = await provider.status();
    if (!ref.mounted || gen != _gen) return;
    var next = state.copyWith(status: status, checking: false);
    final prefs = ref.read(narrationPrefsProvider);
    if (prefs.isLocal && (locate || (!status.answers && !next.located))) {
      final install = await ref.read(voiceStudioHostProvider).locate(manualPath: prefs.appPath);
      if (!ref.mounted || gen != _gen) return;
      next = next.copyWith(install: install, clearInstall: install == null, located: true);
    }
    if (status.ready && (reload || next.catalog == null)) {
      state = next;
      await _loadCatalog(provider, gen);
      return;
    }
    if (!status.answers) next = next.copyWith(clearCatalog: true, clearCatalogError: true);
    state = next;
  }

  Future<void> _loadCatalog(NarrationProvider provider, int gen) async {
    try {
      final c = await provider.catalog();
      if (!ref.mounted || gen != _gen) return;
      state = state.copyWith(catalog: c, clearCatalogError: true);
    } on NarrationException catch (e) {
      if (!ref.mounted || gen != _gen) return;
      state = state.copyWith(catalogError: e);
    }
  }

  /// Starts the found installation and waits until it is ready (joins a
  /// start that is being waited for). False when there is nothing to
  /// start, it could not start, the waiting was stopped, or it did not get
  /// ready within [voiceStudioStartTimeout].
  Future<bool> launch() {
    final running = _launch;
    if (running != null) return running;
    late final Future<bool> start;
    start = _start().whenComplete(() {
      if (identical(_launch, start)) _launch = null;
    });
    return _launch = start;
  }

  Future<bool> _start() async {
    final provider = _provider;
    if (provider == null) return false;
    final host = ref.read(voiceStudioHostProvider);
    var install = state.install;
    install ??= await host.locate(manualPath: ref.read(narrationPrefsProvider).appPath);
    if (!ref.mounted) return false;
    if (install == null) {
      state = state.copyWith(located: true, clearInstall: true);
      return false;
    }
    final started = DateTime.now();
    final gen = ++_gen;
    state = state.copyWith(
      install: install,
      located: true,
      launchStarted: started,
      launchFailed: false,
      checking: false,
    );
    try {
      await host.launch(install);
    } on Object {
      if (ref.mounted && gen == _gen) state = state.copyWith(clearLaunch: true, launchFailed: true);
      return false;
    }
    while (ref.mounted && gen == _gen && DateTime.now().difference(started) < voiceStudioStartTimeout) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!ref.mounted || gen != _gen) return false;
      final status = await provider.status();
      if (!ref.mounted || gen != _gen) return false;
      state = state.copyWith(status: status);
      if (status.ready) {
        state = state.copyWith(clearLaunch: true);
        await _loadCatalog(provider, gen);
        return true;
      }
    }
    if (ref.mounted && gen == _gen) state = state.copyWith(clearLaunch: true, launchFailed: true);
    return false;
  }

  /// Stops waiting for a start (VoiceStudio itself keeps starting).
  void stopWaiting() {
    if (!state.launching) return;
    _gen++;
    _launch = null;
    state = state.copyWith(clearLaunch: true, checking: false);
    unawaited(refresh());
  }

  /// Uses [path] as the VoiceStudio program from now on ('' = find it).
  Future<void> useProgram(String path) async {
    ref.read(narrationPrefsProvider.notifier).setAppPath(path);
    stopWaiting();
    final install = await ref.read(voiceStudioHostProvider).locate(manualPath: path);
    if (!ref.mounted) return;
    state = state.copyWith(install: install, clearInstall: install == null, located: true, launchFailed: false);
    await refresh();
  }
}

// ---- making takes -------------------------------------------------------------

enum NarrationJobState { queued, running, failed }

@immutable
class NarrationJob {
  const NarrationJob(this.state, {this.progress, this.error, this.started, this.phaseStarted});

  final NarrationJobState state;
  final NarrationProgress? progress;
  final NarrationException? error;
  final DateTime? started;

  /// When the current [NarrationProgress.phase] began.
  final DateTime? phaseStarted;

  bool get active => state != NarrationJobState.failed;
}

/// Writes take audio; replaced in tests.
typedef TakeWriter = Future<String> Function(Uint8List wav, {required int lineId});

final takeWriterProvider = Provider<TakeWriter>((ref) {
  final dir = ref.watch(appDirsProvider).narration;
  return (wav, {required lineId}) => writeTakeFile(dir, wav, lineId: lineId);
});

/// Saves [wav] as a new file in [dir] (`take-<time>-<line>.wav`, written
/// whole before it gets its name) and returns its path.
Future<String> writeTakeFile(String dir, Uint8List wav, {required int lineId, DateTime? now}) async {
  final t = (now ?? DateTime.now()).toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
  await fs.directory(dir).create(recursive: true);
  var path = p.join(dir, 'take-$stamp-$lineId.wav');
  for (var n = 2; fs.file(path).existsSync(); n++) {
    path = p.join(dir, 'take-$stamp-$lineId-$n.wav');
  }
  final part = fs.file('$path.part');
  await part.writeAsBytes(wav, flush: true);
  await part.rename(path);
  return path;
}

final narrationJobsProvider = NotifierProvider<NarrationJobsNotifier, Map<int, NarrationJob>>(
  NarrationJobsNotifier.new,
);

/// Lines waiting for, getting or failing to get a take — one request at a
/// time, in the order asked. Each finished take is written to the
/// narration folder and added to its line (an undo step), unless the line
/// or the project is gone by then.
class NarrationJobsNotifier extends Notifier<Map<int, NarrationJob>> {
  /// Line ids with the voice settings of the moment they were asked for,
  /// and the project they are of ([ProjectNotifier.generation]): in
  /// another one the same ids mean other lines.
  final _queue = <(int, NarrationSettings, int)>[];
  int? _running;
  NarrationCancel? _cancel;

  /// The project [state] is about.
  int _project = 0;

  @override
  Map<int, NarrationJob> build() {
    ref.listen(narrationProviderProvider, (_, _) => cancelAll());
    _project = _generation;
    ref.listen(projectProvider, (_, _) {
      if (_generation == _project) return;
      _project = _generation;
      cancelAll();
      state = const {};
    });
    ref.onDispose(() => _cancel?.cancel());
    return const {};
  }

  int get _generation => ref.read(projectProvider.notifier).generation;

  bool get busy => _running != null || _queue.isNotEmpty;

  void _set(int lineId, NarrationJob? job) {
    final next = {...state};
    job == null ? next.remove(lineId) : next[lineId] = job;
    state = Map.unmodifiable(next);
  }

  /// Queues takes for [lineIds] (lines already queued or running stay).
  void generate(Iterable<int> lineIds) {
    var settings = ref.read(projectProvider).narration.settings;
    // A voice of another service means nothing to one on the internet: it
    // takes its usual voice, and the take should not say otherwise.
    final voices = ref.read(narrationServiceProvider).catalog;
    if (ref.read(narrationPrefsProvider).cloud != null && voices?.voice(settings.voiceId) == null) {
      settings = settings.copyWith(voiceId: '', voiceName: '');
    }
    for (final id in lineIds) {
      if (state[id]?.active ?? false) continue;
      _queue.add((id, settings, _generation));
      _set(id, const NarrationJob(NarrationJobState.queued));
    }
    unawaited(_pump());
  }

  void cancel(int lineId) {
    if (_running == lineId) {
      _cancel?.cancel();
      return;
    }
    _queue.removeWhere((q) => q.$1 == lineId);
    _set(lineId, null);
  }

  void cancelAll() {
    for (final (id, _, _) in _queue) {
      _set(id, null);
    }
    _queue.clear();
    _cancel?.cancel();
  }

  /// Forgets a failure.
  void dismiss(int lineId) {
    if (state[lineId]?.state == NarrationJobState.failed) _set(lineId, null);
  }

  Future<void> _pump() async {
    if (_running != null) return;
    while (_queue.isNotEmpty && ref.mounted) {
      final (id, settings, project) = _queue.removeAt(0);
      if (project != _generation) continue;
      _running = id;
      try {
        await _make(id, settings);
      } finally {
        _running = null;
        _cancel = null;
      }
    }
  }

  Future<void> _make(int lineId, NarrationSettings settings) async {
    final provider = ref.read(narrationProviderProvider);
    final project = ref.read(projectProvider);
    final pn = ref.read(projectProvider.notifier);
    final generation = pn.generation;
    final line = project.narration.line(lineId);
    if (provider == null || line == null || line.text.trim().isEmpty) {
      _set(lineId, null);
      return;
    }
    final cancel = _cancel = NarrationCancel();
    final started = DateTime.now();
    NarrationPhase? phase;
    var phaseStarted = started;
    _set(lineId, NarrationJob(NarrationJobState.running, started: started));
    try {
      final audio = await provider.synthesize(
        NarrationRequest.from(line.text, settings),
        cancel: cancel,
        onProgress: (pr) {
          if (!ref.mounted || _running != lineId) return;
          if (pr.phase != phase) {
            phase = pr.phase;
            phaseStarted = DateTime.now();
          }
          _set(
            lineId,
            NarrationJob(NarrationJobState.running, progress: pr, started: started, phaseStarted: phaseStarted),
          );
        },
      );
      if (!ref.mounted) return;
      final path = await ref.read(takeWriterProvider)(audio.wav, lineId: lineId);
      if (!ref.mounted) return;
      if (pn.generation == generation) {
        pn.addNarrationTake(
          lineId,
          NarrationTake(
            id: 0,
            sampleId: 'file:$path',
            text: line.text,
            seconds: audio.seconds,
            seed: audio.seed,
            voiceId: settings.voiceId,
            voiceName: settings.voiceName,
            language: settings.language,
            speed: settings.speed,
            steps: settings.steps,
            preset: settings.preset,
            service: provider.id,
            route: audio.route,
            created: DateTime.now(),
          ),
          tempo: ref.read(transportProvider).tempo,
        );
      }
      _set(lineId, null);
    } on NarrationException catch (e) {
      if (!ref.mounted) return;
      if (e.kind == NarrationErrorKind.cancelled) {
        _set(lineId, null);
        return;
      }
      _set(lineId, NarrationJob(NarrationJobState.failed, error: e, started: started));
      // Nothing more can work until the service is back: the rest fail
      // with the same reason instead of each waiting for a timeout.
      if (e.kind == NarrationErrorKind.offline || e.kind == NarrationErrorKind.unauthorized) {
        for (final (id, _, _) in _queue) {
          _set(id, NarrationJob(NarrationJobState.failed, error: e));
        }
        _queue.clear();
      }
    } on FileSystemException catch (e) {
      if (!ref.mounted) return;
      _set(
        lineId,
        NarrationJob(
          NarrationJobState.failed,
          error: NarrationException(NarrationErrorKind.save, e.osError?.message ?? e.message),
          started: started,
        ),
      );
    } on Object catch (e) {
      // Nothing known ends here; still, the line says so and the next one
      // gets its turn, instead of everything waiting for ever.
      if (!ref.mounted) return;
      _set(
        lineId,
        NarrationJob(
          NarrationJobState.failed,
          error: NarrationException(NarrationErrorKind.server, '$e'),
          started: started,
        ),
      );
    }
  }
}

// ---- preview ------------------------------------------------------------------

/// The take being auditioned; [loading] until the engine has it.
@immutable
class NarrationPreview {
  const NarrationPreview({this.take, this.loading = false});

  /// Null = none since the last stop.
  final int? take;
  final bool loading;

  @override
  bool operator ==(Object other) => other is NarrationPreview && take == other.take && loading == other.loading;

  @override
  int get hashCode => Object.hash(take, loading);
}

final narrationPreviewProvider = NotifierProvider<NarrationPreviewNotifier, NarrationPreview>(
  NarrationPreviewNotifier.new,
);

/// Auditions takes through the engine's preview voice (after the master,
/// at the browser's preview volume). The browser uses the same voice, so
/// each gives way to the other.
class NarrationPreviewNotifier extends Notifier<NarrationPreview> {
  int _gen = 0;

  @override
  NarrationPreview build() {
    ref.listen(previewProvider.select((s) => s.playing), (_, playing) {
      if (playing == null) return;
      _gen++;
      state = const NarrationPreview();
    });
    return const NarrationPreview();
  }

  EngineApi get _engine => ref.read(engineApiProvider);

  /// Plays [take] from its start. False when its file cannot be played.
  Future<bool> play(NarrationTake take) async {
    final path = take.path;
    if (path == null) return false;
    final gen = ++_gen;
    ref.read(previewProvider.notifier).release();
    state = NarrationPreview(take: take.id, loading: true);
    _engine.previewSetGain(previewGain(ref.read(browserPrefsProvider).volume));
    try {
      await _engine.previewSample(path);
      if (ref.mounted && gen == _gen) state = NarrationPreview(take: take.id);
      return true;
    } on Object {
      if (ref.mounted && gen == _gen) state = const NarrationPreview();
      return false;
    }
  }

  void stop() {
    _gen++;
    _engine.previewStop();
    state = const NarrationPreview();
  }
}

/// The take sounding now (or about to), or null.
final narrationSoundingProvider = Provider<int?>((ref) {
  final pv = ref.watch(narrationPreviewProvider);
  if (pv.take == null) return null;
  if (pv.loading) return pv.take;
  return ref.watch(previewPositionProvider.select((x) => x >= 0)) ? pv.take : null;
});

/// What is typed in the script box and not added yet (kept while the panel
/// is closed, not saved).
final narrationDraftProvider = NotifierProvider<NarrationDraft, String>(NarrationDraft.new);

class NarrationDraft extends Notifier<String> {
  @override
  String build() => '';

  void set(String text) => state = text;
}
