import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/bidi.dart';
import '../../core/fs.dart';
import '../../core/notice.dart';
import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/download.dart';
import '../../services/file_dialogs.dart';
import '../../services/reveal.dart';
import '../mixer/mixer_state.dart';
import '../settings/settings_dialog.dart';
import '../transport/transport_state.dart';
import 'document.dart';
import 'export_options.dart';

/// File › Export audio: what to render, the formats, the options and
/// where to write; then the engine's progress; then what was written.
Future<void> showExportDialog(BuildContext context) => showMm6Dialog<void>(context, (_) => const ExportDialog());

class ExportDialog extends ConsumerStatefulWidget {
  const ExportDialog({super.key});

  @override
  ConsumerState<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends ConsumerState<ExportDialog> {
  late final EngineApi _engine = ref.read(engineApiProvider);
  late ExportRange _range;
  late final TextEditingController _name;
  late String _folder;
  String? _problem;

  /// Set once the export started: the latest status from the engine.
  ExportStatus? _status;
  Timer? _poll;
  bool _starting = false;

  bool get _running {
    final s = _status;
    if (_starting) return true;
    if (s == null) return false;
    return s.phase == ExportPhase.rendering || s.phase == ExportPhase.tail || s.phase == ExportPhase.encoding;
  }

  @override
  void initState() {
    super.initState();
    final project = ref.read(projectProvider);
    final songMode = ref.read(transportProvider).songMode;
    _range = songHasClips(project) && songMode ? ExportRange.song : ExportRange.pattern;
    final doc = ref.read(documentProvider);
    _name = TextEditingController(text: doc.name ?? '');
    final saved = ref.read(exportOptionsProvider).folder;
    _folder = saved != null && fs.directory(saved).existsSync()
        ? saved
        : (doc.path != null ? p.dirname(doc.path!) : ref.read(appDirsProvider).exports);
  }

  bool _named = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // An untitled project exports as "Untitled".
    if (!_named) {
      _named = true;
      if (_name.text.isEmpty) _name.text = L10n.of(context).docUntitled;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    // Closing the window while it renders stops the export.
    if (_running) _engine.exportCancel();
    _name.dispose();
    super.dispose();
  }

  ExportOptions get _o => ref.read(exportOptionsProvider);
  void _set(ExportOptions o) {
    ref.read(exportOptionsProvider.notifier).set(o);
    setState(() => _problem = null);
  }

  bool get _mp3Available => ref.read(ffmpegProvider).value != null;

  String get _baseName => safeFileName(_name.text);

  /// The range the dialog shows: the pattern when the playlist is empty,
  /// the whole song when the loop range is gone.
  ExportRange _effectiveRange(Project project) {
    if (!songHasClips(project)) return ExportRange.pattern;
    if (_range == ExportRange.loop && !project.arrangement.hasLoopRange) return ExportRange.song;
    return _range;
  }

  /// Mix and stems as (path without extension, label for the list).
  List<String> _bases(L10n l, AppSettings s) {
    final project = ref.read(projectProvider);
    final base = p.join(_folder, _baseName);
    return [
      base,
      if (_o.stems)
        for (final i in usedInserts(project)) stemBase(base, i, insertName(l, s, project.mixer[i], i)),
    ];
  }

  List<String> _files(L10n l, AppSettings s) {
    final exts = {for (final f in _o.formats(mp3Available: _mp3Available)) _extension(f)};
    return [
      for (final b in _bases(l, s))
        for (final e in exts) '$b.$e',
    ];
  }

  static String _extension(ExportFormat f) => switch (f) {
    ExportFormat.wav16 || ExportFormat.wav24 || ExportFormat.wav32F => 'wav',
    ExportFormat.flac16 || ExportFormat.flac24 => 'flac',
    ExportFormat.mp3 => 'mp3',
  };

  Future<void> _chooseFolder() async {
    final picked = await ref.read(folderDialogProvider)(initialDirectory: _folder);
    if (picked != null && mounted) setState(() => _folder = picked);
  }

  Future<void> _start() async {
    final l = L10n.of(context);
    final s = ref.read(settingsProvider);
    final engine = _engine;
    final o = _o;
    final formats = o.formats(mp3Available: _mp3Available);
    final project = ref.read(projectProvider);
    final range = _effectiveRange(project);
    final problem = engine.info == null
        ? l.exportEngineMissing
        : formats.isEmpty
        ? l.exportNoFormat
        : _baseName.isEmpty
        ? l.exportNoName
        : null;
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    final existing = [
      for (final f in _files(l, s))
        if (fs.file(f).existsSync()) p.basename(f),
    ];
    if (existing.isNotEmpty) {
      final names = existing.length <= 4
          ? existing.join(', ')
          : l.exportMoreFiles(existing.take(3).join(', '), s.uiDigits('${existing.length - 3}'));
      final ok = await showConfirmDialog(
        context,
        title: l.exportReplaceTitle,
        message: l.exportReplaceMessage(names),
        okLabel: l.docReplace,
        cancelLabel: l.dialogCancel,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _starting = true;
      _problem = null;
    });
    // The export renders the project as the engine has it: stop playback
    // and let the last changes and stretched clips arrive first.
    final transport = ref.read(transportProvider.notifier);
    if (ref.read(transportProvider).playing) transport.stop();
    final sync = ref.read(engineSyncProvider);
    for (var i = 0; i < 300 && !sync.settled; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
    }
    try {
      fs.directory(_folder).createSync(recursive: true);
    } on FileSystemException catch (e) {
      setState(() {
        _starting = false;
        _problem = l.exportFailed(e.message);
      });
      return;
    }
    final song = ref.read(transportProvider.notifier).song;
    final (start, end) = rangeTicks(project, song, range);
    final bases = _bases(l, s);
    final stems = o.stems ? usedInserts(project) : const <int>[];
    final job = ExportJob(
      sampleRate: o.sampleRate,
      songMode: range != ExportRange.pattern,
      startTicks: start.toDouble(),
      endTicks: end.toDouble(),
      loops: o.loops,
      tail: o.tail,
      normalize: o.normalize,
      formats: formats,
      mp3Kbps: o.mp3Kbps,
      ffmpeg: ref.read(ffmpegProvider).value,
      mixPath: bases.first,
      stems: [for (var k = 0; k < stems.length; k++) ExportStem(insert: stems[k], path: bases[k + 1])],
      title: _name.text.trim(),
    );
    try {
      engine.exportStart(job);
    } on Exception catch (e) {
      setState(() {
        _starting = false;
        _problem = l.exportFailed(e is EngineException ? e.message : '$e');
      });
      return;
    }
    ref.read(exportOptionsProvider.notifier).set(o.copyWith(folder: _folder));
    setState(() {
      _starting = false;
      _status = engine.exportStatus();
    });
    _poll = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  void _tick() {
    if (!mounted) return;
    final st = _engine.exportStatus();
    setState(() => _status = st);
    if (st.phase == ExportPhase.done || st.phase == ExportPhase.failed || st.phase == ExportPhase.cancelled) {
      _poll?.cancel();
      _poll = null;
      final l = L10n.of(context);
      if (st.phase == ExportPhase.done && st.files.isNotEmpty) {
        // A web page keeps them in the browser: they go to its downloads.
        if (onWeb) unawaited(downloadFiles(st.files));
        ref.read(appNoticeProvider.notifier).show(l.exportNotice(p.basename(st.files.first)));
      } else if (st.phase == ExportPhase.cancelled) {
        ref.read(appNoticeProvider.notifier).show(l.exportCancelled);
        // After the rebuild that lets the dialog close.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
      }
    }
  }

  void _cancel() => _engine.exportCancel();

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final status = _status;
    final Widget body;
    if (status == null || _starting) {
      body = _setup(context, l);
    } else if (status.phase == ExportPhase.done) {
      body = _done(context, l, status);
    } else if (status.phase == ExportPhase.failed) {
      body = _failed(context, l, status);
    } else {
      body = _progress(context, l, status);
    }
    return PopScope(
      canPop: !_running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Mm6Dialog(
        title: l.exportTitle,
        closeLabel: _running ? l.dialogCancel : l.exportClose,
        width: 600,
        child: body,
      ),
    );
  }

  // ---- setup ----------------------------------------------------------------

  Widget _setup(BuildContext context, L10n l) {
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final o = ref.watch(exportOptionsProvider);
    final project = ref.watch(projectProvider);
    ref.watch(transportProvider.select((x) => (x.tempo, x.beatsPerBar, x.beatUnit)));
    final ffmpeg = ref.watch(ffmpegProvider);
    final mp3Available = ffmpeg.value != null;
    final hasSong = songHasClips(project);
    final settings = ref.read(transportProvider.notifier).song;
    final range = _effectiveRange(project);
    final secs = exportSeconds(project, settings, range, o.loops);
    final files = _files(l, s);
    final stemCount = usedInserts(project).length;
    String digits(Object v) => s.uiDigits('$v');

    Widget formatRow(String name, bool on, ValueChanged<bool>? toggle, Widget choices) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.x1),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Mm6Button(label: name, selected: on, onPressed: toggle == null ? null : () => toggle(!on)),
          ),
          const SizedBox(width: Sp.x3),
          Flexible(
            child: Align(alignment: AlignmentDirectional.centerStart, child: choices),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x2, Sp.x4, Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSection(number: 1, title: l.exportSectionRange),
          Wrap(
            spacing: Sp.x2,
            runSpacing: Sp.x2,
            children: [
              Mm6Segmented<ExportRange>(
                options: [
                  if (hasSong) (ExportRange.song, l.exportWholeSong),
                  if (hasSong && project.arrangement.hasLoopRange) (ExportRange.loop, l.exportLoopRange),
                  (ExportRange.pattern, l.exportPattern(project.pattern.name)),
                ],
                value: range,
                onChanged: (r) => setState(() {
                  _range = r;
                  _problem = null;
                }),
              ),
              if (range == ExportRange.pattern)
                Mm6Segmented<int>(
                  hint: l.exportRepeats,
                  options: [for (final n in ExportOptions.loopChoices) (n, l.exportTimes(digits(n)))],
                  value: o.loops,
                  onChanged: (n) => _set(o.copyWith(loops: n)),
                ),
            ],
          ),
          const SizedBox(height: Sp.x2),
          Text(
            o.tail ? l.exportLengthTail(digits(_clock(secs))) : l.exportLength(digits(_clock(secs))),
            style: t.sm.copyWith(color: c.text2),
          ),
          if (!hasSong) Text(l.exportEmptySong, style: t.sm.copyWith(color: c.text3)),
          SettingsSection(number: 2, title: l.exportSectionFormat),
          formatRow(
            'WAV',
            o.wav,
            (v) => _set(o.copyWith(wav: v)),
            Mm6Segmented<int>(
              options: [
                for (final b in ExportOptions.wavBitChoices)
                  (b, b == 32 ? l.exportBitsFloat(digits(b)) : l.exportBits(digits(b))),
              ],
              value: o.wavBits,
              onChanged: (b) => _set(o.copyWith(wav: true, wavBits: b)),
            ),
          ),
          formatRow(
            'FLAC',
            o.flac,
            (v) => _set(o.copyWith(flac: v)),
            Mm6Segmented<int>(
              options: [for (final b in ExportOptions.flacBitChoices) (b, l.exportBits(digits(b)))],
              value: o.flacBits,
              onChanged: (b) => _set(o.copyWith(flac: true, flacBits: b)),
            ),
          ),
          formatRow(
            'MP3',
            o.mp3 && mp3Available,
            mp3Available ? (v) => _set(o.copyWith(mp3: v)) : null,
            mp3Available
                ? Mm6Segmented<int>(
                    options: [for (final k in ExportOptions.kbpsChoices) (k, l.exportKbps(digits(k)))],
                    value: o.mp3Kbps,
                    onChanged: (k) => _set(o.copyWith(mp3: true, mp3Kbps: k)),
                  )
                : Text(
                    ffmpeg.isLoading ? l.exportMp3Checking : l.exportMp3Missing,
                    style: t.sm.copyWith(color: c.text3),
                  ),
          ),
          SettingsRow(
            label: l.exportSampleRate,
            child: Mm6Segmented<int>(
              options: [
                for (final r in ExportOptions.rateChoices)
                  (r, l.exportKhz(digits(r % 1000 == 0 ? '${r ~/ 1000}' : (r / 1000).toStringAsFixed(1)))),
              ],
              value: o.sampleRate,
              onChanged: (r) => _set(o.copyWith(sampleRate: r)),
            ),
          ),
          SettingsSection(number: 3, title: l.exportSectionOptions),
          Wrap(
            spacing: Sp.x2,
            runSpacing: Sp.x2,
            children: [
              Mm6Button(
                label: l.exportNormalize,
                hint: l.exportNormalizeHint,
                selected: o.normalize,
                onPressed: () => _set(o.copyWith(normalize: !o.normalize)),
              ),
              Mm6Button(
                label: l.exportTail,
                hint: l.exportTailHint,
                selected: o.tail,
                onPressed: () => _set(o.copyWith(tail: !o.tail)),
              ),
              Mm6Button(
                label: l.exportStems,
                hint: l.exportStemsHint(digits(stemCount)),
                selected: o.stems,
                onPressed: stemCount == 0 ? null : () => _set(o.copyWith(stems: !o.stems)),
              ),
            ],
          ),
          if (o.stems)
            Padding(
              padding: const EdgeInsets.only(top: Sp.x2),
              child: Text(l.exportStemsHint(digits(stemCount)), style: t.sm.copyWith(color: c.text3)),
            ),
          SettingsSection(number: 4, title: l.exportSectionOutput),
          // A web page downloads the files: there is no folder to choose.
          if (!onWeb)
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(l.exportFolder, style: t.body.copyWith(color: c.text1)),
                ),
                Expanded(
                  child: Text(
                    _folder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: t.sm.copyWith(color: c.text2),
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(label: l.exportChooseFolder, onPressed: _chooseFolder),
              ],
            ),
          if (!onWeb) const SizedBox(height: Sp.x2),
          Row(
            children: [
              SizedBox(
                width: 96,
                child: Text(l.exportFileName, style: t.body.copyWith(color: c.text1)),
              ),
              Expanded(
                child: Mm6TextField(controller: _name, onSubmitted: (_) => _start()),
              ),
            ],
          ),
          const SizedBox(height: Sp.x2),
          if (files.isNotEmpty)
            Text(
              l.exportFiles(
                files.length <= 3
                    ? files.map(p.basename).join(', ')
                    : l.exportMoreFiles(files.take(2).map(p.basename).join(', '), digits(files.length - 2)),
              ),
              style: t.sm.copyWith(color: c.text3),
            ),
          if (_problem != null) ...[
            const SizedBox(height: Sp.x2),
            Text(_problem!, style: t.sm.copyWith(color: c.recordText)),
          ],
          const SizedBox(height: Sp.x4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Mm6Button(label: l.dialogCancel, onPressed: () => Navigator.of(context).maybePop()),
              const SizedBox(width: Sp.x2),
              Mm6Button(
                label: l.exportStart,
                primary: true,
                tone: Mm6ButtonTone.accent,
                onPressed: _starting ? null : _start,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- running ---------------------------------------------------------------

  Widget _progress(BuildContext context, L10n l, ExportStatus st) {
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final label = switch (st.phase) {
      ExportPhase.tail => l.exportRenderingTail,
      ExportPhase.encoding => l.exportEncoding,
      _ => l.exportRendering,
    };
    final pct = (st.progress * 100).clamp(0, 100).floor();
    return Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: t.body.copyWith(color: c.text1)),
              ),
              Text(s.uiDigits('$pct%'), style: t.mono(12).copyWith(color: c.text2)),
            ],
          ),
          const SizedBox(height: Sp.x2),
          _Bar(value: st.progress),
          const SizedBox(height: Sp.x4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [Mm6Button(label: l.dialogCancel, onPressed: _cancel)],
          ),
        ],
      ),
    );
  }

  Widget _done(BuildContext context, L10n l, ExportStatus st) {
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    String digits(Object v) => s.uiDigits('$v');
    final peak = st.peakDb <= -199 ? '−∞' : st.peakDb.toStringAsFixed(1).replaceFirst('-', '−');
    final gain = '${st.gainDb >= 0 ? '+' : '−'}${st.gainDb.abs().toStringAsFixed(1)}';
    return Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.exportDone, style: t.title.copyWith(color: c.text1)),
          const SizedBox(height: Sp.x2),
          Text(
            l.exportDoneSummary(digits(st.files.length), digits(_clock(st.seconds)), digits(peak)),
            style: t.body.copyWith(color: c.text2),
          ),
          if (st.gainDb.abs() >= 0.05) Text(l.exportGain(digits(gain)), style: t.sm.copyWith(color: c.text3)),
          if (st.clipped) ...[
            const SizedBox(height: Sp.x2),
            Text(l.exportClipped, style: t.sm.copyWith(color: c.recordText)),
          ],
          if (st.silent) ...[
            const SizedBox(height: Sp.x2),
            Text(l.exportSilent, style: t.sm.copyWith(color: c.recordText)),
          ],
          if (st.skippedPlugins.isNotEmpty) ...[
            const SizedBox(height: Sp.x2),
            Text(
              l.exportSkipped(st.skippedPlugins.map(ownDirection).join(', ')),
              style: t.sm.copyWith(color: c.recordText),
            ),
          ],
          const SizedBox(height: Sp.x3),
          for (final f in st.files.take(8))
            Text(
              p.basename(f),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
              style: t.sm.copyWith(color: c.text2),
            ),
          if (st.files.length > 8) Text('…', style: t.sm.copyWith(color: c.text3)),
          const SizedBox(height: Sp.x4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (st.files.isNotEmpty)
                onWeb
                    ? Mm6Button(label: l.webDownload, onPressed: () => downloadFiles(st.files))
                    : Mm6Button(
                        label: l.exportShowFolder,
                        onPressed: () => ref.read(revealFileProvider)(st.files.first),
                      ),
              const SizedBox(width: Sp.x2),
              Mm6Button(
                label: l.exportClose,
                primary: true,
                tone: Mm6ButtonTone.accent,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _failed(BuildContext context, L10n l, ExportStatus st) {
    final c = context.colors;
    final t = context.type;
    return Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.exportFailed(st.error ?? ''), style: t.body.copyWith(color: c.recordText)),
          const SizedBox(height: Sp.x4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [Mm6Button(label: l.exportClose, onPressed: () => Navigator.of(context).maybePop())],
          ),
        ],
      ),
    );
  }
}

/// m:ss (or h:mm:ss).
String _clock(double secs) {
  final total = secs.isFinite ? secs.round() : 0;
  final h = total ~/ 3600;
  final m = total ~/ 60 % 60;
  final sec = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

/// Flat progress bar: hairline frame, accent fill.
class _Bar extends StatelessWidget {
  const _Bar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      height: 8,
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: value.clamp(0.0, 1.0),
          child: Container(color: c.accent),
        ),
      ),
    );
  }
}
