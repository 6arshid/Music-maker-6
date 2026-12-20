import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/background.dart';
import '../../core/fs.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/amp_tone.dart';
import '../../model/automix.dart';
import '../../model/mastering.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/loudness.dart';
import '../../services/wav_tools.dart';
import '../project/export_options.dart';
import '../project/render_song.dart';

/// One insert of a finished auto-mix.
typedef MixedLine = ({String name, MixRole role, double? measured, double target});

/// What auto-mix did.
typedef MixReport = ({List<MixedLine> lines, bool measured});

/// What mastering reached.
typedef MasterReport = ({double lufs, double truePeak, double gainDb});

class MixException implements Exception {
  MixException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Measures [path] (a WAV) off the UI thread.
Future<Loudness?> measureFile(String path) async {
  final file = fs.file(path);
  if (!file.existsSync()) return null;
  final bytes = await file.readAsBytes();
  return inBackground(() {
    final pcm = readWav(bytes);
    if (pcm == null) return null;
    return measureLoudness(pcm.samples, sampleRate: pcm.sampleRate, channels: pcm.channels);
  });
}

class Mixing {
  Mixing(this.read, this.l);
  final Read read;
  final L10n l;

  ProjectNotifier get _pn => read(projectProvider.notifier);

  String get _dir => p.join(read(appDirsProvider).cache, 'Analysis');

  ExportRange _range(Project q) => songHasClips(q) ? ExportRange.song : ExportRange.pattern;

  /// Renders [q] (heard instead of the open song while it renders) and
  /// measures the mix and the stems of [inserts].
  Future<(Loudness?, Map<int, Loudness?>)> _measure(
    Project q, {
    List<int> inserts = const [],
    void Function(double)? onProgress,
  }) async {
    final before = read(projectProvider);
    final base = p.join(_dir, 'measure ${DateTime.now().millisecondsSinceEpoch}');
    try {
      _pn.preview(q);
      await renderSong(read, base: base, range: _range(q), stemInserts: inserts, tail: false, onProgress: onProgress);
    } finally {
      _pn.preview(before);
    }
    final mix = await measureFile('$base.wav');
    final stems = <int, Loudness?>{
      for (final i in inserts) i: await measureFile('$base - ${i.toString().padLeft(2, '0')}.wav'),
    };
    for (final f in [base, for (final i in inserts) '$base - ${i.toString().padLeft(2, '0')}']) {
      try {
        fs.file('$f.wav').deleteSync();
      } on Object {
        // Left for the cache cleanup.
      }
    }
    return (mix, stems);
  }

  /// EQ moves that bring what insert [insert] plays toward the sound of
  /// the recording at [reference] (any audio file the engine reads).
  Future<AmpTone> matchReference(int insert, String reference, {void Function(double)? onProgress}) async {
    final engine = read(engineApiProvider);
    final refLevels = await engine.bandLevelsFile(reference, eqMatchEdges);
    final base = p.join(_dir, 'match ${DateTime.now().millisecondsSinceEpoch}');
    await renderSong(
      read,
      base: base,
      range: _range(read(projectProvider)),
      stemInserts: [insert],
      tail: false,
      onProgress: onProgress,
    );
    final stem = '$base - ${insert.toString().padLeft(2, '0')}.wav';
    try {
      return matchEq(refLevels, await engine.bandLevelsFile(stem, eqMatchEdges));
    } finally {
      for (final f in ['$base.wav', stem]) {
        try {
          fs.file(f).deleteSync();
        } on Object {
          // Left for the cache cleanup.
        }
      }
    }
  }

  /// Mixes the open song in [style] as one undo step. Levels come from
  /// measuring each insert; without the engine they are left as they are.
  Future<MixReport> autoMix(MixStyle style, {void Function(double)? onProgress}) async {
    final before = read(projectProvider);
    final plan = planMix(before, style, reverbName: l.mixReverbBus, delayName: l.mixDelayBus);
    if (plan.inserts.isEmpty) throw MixException(l.autoMixNothing);
    var measuredOk = true;
    var levels = <int, double>{};
    final measured = <int, double>{};
    try {
      var q = plan.project;
      var mixer = q.mixer;
      for (final x in plan.inserts) {
        mixer = mixer.update(x.insert, (m) => m.copyWith(volume: unityVolume));
      }
      q = q.copyWith(mixer: mixer);
      final (_, stems) = await _measure(q, inserts: [for (final x in plan.inserts) x.insert], onProgress: onProgress);
      for (final e in stems.entries) {
        if (e.value != null) measured[e.key] = e.value!.lufs;
      }
      levels = levelsFor(plan.inserts, measured, style);
    } on RenderException {
      measuredOk = false;
    }
    var mixer = plan.project.mixer;
    for (final e in levels.entries) {
      mixer = mixer.update(e.key, (m) => m.copyWith(volume: e.value));
    }
    final result = plan.project.copyWith(mixer: mixer);
    _pn.edit(l.histAutoMix, (_) => result);
    return (
      lines: [
        for (final x in plan.inserts)
          (name: x.name, role: x.role, measured: measured[x.insert], target: targetLufs(x.role, style)),
      ],
      measured: measuredOk,
    );
  }

  /// Masters the open song: a chain on the master driven so the mix lands
  /// on [target]; one undo step.
  Future<MasterReport> master(MasterStyle style, MasterTarget target, {void Function(double)? onProgress}) async {
    final before = read(projectProvider);
    final slot = chainSlot(before.mixer[masterInsert]);
    if (slot == null) throw MixException(l.masterNoRoom);
    var gain = 0.0;
    Loudness? last;
    for (var pass = 0; pass < 3; pass++) {
      final q = withMasterChain(before, style, target, slot: slot, gainDb: gain);
      final (mix, _) = await _measure(q, onProgress: (x) => onProgress?.call((pass + x) / 3));
      if (mix == null || mix.lufs <= silentLufs + 1) throw MixException(l.masterSilent);
      last = mix;
      if ((mix.lufs - target.lufs).abs() < 0.3 || pass == 2) break;
      gain = nextGain(gain, mix.lufs, target.lufs);
    }
    final result = withMasterChain(before, style, target, slot: slot, gainDb: gain);
    _pn.edit(l.histMaster, (_) => result);
    return (lufs: last!.lufs, truePeak: last.truePeakDb, gainDb: gain);
  }

  /// Renders the mix and looks for clipping in it and in every audio file
  /// the song plays.
  Future<ClipCheck> checkClipping({void Function(double)? onProgress}) async {
    final q = read(projectProvider);
    final (mix, _) = await _measure(q, onProgress: onProgress);
    final engine = read(engineApiProvider);
    final clipped = <(Clip, int)>[];
    final seen = <String, int>{};
    for (final c in q.arrangement.clips) {
      final id = c.sampleId;
      if (!c.isAudio || id == null) continue;
      if (!seen.containsKey(id)) {
        try {
          seen[id] = (await engine.analyze(id)).clippedSamples.toInt();
        } on EngineException {
          seen[id] = 0;
        }
      }
      if (seen[id]! > 0) clipped.add((c, seen[id]!));
    }
    return (mix: mix, clips: clipped);
  }

  /// Repairs the files of [clips] and points the clips at the repaired
  /// copies, as one undo step.
  Future<int> repairClips(List<Clip> clips) async {
    final engine = read(engineApiProvider);
    final dir = p.join(read(appDirsProvider).generated, 'Repaired');
    final done = <String, String>{};
    for (final c in clips) {
      final id = c.sampleId!;
      if (done.containsKey(id)) continue;
      final name = c.name.isEmpty ? 'audio' : c.name;
      final report = await engine.repairClipping(
        id,
        p.join(dir, '${DateTime.now().millisecondsSinceEpoch} $name repaired.wav'),
      );
      done[id] = (await engine.loadSample(report.path)).id;
    }
    _pn.edit(l.histRepairClipping, (q) {
      final a = q.arrangement;
      return q.copyWith(
        arrangement: a.withClips([
          for (final c in a.clips) done.containsKey(c.sampleId) ? c.copyWith(sampleId: done[c.sampleId]) : c,
        ]),
      );
    });
    return done.length;
  }
}

/// The mix (null when it could not be rendered) and the clips whose files clip.
typedef ClipCheck = ({Loudness? mix, List<(Clip, int)> clips});
