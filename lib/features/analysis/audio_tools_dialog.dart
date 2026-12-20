import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/check.dart';
import '../../design/dialog.dart';
import '../../design/progress.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/audio_results.dart';
import '../../model/part_maker.dart';
import '../../model/part_place.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../src/rust/api/analysis.dart' as an;
import '../generate/generate_actions.dart';
import '../playlist/waveform_cache.dart';
import '../transport/transport_state.dart';

/// Playlist › audio clip › Audio tools: what is in the recording (tempo,
/// key, chords, loudness, clipping), its notes as MIDI, its stems.
Future<void> showAudioToolsDialog(BuildContext context, int clipId) =>
    showMm6Dialog<void>(context, (_) => AudioToolsDialog(clipId: clipId));

const _stemCodes = [0, 1, 2, 3, 4, 5, 6];

String stemName(L10n l, int code) => switch (code) {
  0 => l.stemVocals,
  1 => l.stemDrums,
  2 => l.stemBass,
  3 => l.stemOther,
  4 => l.stemKick,
  5 => l.stemSnare,
  _ => l.stemHats,
};

class AudioToolsDialog extends ConsumerStatefulWidget {
  const AudioToolsDialog({super.key, required this.clipId});
  final int clipId;

  @override
  ConsumerState<AudioToolsDialog> createState() => _AudioToolsDialogState();
}

class _AudioToolsDialogState extends ConsumerState<AudioToolsDialog> {
  an.AudioAnalysis? _analysis;
  String? _status;
  bool _error = false;
  bool _busy = false;
  double? _progress;
  Timer? _poll;
  final Set<int> _stems = {0, 1, 2, 3};

  L10n get l => L10n.of(context);
  EngineApi get _engine => ref.read(engineApiProvider);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  double get _tempo => ref.read(transportProvider).tempo;

  Clip? get _clip {
    for (final c in ref.read(projectProvider).arrangement.clips) {
      if (c.id == widget.clipId) return c;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _analyze());
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (_busy) _engine.separationCancel();
    super.dispose();
  }

  Future<T?> _work<T>(Future<T> Function(Clip clip, String sampleId) job, {String? working}) async {
    final clip = _clip;
    final id = clip?.sampleId;
    if (clip == null || id == null) return null;
    setState(() {
      _busy = true;
      _error = false;
      _status = working ?? l.toolsWorking;
    });
    try {
      return await job(clip, id);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = true;
          _status = l.genFailed(e is EngineException ? e.message : '$e');
        });
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyze() async {
    final a = await _work((_, id) => _engine.analyze(id), working: l.toolsAnalyzing);
    if (a != null && mounted) {
      setState(() {
        _analysis = a;
        _status = null;
      });
    }
  }

  void _useTempo() {
    final a = _analysis;
    if (a == null || a.bpm <= 0) return;
    ref.read(transportProvider.notifier).setTempo((a.bpm * 10).round() / 10);
    setState(() => _status = l.toolsTempoSet(a.bpm.toStringAsFixed(1)));
  }

  void _writeChords() {
    final a = _analysis;
    final clip = _clip;
    if (a == null || clip == null) return;
    final chords = chordsOnTimeline(clip, [
      for (final c in a.chords) (start: c.startSec, end: c.endSec, root: c.root, quality: c.quality),
    ], _tempo);
    if (chords.isEmpty) {
      setState(() => _status = l.toolsNoChords);
      return;
    }
    _pn.setChords(chords, start: clip.start, end: clip.end, label: l.histDetectChords);
    setState(() => _status = l.toolsChordsWritten(chords.length));
  }

  Future<void> _repair() async {
    final dir = p.join(ref.read(appDirsProvider).generated, 'Repaired');
    final done = await _work((clip, id) async {
      final name = clip.name.isEmpty ? 'audio' : clip.name;
      final out = p.join(dir, '${DateTime.now().millisecondsSinceEpoch} $name repaired.wav');
      final report = await _engine.repairClipping(id, out);
      final info = await _engine.loadSample(report.path);
      ref.read(waveformCacheProvider).evict(info.id);
      _pn.setClip(clip.id, (c) => c.copyWith(sampleId: info.id));
      return report;
    });
    if (done != null && mounted) {
      setState(() => _status = l.toolsRepaired(done.regions, done.newPeakDb.toStringAsFixed(1)));
      await _analyze();
    }
  }

  Future<void> _toMidi(int mode) async {
    final placed = await _work((clip, id) async {
      final notes = await _engine.transcribe(id, mode);
      final t = ref.read(transportProvider);
      final part = notesOnTimeline(
        clip,
        [for (final n in notes) (start: n.startSec, length: n.lengthSec, key: n.key, velocity: n.velocity)],
        t.tempo,
        drums: mode == 2,
        barTicks: t.ticksPerBar,
      );
      if (part.count == 0) throw EngineException(l.toolsNoNotes);
      final role = switch (mode) {
        0 => PartRole.melody,
        1 => PartRole.chords,
        _ => PartRole.drums,
      };
      final style = stylesOf(
        role,
      ).firstWhere((s) => s.id == (mode == 0 ? 'melody.stepwise' : 'chords.block'), orElse: () => stylesOf(role).first);
      final name = '${clip.name.isEmpty ? roleName(l, role) : clip.name} · MIDI';
      final r = placePart(
        ref.read(projectProvider),
        part,
        start: clip.start,
        barTicks: t.ticksPerBar,
        tempo: t.tempo,
        patternName: name,
        trackName: name,
        newChannel: (lane, cid, color) => partChannel(l, style, lane, cid, color),
      );
      _pn.edit(l.histAudioToMidi, (_) => r.project);
      return part.count;
    }, working: l.toolsListening);
    if (placed != null && mounted) setState(() => _status = l.toolsMidiDone(placed));
  }

  Future<void> _separate() async {
    final stems = [
      for (final c in _stemCodes)
        if (_stems.contains(c)) c,
    ];
    if (stems.isEmpty) return;
    final dir = p.join(ref.read(appDirsProvider).generated, 'Stems', '${DateTime.now().millisecondsSinceEpoch}');
    _poll = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() => _progress = _engine.separationProgress());
    });
    setState(() => _progress = 0);
    final made = await _work((clip, id) async {
      final files = await _engine.separate(id, dir, stems);
      final loaded = <(String, String)>[];
      for (final f in files) {
        final info = await _engine.loadSample(f.path);
        loaded.add((stemName(l, f.kind), info.id));
      }
      final (project, _) = withStems(ref.read(projectProvider), clip.id, loaded);
      _pn.edit(l.histSeparate, (_) => project);
      return loaded.length;
    }, working: l.toolsSeparating);
    _poll?.cancel();
    _poll = null;
    if (made != null && mounted) setState(() => _status = l.toolsStemsDone(made));
  }

  Widget _fact(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: Sp.x1),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(label, style: context.type.sm.copyWith(color: context.colors.text2)),
        ),
        Expanded(
          child: Text(value, style: context.type.sm.copyWith(color: context.colors.text1)),
        ),
      ],
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: Sp.x3, bottom: Sp.x2),
    child: Text(text, style: context.type.title.copyWith(color: context.colors.text1)),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final a = _analysis;
    final clipped = a != null && a.clippedSamples > BigInt.zero;
    String key(int root, bool minor) => keyName(root, minor);
    return Mm6Dialog(
      title: l.toolsTitle,
      closeLabel: l.settingsClose,
      width: 600,
      bottom: Padding(
        padding: const EdgeInsets.only(top: Sp.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) Mm6LedProgress(value: _poll != null ? _progress : null),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(top: Sp.x2),
                child: Text(s.uiDigits(_status!), style: t.sm.copyWith(color: _error ? c.recordText : c.text2)),
              ),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(l.toolsAnalysis),
          if (a == null)
            Text(l.toolsAnalyzing, style: t.sm.copyWith(color: c.text3))
          else ...[
            _fact(l.toolsTempo, a.bpm <= 0 ? l.toolsNoPulse : s.uiDigits('${a.bpm.toStringAsFixed(1)} BPM')),
            _fact(
              l.genKey,
              s.uiDigits(
                '${key(a.keyRoot, a.keyMinor)}  (${(a.keyConfidence * 100).round()}%)  · ${l.toolsOrKey(key(a.key2Root, a.key2Minor))}',
              ),
            ),
            _fact(l.toolsChords, a.chords.isEmpty ? '–' : a.chords.map((x) => x.name).take(24).join('  ')),
            _fact(
              l.toolsLoudness,
              s.uiDigits(
                '${a.lufs.toStringAsFixed(1)} LUFS · ${l.toolsPeak} ${a.peakDb.toStringAsFixed(1)} dB · ${l.toolsTruePeak} ${a.truePeakDb.toStringAsFixed(1)} dBTP',
              ),
            ),
            _fact(
              l.toolsClipping,
              clipped ? s.uiDigits(l.toolsClipped('${a.clippedSamples}', a.clipRegions.length)) : l.toolsNoClipping,
            ),
            const SizedBox(height: Sp.x2),
            Wrap(
              spacing: Sp.x2,
              runSpacing: Sp.x2,
              children: [
                Mm6Button(label: l.toolsUseTempo, onPressed: _busy || a.bpm <= 0 ? null : _useTempo),
                Mm6Button(label: l.toolsWriteChords, onPressed: _busy || a.chords.isEmpty ? null : _writeChords),
                Mm6Button(label: l.toolsRepair, onPressed: _busy || !clipped ? null : _repair),
              ],
            ),
          ],
          _heading(l.toolsToMidi),
          Wrap(
            spacing: Sp.x2,
            runSpacing: Sp.x2,
            children: [
              Mm6Button(label: l.toolsMidiMelody, onPressed: _busy ? null : () => _toMidi(0)),
              Mm6Button(label: l.toolsMidiChords, onPressed: _busy ? null : () => _toMidi(1)),
              Mm6Button(label: l.toolsMidiDrums, onPressed: _busy ? null : () => _toMidi(2)),
            ],
          ),
          _heading(l.toolsStems),
          Text(l.toolsStemsNote, style: t.xs.copyWith(color: c.text3)),
          const SizedBox(height: Sp.x2),
          Wrap(
            spacing: Sp.x3,
            runSpacing: Sp.x1,
            children: [
              for (final code in _stemCodes)
                Mm6Check(
                  label: stemName(l, code),
                  value: _stems.contains(code),
                  onChanged: (v) => setState(() => v ? _stems.add(code) : _stems.remove(code)),
                ),
            ],
          ),
          const SizedBox(height: Sp.x2),
          Row(
            children: [
              Mm6Button(label: l.toolsSeparate, primary: true, onPressed: _busy || _stems.isEmpty ? null : _separate),
              const SizedBox(width: Sp.x2),
              if (_poll != null) Mm6Button(label: l.toolsCancel, onPressed: _engine.separationCancel),
            ],
          ),
        ],
      ),
    );
  }
}
