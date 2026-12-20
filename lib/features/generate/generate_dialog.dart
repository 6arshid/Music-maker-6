import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/check.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/progress.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/music_theory.dart';
import '../../model/part_maker.dart';
import '../../model/project_notifier.dart';
import '../../model/sample_maker.dart';
import '../../services/reveal.dart';
import '../transport/transport_state.dart';
import 'generate_actions.dart';

/// Tools › Generate: a part for the song, or a sample from a description.
Future<void> showGenerateDialog(BuildContext context, {bool sample = false}) =>
    showMm6Dialog<void>(context, (_) => GenerateDialog(sample: sample));

class GenerateDialog extends ConsumerStatefulWidget {
  const GenerateDialog({super.key, this.sample = false});
  final bool sample;

  @override
  ConsumerState<GenerateDialog> createState() => _GenerateDialogState();
}

class _GenerateDialogState extends ConsumerState<GenerateDialog> {
  final _prompt = TextEditingController();
  late bool _sample = widget.sample;
  PartRole _role = PartRole.drums;
  late PartStyle _style = stylesOf(PartRole.drums).first;
  MusicKey _key = (tonic: 9, minor: true);
  (MusicKey, double)? _detected;
  double _energy = 0.5;
  int _octave = 0;
  String _range = '';
  int? _track;
  bool _audio = false;
  bool _writeChords = true;
  int _seed = 1;
  bool _busy = false;
  double? _progress;
  String? _status;
  bool _error = false;
  Object? _made;
  _Last? _last;

  // Sample mode.
  bool _oneShot = false;
  int _bars = 2;
  SampleIdea? _idea;
  String? _wav;

  @override
  void initState() {
    super.initState();
    final project = ref.read(projectProvider);
    _detected = keyOfProject(project);
    if (_detected != null) _key = _detected!.$1;
    final pic = pictureOf(project, barTicks: ref.read(transportProvider).ticksPerBar);
    final (style, energy) = autoMatch(pic, ref.read(transportProvider).tempo);
    _role = style.role;
    _style = style;
    _energy = energy;
  }

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  L10n get l => L10n.of(context);

  List<PartRange> _ranges() {
    final t = ref.read(transportProvider);
    return partRanges(
      l,
      ref.watch(projectProvider),
      barTicks: t.ticksPerBar,
      playhead: ref.read(playheadProvider).round(),
    );
  }

  void _readPrompt() {
    final text = _prompt.text.trim();
    if (text.isEmpty) return;
    if (_sample) {
      setState(() {
        _idea = parseSampleIdea(text, seed: _seed);
        _oneShot = _idea!.oneShot;
        _bars = _idea!.bars;
      });
      return;
    }
    final pp = PartPrompt.parse(text, role: _role);
    setState(() {
      if (pp.role != null) _role = pp.role!;
      _style = pp.style ?? (stylesOf(_role).contains(_style) ? _style : stylesOf(_role).first);
      if (pp.energy != null) _energy = pp.energy!;
      _octave = pp.octave;
      if (pp.bars != null) {
        final want = 'bars${pp.bars}';
        if (_ranges().any((r) => r.id == want)) _range = want;
      }
    });
  }

  void _match() {
    final project = ref.read(projectProvider);
    final t = ref.read(transportProvider);
    final pic = pictureOf(project, barTicks: t.ticksPerBar);
    final (style, energy) = autoMatch(pic, t.tempo, seed: _seed++);
    setState(() {
      _role = style.role;
      _style = style;
      _energy = energy;
      if (_detected != null) _key = _detected!.$1;
      _status = null;
    });
  }

  Future<void> _generate({bool again = false}) async {
    final ranges = _ranges();
    final range = ranges.firstWhere((r) => r.id == _range, orElse: () => ranges.first);
    final pn = ref.read(projectProvider.notifier);
    final last = _last;
    if (again && last != null && identical(ref.read(projectProvider), _made)) {
      pn.undo();
      _seed++;
    } else if (again) {
      _seed++;
    }
    final gen = Generator(ref.read, l);
    final project = ref.read(projectProvider);
    final (chords, fromTrack) = gen.chordsFor(project, _key, range.start, range.end, variant: _seed - 1);
    final r = PartRequest(
      style: _style,
      key: _key,
      start: range.start,
      end: range.end,
      barTicks: ref.read(transportProvider).ticksPerBar,
      chords: chords,
      seed: _seed,
      energy: _energy,
      octave: _octave,
    );
    setState(() {
      _busy = true;
      _progress = _audio ? 0 : null;
      _status = l.genWorking;
      _error = false;
    });
    try {
      final track = await gen.part(
        r,
        writeChords: !fromTrack && _writeChords,
        trackId: _track ?? (again ? last?.track : null),
        audio: _audio,
        onProgress: (x) => mounted ? setState(() => _progress = x) : null,
      );
      _made = ref.read(projectProvider);
      _last = _Last(track);
      if (mounted) {
        setState(() => _status = l.genDonePart('${roleName(l, _role)} · ${_style.name}', range.bars(r.barTicks)));
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _status = l.genFailed(e is GenerateException ? e.message : '$e');
          _error = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _makeSample() async {
    final idea = _idea != null && _idea!.oneShot == _oneShot && _idea!.bars == _bars
        ? _idea!
        : parseSampleIdea(_prompt.text, oneShot: _oneShot, bars: _bars, seed: _seed);
    setState(() {
      _idea = idea;
      _busy = true;
      _progress = 0;
      _status = l.genWorking;
      _error = false;
      _wav = null;
    });
    try {
      final (wav, _, _) = await Generator(
        ref.read,
        l,
      ).sample(idea, _key, seed: _seed, onProgress: (x) => mounted ? setState(() => _progress = x) : null);
      _seed++;
      if (mounted) {
        setState(() {
          _wav = wav;
          _status = l.genSampleSaved(p.basenameWithoutExtension(wav));
        });
      }
      await ref.read(engineApiProvider).previewSample(wav);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _status = l.genFailed(e is GenerateException ? e.message : '$e');
          _error = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addSample() async {
    final wav = _wav;
    if (wav == null) return;
    await Generator(ref.read, l).addSample(
      wav,
      oneShot: _idea?.oneShot ?? _oneShot,
      at:
          ref.read(playheadProvider).round() ~/
          ref.read(transportProvider).ticksPerBar *
          ref.read(transportProvider).ticksPerBar,
      name: p.basenameWithoutExtension(wav),
    );
  }

  Widget _row(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: Sp.x2),
    child: Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(label, style: context.type.sm.copyWith(color: context.colors.text2)),
        ),
        Expanded(
          child: Align(alignment: AlignmentDirectional.centerStart, child: child),
        ),
      ],
    ),
  );

  List<(MusicKey, String)> get _keys => [
    for (final minor in [false, true])
      for (var t = 0; t < 12; t++) ((tonic: t, minor: minor), musicKeyName((tonic: t, minor: minor))),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final transport = ref.watch(transportProvider);
    final project = ref.watch(projectProvider);
    final ranges = _ranges();
    if (!ranges.any((r) => r.id == _range)) _range = ranges.first.id;
    final tracks = project.arrangement.tracks;
    if (_track != null && !tracks.any((x) => x.id == _track)) _track = null;

    final keyRow = _row(
      l.genKey,
      Row(
        children: [
          Mm6Dropdown<MusicKey>(
            value: _key,
            width: 96,
            options: _keys,
            onChanged: _busy ? null : (k) => setState(() => _key = k),
          ),
          const SizedBox(width: Sp.x3),
          Flexible(
            child: Text(
              _detected == null ? l.genKeyGuess : l.genKeyDetected(musicKeyName(_detected!.$1)),
              overflow: TextOverflow.ellipsis,
              style: t.xs.copyWith(color: c.text3),
            ),
          ),
        ],
      ),
    );

    final partForm = <Widget>[
      _row(
        l.genRole,
        Mm6Segmented<PartRole>(
          options: [for (final r in PartRole.values) (r, roleName(l, r))],
          value: _role,
          onChanged: (r) => setState(() {
            _role = r;
            _style = stylesOf(r).first;
          }),
        ),
      ),
      _row(
        l.genStyle,
        Row(
          children: [
            Mm6Dropdown<PartStyle>(
              value: _style,
              width: 220,
              options: [for (final x in stylesOf(_role)) (x, x.name)],
              onChanged: _busy ? null : (x) => setState(() => _style = x),
            ),
            const SizedBox(width: Sp.x2),
            Mm6Button(label: l.genMatch, hint: l.genMatchHint, onPressed: _busy ? null : _match),
          ],
        ),
      ),
      keyRow,
      _row(
        l.genEnergy,
        Row(
          children: [
            Mm6Segmented<double>(
              options: [(0.25, l.genCalm), (0.5, l.genMedium), (0.85, l.genBusy)],
              value: _energy < 0.38 ? 0.25 : (_energy < 0.7 ? 0.5 : 0.85),
              onChanged: (x) => setState(() => _energy = x),
            ),
            const SizedBox(width: Sp.x4),
            Text(l.genRegister, style: t.sm.copyWith(color: c.text2)),
            const SizedBox(width: Sp.x2),
            Mm6Segmented<int>(
              options: [(-1, l.genLow), (0, l.genMid), (1, l.genHigh)],
              value: _octave,
              onChanged: (x) => setState(() => _octave = x),
            ),
          ],
        ),
      ),
      _row(
        l.genRange,
        Mm6Dropdown<String>(
          value: _range,
          width: 320,
          options: [for (final r in ranges) (r.id, s.uiDigits(r.label))],
          onChanged: _busy ? null : (x) => setState(() => _range = x),
        ),
      ),
      _row(
        l.genTarget,
        Mm6Dropdown<int>(
          value: _track ?? -1,
          width: 320,
          options: [(-1, l.genTargetNew), for (final x in tracks) (x.id, l.genTargetReplace(s.uiDigits(x.name)))],
          onChanged: _busy ? null : (x) => setState(() => _track = x < 0 ? null : x),
        ),
      ),
      _row(
        l.genOutput,
        Row(
          children: [
            Mm6Segmented<bool>(
              options: [(false, l.genOutputNotes), (true, l.genOutputAudio)],
              value: _audio,
              onChanged: (x) => setState(() => _audio = x),
            ),
            const SizedBox(width: Sp.x4),
            if (project.arrangement.chords.isEmpty)
              Flexible(
                child: Mm6Check(
                  label: l.genWriteChords,
                  value: _writeChords,
                  onChanged: (x) => setState(() => _writeChords = x),
                ),
              ),
          ],
        ),
      ),
    ];

    final sampleForm = <Widget>[
      _row(
        l.genKind,
        Row(
          children: [
            Mm6Segmented<bool>(
              options: [(true, l.genOneShot), (false, l.genLoop)],
              value: _oneShot,
              onChanged: (x) => setState(() => _oneShot = x),
            ),
            const SizedBox(width: Sp.x4),
            if (!_oneShot) ...[
              Text(l.genBars, style: t.sm.copyWith(color: c.text2)),
              const SizedBox(width: Sp.x2),
              Mm6Segmented<int>(
                options: [
                  for (final n in const [1, 2, 4, 8]) (n, s.uiDigits('$n')),
                ],
                value: _bars,
                onChanged: (x) => setState(() => _bars = x),
              ),
            ],
          ],
        ),
      ),
      keyRow,
      _row(
        '',
        Text(
          s.uiDigits(l.genTempoNote(transport.tempo.toStringAsFixed(transport.tempo % 1 == 0 ? 0 : 1))),
          style: t.xs.copyWith(color: c.text3),
        ),
      ),
      if (_idea != null) _row('', Text(l.genSound(_idea!.sound.name), style: t.sm.copyWith(color: c.text1))),
    ];

    return Mm6Dialog(
      title: l.genTitle,
      closeLabel: l.settingsClose,
      width: 640,
      top: Padding(
        padding: const EdgeInsets.only(bottom: Sp.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Mm6Segmented<bool>(
              options: [(false, l.genModePart), (true, l.genModeSample)],
              value: _sample,
              onChanged: (x) => setState(() {
                _sample = x;
                _status = null;
              }),
            ),
            const SizedBox(height: Sp.x2),
            Text(_sample ? l.genIntroSample : l.genIntroPart, style: t.sm.copyWith(color: c.text2)),
          ],
        ),
      ),
      bottom: Padding(
        padding: const EdgeInsets.only(top: Sp.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy && _progress != null) ...[Mm6LedProgress(value: _progress), const SizedBox(height: Sp.x2)],
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.x2),
                child: Text(s.uiDigits(_status!), style: t.sm.copyWith(color: _error ? c.recordText : c.text2)),
              ),
            Wrap(
              spacing: Sp.x2,
              runSpacing: Sp.x2,
              children: _sample
                  ? [
                      Mm6Button(label: l.genMakeSample, primary: true, onPressed: _busy ? null : _makeSample),
                      Mm6Button(
                        label: l.genListen,
                        onPressed: _wav == null || _busy
                            ? null
                            : () => ref.read(engineApiProvider).previewSample(_wav!),
                      ),
                      Mm6Button(label: l.genAddToSong, onPressed: _wav == null || _busy ? null : _addSample),
                      Mm6Button(label: l.genShowFile, onPressed: _wav == null ? null : () => revealInFolder(_wav!)),
                    ]
                  : [
                      Mm6Button(label: l.genGenerate, primary: true, onPressed: _busy ? null : _generate),
                      Mm6Button(
                        label: l.genAgain,
                        onPressed: _busy || _last == null ? null : () => _generate(again: true),
                      ),
                    ],
            ),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: Sp.x3),
            child: Row(
              children: [
                Expanded(
                  child: Mm6TextField(
                    controller: _prompt,
                    autofocus: true,
                    hintText: l.genPromptHint,
                    onSubmitted: (_) => _readPrompt(),
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(label: l.genPromptRead, onPressed: _busy ? null : _readPrompt),
              ],
            ),
          ),
          ...(_sample ? sampleForm : partForm),
        ],
      ),
    );
  }
}

class _Last {
  const _Last(this.track);
  final int? track;
}
