import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/units.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../automation/auto_control.dart';
import '../settings/settings_dialog.dart' show SettingsSection;
import 'channel_rack.dart';

Future<void> showChannelSettings(BuildContext context, int channelId) =>
    showMm6Dialog<void>(context, (_) => ChannelSettingsDialog(channelId: channelId));

const _noteNames = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

/// MIDI key → "C4" (key 60 = C4).
String noteName(int key) => '${_noteNames[key % 12]}${key ~/ 12 - 1}';

/// Envelope knob (0..1) ↔ seconds (0..5 s, cubic so short times get room).
double knobToSeconds(double v) => 5 * v * v * v;
double secondsToKnob(double s) => math.pow((s / 5).clamp(0.0, 1.0), 1 / 3).toDouble();

/// Cutoff knob (0..1) ↔ Hz (20 Hz..20 kHz, logarithmic).
double knobToHz(double v) => 20 * math.pow(1000, v).toDouble();
double hzToKnob(double hz) => (math.log(hz.clamp(20, 20000) / 20) / math.log(1000)).clamp(0.0, 1.0);

String secondsText(AppSettings s, double sec) {
  final ms = (sec * 1000).round();
  return s.uiDigits(ms < 1000 ? '$ms ms' : '${fixedBy(sec, (_) => 2)} s');
}

String hzText(AppSettings s, double hz) =>
    s.uiDigits(hz.round() < 1000 ? '${hz.round()} Hz' : '${fixedBy(hz / 1000, (size) => size < 10 ? 2 : 1)} kHz');

/// Sampler channel settings: sample, playback, envelope, filter, mix.
/// Edits apply live and are undoable like any other edit.
class ChannelSettingsDialog extends ConsumerWidget {
  const ChannelSettingsDialog({super.key, required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final ch = ref.watch(projectProvider.select((p) => p.channelById(channelId)));
    if (ch == null) {
      // Deleted (e.g. by undo) while open.
      return Mm6Dialog(title: l.chSettings, closeLabel: l.dialogOk, child: const SizedBox(height: 40));
    }
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final p = ch.params;
    final id = ch.id;
    void set(String key, ChannelParams Function(ChannelParams) f) => pn.setParams(id, f, mergeKey: 'cs:$key:$id');
    void sealEdit(double _) => pn.seal();

    /// [key] is also the automation field (`ch:<id>:<key>`).
    Widget knob(
      String key,
      String label,
      double value,
      double def,
      ValueChanged<double> on,
      String Function(double) text, {
      bool bipolar = false,
    }) => AutoControl(
      target: channelTarget(id, key),
      name: '${ch.name} · $label',
      value: value,
      onChanged: on,
      onChangeEnd: sealEdit,
      builder: (context, b) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Mm6Knob(
            value: b.value,
            automated: b.automated,
            defaultValue: def,
            size: 40,
            bipolar: bipolar,
            label: label,
            showLabel: false,
            valueText: text,
            onChanged: b.onChanged,
            onChangeEnd: b.onChangeEnd,
          ),
          const SizedBox(height: Sp.x1),
          Text(
            context.type.isPersian ? label : label.toUpperCase(),
            style: context.type.label.copyWith(color: context.colors.text3, fontSize: 10),
          ),
          Text(text(b.value), style: context.type.mono(10).copyWith(color: context.colors.text2)),
        ],
      ),
    );

    return Mm6Dialog(
      title: l.chSettingsTitle(ch.name),
      closeLabel: l.dialogOk,
      width: 620,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x4, 0, Sp.x4, Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSection(number: 1, title: l.csSample),
            _SampleSection(channel: ch),
            SettingsSection(number: 2, title: l.csPlayback),
            Wrap(
              spacing: Sp.x2,
              runSpacing: Sp.x2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Mm6Button(
                  label: l.csOneShot,
                  selected: p.oneShot,
                  hint: l.csOneShotHint,
                  onPressed: () => pn.setParams(id, (x) => x.copyWith(oneShot: !x.oneShot)),
                ),
                Mm6Button(
                  label: l.csLoop,
                  selected: p.looped,
                  hint: l.csLoopHint,
                  onPressed: () => pn.setParams(id, (x) => x.copyWith(looped: !x.looped, oneShot: false)),
                ),
                Mm6Button(
                  label: l.csReverse,
                  selected: p.reverse,
                  onPressed: () => pn.setParams(id, (x) => x.copyWith(reverse: !x.reverse)),
                ),
                const SizedBox(width: Sp.x3),
                Text(l.csRootKey, style: context.type.sm.copyWith(color: context.colors.text2)),
                Mm6Dropdown<int>(
                  width: 90,
                  mono: true,
                  value: p.rootKey,
                  hint: l.csRootKeyHint,
                  options: [for (var k = 24; k <= 96; k++) (k, noteName(k))],
                  onChanged: (k) => pn.setParams(id, (x) => x.copyWith(rootKey: k)),
                ),
              ],
            ),
            const SizedBox(height: Sp.x3),
            Wrap(
              spacing: Sp.x5,
              runSpacing: Sp.x3,
              children: [
                knob(
                  'pitch',
                  l.csPitch,
                  (p.pitch + 24) / 48,
                  0.5,
                  (v) => set('pitch', (x) => x.copyWith(pitch: ((v * 48 - 24) * 100).round() / 100)),
                  (v) {
                    final st = v * 48 - 24;
                    return s.uiDigits('${plusSigned(fixedBy(st, (_) => 2))} st');
                  },
                  bipolar: true,
                ),
                knob(
                  'attack',
                  l.csAttack,
                  secondsToKnob(p.attack),
                  0,
                  (v) => set('a', (x) => x.copyWith(attack: knobToSeconds(v))),
                  (v) => secondsText(s, knobToSeconds(v)),
                ),
                knob(
                  'decay',
                  l.csDecay,
                  secondsToKnob(p.decay),
                  0,
                  (v) => set('d', (x) => x.copyWith(decay: knobToSeconds(v))),
                  (v) => secondsText(s, knobToSeconds(v)),
                ),
                knob(
                  'sustain',
                  l.csSustain,
                  p.sustain,
                  1,
                  (v) => set('s', (x) => x.copyWith(sustain: v)),
                  (v) => s.uiDigits('${(v * 100).round()}%'),
                ),
                knob(
                  'release',
                  l.csRelease,
                  secondsToKnob(p.release),
                  secondsToKnob(0.01),
                  (v) => set('r', (x) => x.copyWith(release: knobToSeconds(v))),
                  (v) => secondsText(s, knobToSeconds(v)),
                ),
              ],
            ),
            SettingsSection(number: 3, title: l.csFilter),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Mm6Segmented<FilterType>(
                  options: [
                    (FilterType.off, l.filterOff),
                    (FilterType.lowPass, l.filterLp),
                    (FilterType.highPass, l.filterHp),
                    (FilterType.bandPass, l.filterBp),
                    (FilterType.notch, l.filterNotch),
                  ],
                  value: p.filter,
                  onChanged: (f) => pn.setParams(id, (x) => x.copyWith(filter: f)),
                ),
                const SizedBox(width: Sp.x5),
                knob(
                  'cutoff',
                  l.csCutoff,
                  hzToKnob(p.cutoff),
                  1,
                  (v) => set('fc', (x) => x.copyWith(cutoff: knobToHz(v))),
                  (v) => hzText(s, knobToHz(v)),
                ),
                const SizedBox(width: Sp.x4),
                knob(
                  'res',
                  l.csResonance,
                  p.resonance,
                  0,
                  (v) => set('fq', (x) => x.copyWith(resonance: v)),
                  (v) => s.uiDigits('${(v * 100).round()}%'),
                ),
              ],
            ),
            SettingsSection(number: 4, title: l.csMix),
            Row(
              children: [
                knob(
                  'vol',
                  l.csVolume,
                  p.volume,
                  0.78,
                  (v) => set('vol', (x) => x.copyWith(volume: v)),
                  (v) => volumeText(s, v),
                ),
                const SizedBox(width: Sp.x5),
                knob(
                  'pan',
                  l.csPan,
                  (p.pan + 1) / 2,
                  0.5,
                  (v) => set('pan', (x) => x.copyWith(pan: v * 2 - 1)),
                  (v) => panText(s, v * 2 - 1),
                  bipolar: true,
                ),
                const SizedBox(width: Sp.x5),
                Text(l.csInsert, style: context.type.sm.copyWith(color: context.colors.text2)),
                const SizedBox(width: Sp.x2),
                InsertBox(
                  value: p.insert,
                  text: insertText(s, p.insert),
                  hint: l.rackInsertHint,
                  onChanged: (v) => set('insert', (x) => x.copyWith(insert: v)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SampleSection extends ConsumerWidget {
  const _SampleSection({required this.channel});
  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final engine = ref.read(engineApiProvider);
    final pn = ref.read(projectProvider.notifier);
    final missing = ref.watch(missingSamplesProvider).contains(channel.sampleId);
    final sampleId = channel.sampleId;
    final builtinName = sampleId == null ? null : builtinSoundName(l, sampleId);
    final title = sampleId == null
        ? l.csNoSample
        : builtinName ?? (channel.filePath ?? sampleId).split(RegExp(r'[\\/]')).last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.type.body.copyWith(color: missing ? c.recordText : c.text1)),
                  if (missing)
                    Text(l.csMissing(sampleId!), style: context.type.xs.copyWith(color: c.recordText))
                  else if (channel.filePath != null)
                    Text(
                      channel.filePath!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.xs.copyWith(color: c.text3),
                    ),
                ],
              ),
            ),
            Mm6Button(
              label: l.rackLoadFile,
              dense: true,
              onPressed: () async {
                final info = await pickAndLoadSample(context, ref);
                if (info != null) {
                  pn.setChannelSample(channel.id, sampleId: info.id, name: info.name, rootKey: 60, rename: false);
                }
              },
            ),
            const SizedBox(width: Sp.x1),
            Mm6MenuButton(
              label: l.rackBuiltinSounds,
              entries: () => [
                for (final b in engine.builtinSounds())
                  Mm6MenuEntry(
                    label: builtinSoundName(l, b.id) ?? b.name,
                    checked: b.id == sampleId,
                    onSelected: () => pn.setChannelSample(
                      channel.id,
                      sampleId: b.id,
                      name: builtinSoundName(l, b.id) ?? b.name,
                      rootKey: 60,
                      rename: false,
                    ),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: Sp.x2),
        if (sampleId != null && !missing)
          LtrEditor(
            child: _Waveform(sampleId: sampleId, color: c.paletteAt(channel.color), reverse: channel.params.reverse),
          ),
        if (sampleId != null && !missing)
          Padding(
            padding: const EdgeInsets.only(top: Sp.x1),
            child: _SampleFacts(sampleId: sampleId, settings: s),
          ),
      ],
    );
  }
}

class _SampleFacts extends ConsumerWidget {
  const _SampleFacts({required this.sampleId, required this.settings});
  final String sampleId;
  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final i = ref.read(engineApiProvider).sampleInfo(sampleId);
    if (i == null) return const SizedBox.shrink();
    return Text(
      settings.uiDigits(l.csSampleInfo('${i.sampleRate}', '${i.channels}', i.durationSecs.toStringAsFixed(2))),
      style: context.type.mono(10).copyWith(color: context.colors.text3),
    );
  }
}

/// Min/max waveform of a bank sample (peaks computed in Rust).
class _Waveform extends ConsumerStatefulWidget {
  const _Waveform({required this.sampleId, required this.color, required this.reverse});
  final String sampleId;
  final Color color;
  final bool reverse;

  @override
  ConsumerState<_Waveform> createState() => _WaveformState();
}

class _WaveformState extends ConsumerState<_Waveform> {
  static const buckets = 512;
  Future<Float32List>? _peaks;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _peaks ??= ref.read(engineApiProvider).samplePeaks(widget.sampleId, buckets);
  }

  @override
  void didUpdateWidget(_Waveform old) {
    super.didUpdateWidget(old);
    if (old.sampleId != widget.sampleId) _peaks = ref.read(engineApiProvider).samplePeaks(widget.sampleId, buckets);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      height: 72,
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      child: FutureBuilder<Float32List>(
        future: _peaks,
        builder: (context, snap) => CustomPaint(
          painter: WaveformPainter(peaks: snap.data, color: widget.color, axis: c.hairline, reverse: widget.reverse),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class WaveformPainter extends CustomPainter {
  WaveformPainter({required this.peaks, required this.color, required this.axis, this.reverse = false});
  final Float32List? peaks;
  final Color color;
  final Color axis;
  final bool reverse;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawRect(Rect.fromLTWH(0, mid, size.width, 1), Paint()..color = axis);
    final p = peaks;
    if (p == null || p.isEmpty) return;
    final n = p.length ~/ 2;
    final paint = Paint()..color = color;
    final amp = size.height / 2 - 4;
    for (var x = 0; x < size.width; x++) {
      var b = (x / size.width * n).floor().clamp(0, n - 1);
      if (reverse) b = n - 1 - b;
      final lo = p[b * 2];
      final hi = p[b * 2 + 1];
      canvas.drawRect(Rect.fromLTRB(x.toDouble(), mid - hi * amp, x + 1.0, mid - lo * amp + 1), paint);
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) => old.peaks != peaks || old.color != color || old.reverse != reverse;
}
