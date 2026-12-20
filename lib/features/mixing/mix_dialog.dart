import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/progress.dart';
import '../../l10n/app_localizations.dart';
import '../../model/automix.dart';
import '../../model/mastering.dart';
import '../../model/project.dart';
import '../project/render_song.dart';
import 'mix_actions.dart';

/// Tools › Mix and master.
Future<void> showMixDialog(BuildContext context) => showMm6Dialog<void>(context, (_) => const MixDialog());

String mixRoleName(L10n l, MixRole r) => switch (r) {
  MixRole.kick => l.mixRoleKick,
  MixRole.snare => l.mixRoleSnare,
  MixRole.hats => l.mixRoleHats,
  MixRole.perc => l.mixRolePerc,
  MixRole.drums => l.mixRoleDrums,
  MixRole.bass => l.mixRoleBass,
  MixRole.keys => l.mixRoleKeys,
  MixRole.pad => l.mixRolePad,
  MixRole.lead => l.mixRoleLead,
  MixRole.vocal => l.mixRoleVocal,
  MixRole.audio => l.mixRoleAudio,
};

String masterTargetName(L10n l, MasterTarget t) => switch (t.id) {
  'loud' => l.masterTargetLoud,
  'club' => l.masterTargetClub,
  'podcast' => l.masterTargetPodcast,
  'dynamic' => l.masterTargetDynamic,
  _ => l.masterTargetStreaming,
};

class MixDialog extends ConsumerStatefulWidget {
  const MixDialog({super.key});

  @override
  ConsumerState<MixDialog> createState() => _MixDialogState();
}

class _MixDialogState extends ConsumerState<MixDialog> {
  MixStyle _style = mixStyles.first;
  MasterStyle _master = masterStyles.first;
  MasterTarget _target = masterTargets.first;
  bool _busy = false;
  double? _progress;
  List<String> _lines = const [];
  bool _error = false;

  String _n(double v) => v.toStringAsFixed(1);

  Future<void> _run(Future<List<String>> Function(Mixing m) work) async {
    final l = L10n.of(context);
    setState(() {
      _busy = true;
      _progress = 0;
      _lines = [l.mixWorking];
      _error = false;
    });
    try {
      final lines = await work(Mixing(ref.read, l));
      if (mounted) setState(() => _lines = lines);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _lines = [e is MixException || e is RenderException ? '$e' : l.genFailed('$e')];
          _error = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _progressed(double x) {
    if (mounted) setState(() => _progress = x);
  }

  Future<void> _mix() => _run((m) async {
    final l = m.l;
    final r = await m.autoMix(_style, onProgress: _progressed);
    return [
      l.mixDone(r.lines.length),
      if (!r.measured) l.mixNotMeasured,
      for (final x in r.lines)
        l.mixLine(x.name, mixRoleName(l, x.role), x.measured == null ? '–' : _n(x.measured!), _n(x.target)),
    ];
  });

  Future<void> _masterIt() => _run((m) async {
    final r = await m.master(_master, _target, onProgress: _progressed);
    return [m.l.masterDone(_n(r.lufs), _n(r.truePeak))];
  });

  List<Clip> _clipped = const [];

  Future<void> _check() => _run((m) async {
    final l = m.l;
    final r = await m.checkClipping(onProgress: _progressed);
    if (mounted) setState(() => _clipped = [for (final (c, _) in r.clips) c]);
    final mix = r.mix;
    return [
      if (mix == null)
        l.clipCheckNoMix
      else if (mix.truePeakDb > -0.1)
        l.clipCheckMixClips(_n(mix.truePeakDb))
      else
        l.clipCheckMixOk(_n(mix.truePeakDb)),
      if (r.clips.isEmpty) l.clipCheckFilesOk else l.clipCheckFiles(r.clips.length),
      for (final (c, n) in r.clips) '${c.name}: $n',
    ];
  });

  Future<void> _repairAll() => _run((m) async {
    final n = await m.repairClips(_clipped);
    if (mounted) setState(() => _clipped = const []);
    return [m.l.clipCheckRepaired(n)];
  });

  Widget _row(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: Sp.x2),
    child: Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(label, style: context.type.sm.copyWith(color: context.colors.text2)),
        ),
        child,
      ],
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: Sp.x2, bottom: Sp.x2),
    child: Text(text, style: context.type.title.copyWith(color: context.colors.text1)),
  );

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    return Mm6Dialog(
      title: l.mixTitle,
      closeLabel: l.settingsClose,
      width: 600,
      top: Padding(
        padding: const EdgeInsets.only(bottom: Sp.x2),
        child: Text(l.mixIntro, style: t.sm.copyWith(color: c.text2)),
      ),
      bottom: Padding(
        padding: const EdgeInsets.only(top: Sp.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) Mm6LedProgress(value: _progress),
            const SizedBox(height: Sp.x2),
            SizedBox(
              height: 150,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, line) in _lines.indexed)
                      Text(
                        s.uiDigits(line),
                        style: (i == 0 ? t.sm : t.xs).copyWith(
                          color: _error ? c.recordText : (i == 0 ? c.text1 : c.text2),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(l.mixAuto),
          _row(
            l.mixStyle,
            Row(
              children: [
                Mm6Dropdown<MixStyle>(
                  value: _style,
                  width: 200,
                  options: [for (final x in mixStyles) (x, x.name)],
                  onChanged: _busy ? null : (x) => setState(() => _style = x),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(label: l.mixRun, primary: true, onPressed: _busy ? null : _mix),
              ],
            ),
          ),
          _heading(l.clipCheckTitle),
          Wrap(
            spacing: Sp.x2,
            runSpacing: Sp.x2,
            children: [
              Mm6Button(label: l.clipCheckRun, onPressed: _busy ? null : _check),
              Mm6Button(label: l.clipCheckRepair, onPressed: _busy || _clipped.isEmpty ? null : _repairAll),
            ],
          ),
          _heading(l.masterTitle),
          _row(
            l.masterStyle,
            Mm6Dropdown<MasterStyle>(
              value: _master,
              width: 200,
              options: [for (final x in masterStyles) (x, x.name)],
              onChanged: _busy ? null : (x) => setState(() => _master = x),
            ),
          ),
          _row(
            l.masterTarget,
            Row(
              children: [
                Mm6Dropdown<MasterTarget>(
                  value: _target,
                  width: 200,
                  options: [for (final x in masterTargets) (x, masterTargetName(l, x))],
                  onChanged: _busy ? null : (x) => setState(() => _target = x),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(label: l.masterRun, primary: true, onPressed: _busy ? null : _masterIt),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
