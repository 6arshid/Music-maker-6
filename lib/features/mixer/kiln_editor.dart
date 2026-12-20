import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/amp_tone.dart';
import '../../model/amp_tone_edit.dart';
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart';
import '../mixing/mix_actions.dart';
import '../project/render_song.dart';
import 'fx_editors.dart';

/// The amp modeler: its model file, its knobs, and a tone from words or
/// from a reference recording.
class KilnEditor extends ConsumerStatefulWidget {
  const KilnEditor({super.key, required this.insert, required this.effectId});
  final int insert;
  final int effectId;

  @override
  ConsumerState<KilnEditor> createState() => _KilnEditorState();
}

class _KilnEditorState extends ConsumerState<KilnEditor> {
  final _words = TextEditingController();

  /// What the last tone action did.
  String? _note;
  bool _noteIsProblem = false;
  bool _matching = false;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _say(String? text, {bool problem = false}) {
    if (mounted) {
      setState(() {
        _note = text;
        _noteIsProblem = problem;
      });
    }
  }

  Future<void> _load() async {
    final l = L10n.of(context);
    final fx = ref.read(projectProvider).mixer.effect(widget.effectId);
    final path = await ref.read(openFileDialogProvider)(
      FileKind(l.kilnFileKind, const ['nam']),
      initialDirectory: fx?.file == null ? null : p.dirname(fx!.file!),
    );
    if (path == null || !mounted) return;
    ref.read(projectProvider.notifier).setEffectFile(widget.effectId, path);
  }

  void _tone(String text) {
    final l = L10n.of(context);
    final tone = ampToneFromWords(text);
    if (tone.isEmpty) return _say(l.kilnToneUnknown, problem: true);
    var result = AmpToneResult.nothing;
    ref.read(projectProvider.notifier).edit(l.histAmpTone, (q) {
      final (next, r) = withAmpTone(q, widget.effectId, tone);
      result = r;
      return next;
    });
    _say(
      result == AmpToneResult.noRoomForEq ? l.kilnNoRoom : l.kilnToneDone(tone.heard.join(', ')),
      problem: result == AmpToneResult.noRoomForEq,
    );
  }

  Future<void> _match() async {
    final l = L10n.of(context);
    final path = await ref.read(openFileDialogProvider)(FileKind(l.fileKindAudio, audioExtensions));
    if (path == null || !mounted) return;
    setState(() => _matching = true);
    _say(l.kilnMatching);
    try {
      final tone = await Mixing(ref.read, l).matchReference(widget.insert, path);
      if (!mounted) return;
      if (tone.isEmpty) return _say(l.kilnMatchNothing, problem: true);
      var result = AmpToneResult.nothing;
      ref.read(projectProvider.notifier).edit(l.histAmpTone, (q) {
        final (next, r) = withAmpTone(q, widget.effectId, tone, addEq: true);
        result = r;
        return next;
      });
      _say(
        result == AmpToneResult.noRoomForEq ? l.kilnNoRoom : l.kilnMatchDone,
        problem: result == AmpToneResult.noRoomForEq,
      );
    } on EngineException catch (e) {
      _say(l.kilnMatchFailed(e.message), problem: true);
    } on RenderException catch (e) {
      _say(l.kilnMatchFailed(e.message), problem: true);
    } finally {
      if (mounted) setState(() => _matching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final file = ref.watch(projectProvider.select((q) => q.mixer.effect(widget.effectId)?.file));
    final sync = ref.watch(engineSyncProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Sp.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<Map<int, KilnLoad>>(
                  valueListenable: sync.kilns,
                  builder: (context, kilns, _) {
                    final load = kilns[widget.effectId];
                    final name = file == null ? '' : p.basenameWithoutExtension(file);
                    final (text, problem) = switch ((file, load)) {
                      (null, _) => (l.kilnBuiltin, false),
                      (_, KilnLoad(problem: final String why)) => (l.kilnProblem(name, why), true),
                      (_, KilnLoad(info: final info?)) => (
                        [
                          l.kilnModel(
                            info.name,
                            info.architecture,
                            s.uiDigits((info.sampleRate / 1000).toStringAsFixed(info.sampleRate % 1000 == 0 ? 0 : 1)),
                          ),
                          if (info.resampled) l.kilnResampled,
                        ].join(' · '),
                        false,
                      ),
                      _ => (l.kilnLoading(name), false),
                    };
                    return Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.sm.copyWith(color: problem ? c.recordText : c.text2),
                    );
                  },
                ),
              ),
              const SizedBox(width: Sp.x2),
              Mm6Button(label: l.kilnLoadModel, dense: true, onPressed: _load),
              if (file != null) ...[
                const SizedBox(width: Sp.x1),
                Mm6Button(
                  label: l.kilnClearModel,
                  dense: true,
                  onPressed: () => ref.read(projectProvider.notifier).setEffectFile(widget.effectId, null),
                ),
              ],
            ],
          ),
          const SizedBox(height: Sp.x3),
          FxControlGrid(effectId: widget.effectId),
          const SizedBox(height: Sp.x3),
          Container(height: 1, color: c.hairline),
          const SizedBox(height: Sp.x2),
          Row(
            children: [
              Text(l.kilnTone, style: t.sm.copyWith(color: c.text3)),
              const SizedBox(width: Sp.x2),
              Expanded(
                child: Mm6TextField(
                  controller: _words,
                  hintText: l.kilnToneHint,
                  semanticLabel: l.kilnTone,
                  onSubmitted: _tone,
                ),
              ),
              const SizedBox(width: Sp.x1),
              Mm6Button(label: l.kilnToneApply, dense: true, onPressed: () => _tone(_words.text)),
              const SizedBox(width: Sp.x1),
              Mm6Button(label: l.kilnMatch, dense: true, onPressed: _matching ? null : _match),
            ],
          ),
          if (_note != null) ...[
            const SizedBox(height: Sp.x2),
            Text(_note!, style: t.sm.copyWith(color: _noteIsProblem ? c.recordText : c.text3)),
          ],
        ],
      ),
    );
  }
}
