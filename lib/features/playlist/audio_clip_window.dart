import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/digits.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart' show Mm6TextField;
import '../../design/knob.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/arrange_tools.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../settings/settings_dialog.dart' show SettingsSection;
import '../transport/transport_state.dart';
import '../workspace/window_frame.dart';
import '../workspace/windows_state.dart';
import 'waveform_cache.dart';

/// The width the editor is made for.
const double _width = 528;

/// Opens the window of an audio clip.
void openAudioClipWindow(WidgetRef ref, int clipId) => ref
    .read(windowsProvider.notifier)
    .open(
      WindowKind.audio,
      clipId,
      size: Size(_width + Sp.x4 * 2 + windowChrome.width, 376),
      min: AudioClipWindow.minSize,
    );

/// The window of an audio clip. It stays open while the song plays, so the
/// settings can be heard.
class AudioClipWindow extends ConsumerWidget {
  const AudioClipWindow({super.key, required this.place});

  static const minSize = Size(360, 200);

  final WindowPlace place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = place.window.id;
    final clip = ref.watch(projectProvider.select((p) => p.arrangement.clipById(id)));
    if (clip == null || !clip.isAudio) return const SizedBox.shrink();
    final l = L10n.of(context);
    return WindowFrame(
      place: place,
      min: minSize,
      label: '${l.plAudioTitle} · ${clip.name}',
      header: [
        const SizedBox(width: Sp.x1),
        WindowTitle(clip.name, detail: l.plAudioTitle),
      ],
      child: WindowScroll(
        width: _width,
        padding: const EdgeInsets.fromLTRB(Sp.x4, 0, Sp.x4, Sp.x4),
        child: AudioClipEditor(clipId: id),
      ),
    );
  }
}

/// Knob (0..1) ↔ gain in dB.
double knobToGainDb(double v) => minClipGainDb + v * (maxClipGainDb - minClipGainDb);
double gainDbToKnob(double db) => ((db - minClipGainDb) / (maxClipGainDb - minClipGainDb)).clamp(0.0, 1.0);

/// Knob (0..1) ↔ semitones, in tenths.
double knobToPitch(double v) => ((v * 2 - 1) * maxClipPitch * 10).round() / 10;
double pitchToKnob(double st) => ((st / maxClipPitch + 1) / 2).clamp(0.0, 1.0);

/// Knob (0..1) ↔ time ratio 0.25..4 (logarithmic, 1 in the middle).
double knobToRatio(double v) => math.pow(2, v * 4 - 2).toDouble();
double ratioToKnob(double r) => ((math.log(r.clamp(minTimeRatio, maxTimeRatio)) / math.ln2 + 2) / 4).clamp(0.0, 1.0);

/// Knob (0..1) ↔ fade ticks within [length] (cubic: short fades get room).
int knobToFade(double v, int length) => (v * v * v * length).round();
double fadeToKnob(int ticks, int length) =>
    length <= 0 ? 0 : math.pow((ticks / length).clamp(0.0, 1.0), 1 / 3).toDouble();

/// Gain, fades, pitch and time settings of one audio clip. Edits apply
/// live and are undoable.
class AudioClipEditor extends ConsumerStatefulWidget {
  const AudioClipEditor({super.key, required this.clipId});
  final int clipId;

  @override
  ConsumerState<AudioClipEditor> createState() => _AudioClipEditorState();
}

class _AudioClipEditorState extends ConsumerState<AudioClipEditor> {
  final _bpm = TextEditingController();
  double? _shownBpm;

  @override
  void dispose() {
    _bpm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final clip = ref.watch(projectProvider.select((p) => p.arrangement.clipById(widget.clipId)));
    if (clip == null || !clip.isAudio) return const SizedBox.shrink();
    final tempo = ref.watch(transportProvider.select((x) => x.tempo));
    final rendering = rendersAudio(ref.watch(renderingAudioProvider), clip.sampleId);
    final missing = ref.watch(missingSamplesProvider).contains(clip.sampleId);
    final info = ref.read(waveformCacheProvider).info(clip.sampleId!);
    final pn = ref.read(projectProvider.notifier);
    final id = clip.id;
    final msPerTick = 60000 / tempo / ppq;
    String fmt(double v, int digits) => s.uiDigits(v.toStringAsFixed(digits));
    final shownBpm = clip.sourceBpm > 0 ? clip.sourceBpm : tempo;
    if (_shownBpm != shownBpm) {
      _shownBpm = shownBpm;
      _bpm.text = fmt(shownBpm, shownBpm == shownBpm.roundToDouble() ? 0 : 2);
    }

    void set(String key, Clip Function(Clip) f) => pn.setClip(id, f, mergeKey: 'ac:$key:$id');
    void seal(double _) => pn.seal();

    Widget knob(
      String key,
      String label,
      double value,
      double def,
      ValueChanged<double> on,
      String Function(double) text, {
      bool bipolar = false,
    }) => SizedBox(
      width: 72,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Mm6Knob(
            value: value,
            defaultValue: def,
            size: 40,
            bipolar: bipolar,
            label: label,
            showLabel: false,
            valueText: text,
            onChanged: on,
            onChangeEnd: seal,
          ),
          const SizedBox(height: Sp.x1),
          Text(t.isPersian ? label : label.toUpperCase(), style: t.label.copyWith(color: c.text3, fontSize: 10)),
          Text(text(value), style: t.mono(10).copyWith(color: c.text2)),
        ],
      ),
    );

    String gainText(double v) {
      final db = knobToGainDb(v);
      return db <= minClipGainDb ? s.uiDigits('-∞ ${l.plUnitDb}') : '${fmt(db, 1)} ${l.plUnitDb}';
    }

    String pitchText(double v) {
      final st = knobToPitch(v);
      return '${st > 0 ? '+' : ''}${fmt(st, 1)} ${l.plUnitSemitones}';
    }

    String fadeText(double v) => '${fmt(knobToFade(v, clip.length) * msPerTick, 0)} ${l.plUnitMs}';

    void setPitch(double v) => set('pitch', (x) => x.copyWith(pitch: knobToPitch(v)));

    void setRatio(double v) => set(
      'ratio',
      (x) => x.copyWith(timeRatio: knobToRatio(v), mode: x.mode == StretchMode.off ? StretchMode.stretch : x.mode),
    );

    void toggleTempoLock() => pn.setClip(
      id,
      (x) => x.tempoLocked
          ? x.copyWith(sourceBpm: 0)
          : x.copyWith(sourceBpm: tempo, mode: x.mode == StretchMode.off ? StretchMode.stretch : x.mode),
    );

    void submitBpm(String text) {
      final bpm = double.tryParse(Digits.toLatin(text).replaceAll(',', '.').replaceAll('٫', '.'));
      if (bpm == null || bpm < TransportState.minTempo || bpm > 999) {
        setState(() => _shownBpm = null);
        return;
      }
      pn.setClip(id, (x) => x.copyWith(sourceBpm: bpm, mode: x.mode == StretchMode.off ? StretchMode.stretch : x.mode));
    }

    final fileLine = info == null
        ? l.plAudioMissing
        : l.plAudioInfo(s.uiDigits('${info.sampleRate}'), s.uiDigits('${info.channels}'), fmt(info.durationSecs, 2));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(number: 1, title: l.plAudioFile),
        Text(
          missing ? l.plAudioMissing : fileLine,
          style: t.sm.copyWith(color: missing || info == null ? c.recordText : c.text3),
        ),
        SettingsSection(number: 2, title: l.plAudioGain),
        Wrap(
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          children: [
            knob(
              'gain',
              l.plAudioGain,
              gainDbToKnob(clip.gainDb),
              gainDbToKnob(0),
              (v) => set('gain', (x) => x.copyWith(gainDb: knobToGainDb(v))),
              gainText,
            ),
            knob(
              'fadeIn',
              l.plAudioFadeIn,
              fadeToKnob(clip.fadeIn, clip.length),
              0,
              (v) => set(
                'fadeIn',
                (x) => x.copyWith(fadeIn: math.max(0, math.min(knobToFade(v, x.length), x.length - x.fadeOut))),
              ),
              fadeText,
            ),
            knob(
              'fadeOut',
              l.plAudioFadeOut,
              fadeToKnob(clip.fadeOut, clip.length),
              0,
              (v) => set(
                'fadeOut',
                (x) => x.copyWith(fadeOut: math.max(0, math.min(knobToFade(v, x.length), x.length - x.fadeIn))),
              ),
              fadeText,
            ),
            knob('pitch', l.plAudioPitch, pitchToKnob(clip.pitch), 0.5, setPitch, pitchText, bipolar: true),
            knob('ratio', l.plAudioRatio, ratioToKnob(clip.timeRatio), 0.5, setRatio, (v) {
              return s.uiDigits('×${knobToRatio(v).toStringAsFixed(2)}');
            }),
          ],
        ),
        SettingsSection(number: 3, title: l.plAudioMode),
        Row(
          children: [
            Mm6Segmented<StretchMode>(
              options: [
                (StretchMode.off, l.plModeOff),
                (StretchMode.resample, l.plModeResample),
                (StretchMode.stretch, l.plModeStretch),
              ],
              value: clip.mode,
              hint: l.plModeHint,
              onChanged: (m) => pn.setClip(id, (x) => x.copyWith(mode: m)),
            ),
          ],
        ),
        const SizedBox(height: Sp.x3),
        Wrap(
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Mm6Button(
              label: l.plAudioTempoLock,
              selected: clip.tempoLocked,
              hint: l.plAudioTempoLockHint,
              onPressed: toggleTempoLock,
            ),
            Text(l.plAudioSourceBpm, style: t.sm.copyWith(color: clip.tempoLocked ? c.text2 : c.text3)),
            Mm6TextField(controller: _bpm, width: 72, onSubmitted: submitBpm),
            Text(l.plUnitBpm, style: t.mono(11).copyWith(color: c.text3)),
          ],
        ),
        const SizedBox(height: Sp.x3),
        Row(
          children: [
            Mm6Button(
              label: l.plAudioNaturalLength,
              hint: l.plAudioNaturalLengthHint,
              onPressed: info == null
                  ? null
                  : () => pn.setClip(id, (x) => setEnd(x, x.start + naturalAudioLength(x, info.durationSecs, tempo))),
            ),
            const SizedBox(width: Sp.x2),
            Mm6Button(
              label: l.plAudioReset,
              onPressed: () => pn.setClip(
                id,
                (x) => x.copyWith(
                  gainDb: 0,
                  pitch: 0,
                  mode: StretchMode.off,
                  timeRatio: 1,
                  sourceBpm: 0,
                  fadeIn: 0,
                  fadeOut: 0,
                ),
              ),
            ),
            const Spacer(),
            if (rendering) Text(l.plAudioRendering, style: t.sm.copyWith(color: c.accentText)),
          ],
        ),
      ],
    );
  }
}
