import 'dart:math' as math;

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
import '../../design/pick_list.dart';
import '../../design/pressable.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart';
import '../automation/auto_control.dart';
import '../channel_rack/channel_rack.dart';
import '../channel_rack/channel_settings.dart';
import '../mixer/fx_editors.dart' show AtLeast;
import '../piano_roll/note_tools.dart';
import '../plugins/plugin_panel.dart';

String instrumentKindName(L10n l, InstrumentKind k) => switch (k) {
  InstrumentKind.sampler => l.instSampler,
  InstrumentKind.trio => l.instTrio,
  InstrumentKind.orbit => l.instOrbit,
  InstrumentKind.kit => l.instKit,
  InstrumentKind.soundFont => l.instSoundFont,
  InstrumentKind.plugin => l.instPlugin,
};

/// Picks an .sf2, parses it in the engine and returns a ready instrument
/// on its first preset; null when cancelled or the file is not a font.
Future<Instrument?> pickSoundFont(BuildContext context, WidgetRef ref) async {
  final l = L10n.of(context);
  final path = await ref.read(openFileDialogProvider)(FileKind(l.fileKindSoundFont, soundFontExtensions));
  if (path == null || !context.mounted) return null;
  return loadSoundFontInstrument(context, ref, path);
}

/// Loads the SoundFont at [path] in the engine: an instrument playing its
/// first preset. Shows an error dialog and returns null when it fails.
Future<Instrument?> loadSoundFontInstrument(BuildContext context, WidgetRef ref, String path) async {
  final l = L10n.of(context);
  try {
    final info = await ref.read(engineApiProvider).loadSoundFont(path);
    final first = info.presets.isEmpty ? null : info.presets.first;
    return Instrument.soundFont(
      path,
      bank: first?.bank ?? 0,
      preset: first?.preset ?? 0,
      presetName: first?.name ?? '',
    );
  } catch (e) {
    if (context.mounted) {
      await showMessageDialog(context, title: l.sfLoad, message: l.sfLoadFailed(path, '$e'), okLabel: l.dialogOk);
    }
    return null;
  }
}

/// Text for a parameter value in its unit.
String paramText(AppSettings s, ParamSpec spec, double v) {
  final pct = '${(v * 100).round()}';
  final ms = (v * 1000).round();
  final whole = plusSigned('${v.round()}');
  int hzPlaces(double size) => size < 10 ? 2 : 0;
  final text = switch (spec.unit) {
    ParamUnit.percent => spec.min < 0 ? '${plusSigned(pct)}%' : '$pct%',
    ParamUnit.hz =>
      roundedTo(v, hzPlaces(v)) < 1000 ? '${fixedBy(v, hzPlaces)} Hz' : '${fixedBy(v / 1000, (_) => 2)} kHz',
    ParamUnit.seconds => ms < 1000 ? '$ms ms' : '${fixedBy(v, (_) => 2)} s',
    ParamUnit.semitones => '$whole st',
    ParamUnit.cents => '$whole ct',
    ParamUnit.octaves => '$whole oct',
    ParamUnit.ratio => '×${_ratio(orbitRatios[v.round().clamp(0, orbitRatios.length - 1)])}',
    ParamUnit.plain || ParamUnit.choice => '${v.round()}',
  };
  return s.uiDigits(text);
}

String _ratio(double r) => r == r.roundToDouble() ? '${r.round()}' : '$r';

/// The width of a knob with its name in a block.
const double _cellWidth = 58;

/// A knob bound to one synth parameter of a channel.
class ParamKnob extends ConsumerWidget {
  const ParamKnob({
    super.key,
    required this.channelId,
    required this.param,
    required this.label,
    this.short,
    this.size = 36,
  });
  final int channelId;
  final String param;
  final String label;

  /// Printed under the knob when [label] is too long for it.
  final String? short;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inst = ref.watch(projectProvider.select((p) => p.channelById(channelId)?.instrument));
    final spec = inst?.specs[param];
    if (inst == null || spec == null) return const SizedBox.shrink();
    final channelName = ref.watch(projectProvider.select((p) => p.channelById(channelId)?.name ?? ''));
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final value = inst.v(param);
    return AutoControl(
      target: synthTarget(channelId, param),
      name: '$channelName · $label',
      value: spec.toNorm(value),
      onChanged: (n) => pn.setInstrumentValue(channelId, param, spec.fromNorm(n)),
      onChangeEnd: (_) => pn.seal(),
      builder: (context, b) => ControlCell(
        width: _cellWidth,
        label: short ?? label,
        value: paramText(s, spec, spec.fromNorm(b.value)),
        control: Mm6Knob(
          value: b.value,
          automated: b.automated,
          defaultValue: spec.toNorm(spec.def),
          size: size,
          bipolar: spec.min < 0,
          label: label,
          showLabel: false,
          valueText: (n) => paramText(s, spec, spec.fromNorm(n)),
          onChanged: b.onChanged,
          onChangeEnd: b.onChangeEnd,
        ),
      ),
    );
  }
}

/// A segmented choice bound to one synth parameter.
class ParamChoice extends ConsumerWidget {
  const ParamChoice({super.key, required this.channelId, required this.param, required this.options});
  final int channelId;
  final String param;
  final List<(int, String)> options;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inst = ref.watch(projectProvider.select((p) => p.channelById(channelId)?.instrument));
    if (inst == null) return const SizedBox.shrink();
    return Mm6Segmented<int>(
      options: options,
      value: inst.i(param),
      height: 24,
      dense: true,
      onChanged: (v) => ref.read(projectProvider.notifier).setInstrumentValue(channelId, param, v.toDouble()),
    );
  }
}

/// A titled block of controls (one synth section).
class _Block extends StatelessWidget {
  const _Block({required this.title, required this.children, this.header});
  final String title;
  final Widget? header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(Sp.x2),
      decoration: BoxDecoration(
        border: Border.all(color: c.hairline),
        borderRadius: Radii.controlBr,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.type.isPersian ? title : title.toUpperCase(),
            style: context.type.label.copyWith(color: c.text2, fontSize: 10),
          ),
          const SizedBox(height: Sp.x1),
          if (header != null) ...[header!, const SizedBox(height: Sp.x2)],
          Wrap(spacing: Sp.x1, runSpacing: Sp.x2, children: children),
        ],
      ),
    );
  }
}

/// The editor of a synth, drum kit or SoundFont channel (samplers have
/// [SamplerEditor]): the instrument, its place in the mix and keys to try
/// it with.
class InstrumentEditor extends ConsumerWidget {
  const InstrumentEditor({super.key, required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ch = ref.watch(projectProvider.select((p) => p.channelById(channelId)));
    if (ch == null) return const SizedBox.shrink();
    final inst = ch.instrument;
    final body = switch (inst.kind) {
      InstrumentKind.trio => _TrioBody(channelId: channelId),
      InstrumentKind.orbit => _OrbitBody(channelId: channelId),
      InstrumentKind.kit => _KitBody(channelId: channelId),
      InstrumentKind.soundFont => _SoundFontBody(channelId: channelId),
      InstrumentKind.sampler || InstrumentKind.plugin => const SizedBox.shrink(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inst.isSynth) _PresetRow(channelId: channelId),
        // Synth panels keep the hardware (left-to-right) layout.
        LtrEditor(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              body,
              const SizedBox(height: Sp.x2),
              _MixBlock(channel: ch),
            ],
          ),
        ),
        const SizedBox(height: Sp.x3),
        if (inst.kind != InstrumentKind.kit) _PreviewKeys(channelId: channelId),
      ],
    );
  }
}

/// The window of a channel that plays a plugin: the plugin's parameters,
/// with the channel's place in the mix and keys to try it below.
class PluginChannelEditor extends ConsumerWidget {
  const PluginChannelEditor({super.key, required this.channelId});
  final int channelId;

  static const _min = Size(408, 420);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ch = ref.watch(projectProvider.select((p) => p.channelById(channelId)));
    if (ch == null) return const SizedBox.shrink();
    return AtLeast(
      min: _min,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: PluginPanel(pluginKey: channelPluginKey(channelId))),
          Container(height: 1, color: context.colors.hairline),
          Padding(
            padding: const EdgeInsets.all(Sp.x3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LtrEditor(child: _MixBlock(channel: ch)),
                const SizedBox(height: Sp.x2),
                _PreviewKeys(channelId: channelId),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetRow extends ConsumerWidget {
  const _PresetRow({required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final inst = ref.watch(projectProvider.select((p) => p.channelById(channelId)?.instrument));
    if (inst == null) return const SizedBox.shrink();
    final presets = inst.kind == InstrumentKind.orbit ? orbitPresets : trioPresets;
    final current = inst.patchName.isEmpty ? l.instEdited : inst.patchName;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.x3),
      child: Row(
        children: [
          Text(l.instPreset, style: context.type.sm.copyWith(color: context.colors.text2)),
          const SizedBox(width: Sp.x2),
          Mm6MenuButton(
            label: current,
            hint: l.instPresetHint,
            entries: () => [
              for (final p in presets)
                Mm6MenuEntry(
                  label: p.name,
                  checked: p.name == inst.patchName,
                  onSelected: () => ref
                      .read(projectProvider.notifier)
                      .setInstrument(
                        channelId,
                        inst.kind == InstrumentKind.orbit
                            ? Instrument.orbit(p.values, p.name)
                            : Instrument.trio(p.values, p.name),
                      ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrioBody extends ConsumerWidget {
  const _TrioBody({required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    Widget k(String p, String label, [String? short]) =>
        ParamKnob(channelId: channelId, param: p, label: label, short: short);
    final waves = [(0, l.waveSine), (1, l.waveSaw), (2, l.waveSquare), (3, l.waveTriangle), (4, l.waveNoise)];
    final lfoWaves = [(0, l.waveSine), (1, l.waveSaw), (2, l.waveSquare), (3, l.waveTriangle), (4, l.waveSampleHold)];
    final targets = [(0, l.lfoOff), (1, l.lfoPitch), (2, l.lfoCutoff), (3, l.lfoAmp), (4, l.lfoPan)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var o = 1; o <= 3; o++) ...[
              if (o > 1) const SizedBox(width: Sp.x2),
              Expanded(
                child: _Block(
                  title: s.uiDigits(l.trioOsc(o)),
                  header: ParamChoice(channelId: channelId, param: 'o$o.wave', options: waves),
                  children: [
                    k('o$o.oct', l.paramOctave),
                    k('o$o.semi', l.paramSemi),
                    k('o$o.fine', l.paramFine),
                    k('o$o.level', l.paramLevel),
                    k('o$o.pw', l.paramPulseWidth, l.paramPulseWidthShort),
                  ],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: Sp.x2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Block(
              title: l.trioUnison,
              children: [k('unison', l.paramVoices), k('detune', l.paramDetune), k('spread', l.paramSpread)],
            ),
            const SizedBox(width: Sp.x2),
            Expanded(
              child: _Block(
                title: l.csFilter,
                header: ParamChoice(
                  channelId: channelId,
                  param: 'filter',
                  options: [(0, l.filterOff), (1, l.filterLp), (2, l.filterHp), (3, l.filterBp), (4, l.filterNotch)],
                ),
                children: [
                  k('cutoff', l.csCutoff),
                  k('res', l.csResonance, l.paramResonanceShort),
                  k('envAmt', l.paramEnvAmount),
                  k('keyTrack', l.paramKeyTrack),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Sp.x2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Block(
                title: l.trioFilterEnv,
                children: [k('fA', l.csAttack), k('fD', l.csDecay), k('fS', l.csSustain), k('fR', l.csRelease)],
              ),
            ),
            const SizedBox(width: Sp.x2),
            Expanded(
              child: _Block(
                title: l.trioAmpEnv,
                children: [k('aA', l.csAttack), k('aD', l.csDecay), k('aS', l.csSustain), k('aR', l.csRelease)],
              ),
            ),
          ],
        ),
        const SizedBox(height: Sp.x2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var n = 1; n <= 2; n++) ...[
              Expanded(
                child: _Block(
                  title: s.uiDigits(l.trioLfo(n)),
                  header: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ParamChoice(channelId: channelId, param: 'l$n.wave', options: lfoWaves),
                      const SizedBox(height: Sp.x1),
                      ParamChoice(channelId: channelId, param: 'l$n.target', options: targets),
                    ],
                  ),
                  children: [k('l$n.rate', l.paramRate), k('l$n.amount', l.paramAmount)],
                ),
              ),
              const SizedBox(width: Sp.x2),
            ],
            _Block(title: l.trioOutput, children: [k('glide', l.paramGlide), k('gain', l.paramGain)]),
          ],
        ),
      ],
    );
  }
}

/// Mirrors `orbit::ALGORITHMS` in the engine: modulator masks per operator
/// and the carrier mask (bit j = operator j+1).
const List<(List<int>, int)> orbitAlgorithms = [
  ([0x2, 0x4, 0x8, 0], 0x1),
  ([0x2, 0xC, 0, 0], 0x1),
  ([0x6, 0, 0x8, 0], 0x1),
  ([0x2, 0, 0x8, 0], 0x5),
  ([0x8, 0x8, 0x8, 0], 0x7),
  ([0, 0, 0x8, 0], 0x7),
  ([0x2, 0, 0, 0], 0xD),
  ([0, 0, 0, 0], 0xF),
];

class _OrbitBody extends ConsumerWidget {
  const _OrbitBody({required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final inst = ref.watch(projectProvider.select((p) => p.channelById(channelId)?.instrument));
    if (inst == null) return const SizedBox.shrink();
    final alg = inst.i('alg').clamp(0, 7);
    Widget k(String p, String label) => ParamKnob(channelId: channelId, param: p, label: label, size: 32);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Block(
              title: l.orbitAlgorithm,
              header: Mm6Dropdown<int>(
                semanticLabel: l.orbitAlgorithm,
                width: 120,
                value: alg,
                mono: true,
                options: [for (var i = 0; i < 8; i++) (i, s.uiDigits('${i + 1}'))],
                onChanged: (v) => ref.read(projectProvider.notifier).setInstrumentValue(channelId, 'alg', v.toDouble()),
              ),
              children: [
                SizedBox(
                  width: 180,
                  height: 92,
                  child: CustomPaint(
                    painter: AlgorithmPainter(
                      algorithm: alg,
                      box: c.surface2,
                      carrier: c.accent,
                      line: c.text2,
                      text: c.text1,
                      onCarrier: c.onAccent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: Sp.x2),
            _Block(
              title: l.trioOutput,
              children: [k('fb', l.orbitFeedback), k('glide', l.paramGlide), k('gain', l.paramGain)],
            ),
          ],
        ),
        const SizedBox(height: Sp.x2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var o = 1; o <= 4; o++) ...[
              if (o > 1) const SizedBox(width: Sp.x2),
              Expanded(
                child: _Block(
                  title: s.uiDigits(
                    orbitAlgorithms[alg].$2 & (1 << (o - 1)) != 0 ? l.orbitCarrier(o) : l.orbitModulator(o),
                  ),
                  children: [
                    k('op$o.ratio', l.orbitRatio),
                    k('op$o.detune', l.paramFine),
                    k('op$o.level', l.paramLevel),
                    k('op$o.vel', l.paramVelocity),
                    k('op$o.a', l.csAttack),
                    k('op$o.d', l.csDecay),
                    k('op$o.s', l.csSustain),
                    k('op$o.r', l.csRelease),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Operator routing diagram: modulators sit above what they modulate,
/// carriers (filled) on the bottom row feed the output.
class AlgorithmPainter extends CustomPainter {
  AlgorithmPainter({
    required this.algorithm,
    required this.box,
    required this.carrier,
    required this.line,
    required this.text,
    required this.onCarrier,
  });
  final int algorithm;
  final Color box;
  final Color carrier;
  final Color line;
  final Color text;
  final Color onCarrier;

  @override
  void paint(Canvas canvas, Size size) {
    final (mods, carriers) = orbitAlgorithms[algorithm];
    // Depth = longest path to a carrier.
    final depth = List.filled(4, 0);
    for (var o = 0; o < 4; o++) {
      for (var j = o + 1; j < 4; j++) {
        if (mods[o] & (1 << j) != 0) depth[j] = math.max(depth[j], depth[o] + 1);
      }
    }
    final rows = depth.reduce(math.max) + 1;
    const w = 28.0;
    const h = 18.0;
    final pos = <Offset>[];
    for (var o = 0; o < 4; o++) {
      final row = depth[o];
      final same = [
        for (var k = 0; k < 4; k++)
          if (depth[k] == row) k,
      ];
      final idx = same.indexOf(o);
      final x = (size.width - same.length * (w + 10)) / 2 + idx * (w + 10) + w / 2;
      final y = size.height - 8 - h / 2 - row * ((size.height - 16 - h) / math.max(1, rows - 1));
      pos.add(Offset(x, rows == 1 ? size.height / 2 : y));
    }
    final lp = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var o = 0; o < 4; o++) {
      for (var j = 0; j < 4; j++) {
        if (mods[o] & (1 << j) != 0) canvas.drawLine(pos[j], pos[o], lp);
      }
    }
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var o = 0; o < 4; o++) {
      final isCarrier = carriers & (1 << o) != 0;
      final r = Rect.fromCenter(center: pos[o], width: w, height: h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(2)),
        Paint()..color = isCarrier ? carrier : box,
      );
      tp.text = TextSpan(
        text: '${o + 1}',
        style: TextStyle(fontFamily: 'PlexMono', fontSize: 11, color: isCarrier ? onCarrier : text),
      );
      tp.layout();
      tp.paint(canvas, r.center - Offset(tp.width / 2, tp.height / 2));
    }
    if (mods[3] == 0) {
      // Feedback loop on operator 4.
      final r = Rect.fromCenter(center: pos[3], width: w, height: h);
      final path = Path()
        ..moveTo(r.right, r.center.dy)
        ..lineTo(r.right + 6, r.center.dy)
        ..lineTo(r.right + 6, r.top - 4)
        ..lineTo(r.center.dx, r.top - 4)
        ..lineTo(r.center.dx, r.top);
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(AlgorithmPainter old) => old.algorithm != algorithm || old.carrier != carrier || old.box != box;
}

class _KitBody extends ConsumerStatefulWidget {
  const _KitBody({required this.channelId});
  final int channelId;

  @override
  ConsumerState<_KitBody> createState() => _KitBodyState();
}

class _KitBodyState extends ConsumerState<_KitBody> {
  int _pad = 0;

  String _padName(L10n l, KitPad p) {
    final id = p.sampleId;
    if (id == null) return l.kitEmpty;
    return builtinSoundName(l, id) ?? id.split(RegExp(r'[\\/]')).last;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final inst = ref.watch(projectProvider.select((p) => p.channelById(widget.channelId)?.instrument));
    if (inst == null) return const SizedBox.shrink();
    final pads = inst.pads;
    final pn = ref.read(projectProvider.notifier);
    final pad = pads[_pad.clamp(0, pads.length - 1)];
    final id = widget.channelId;
    final held = ref.watch(heldKeysProvider);
    final missing = ref.watch(missingSamplesProvider);

    void setPad(KitPad p, [String? key]) =>
        pn.setKitPad(id, _pad, p, mergeKey: key == null ? null : 'kit:$key:$id:$_pad');

    final channelName = ref.watch(projectProvider.select((p) => p.channelById(id)?.name ?? ''));
    final padLabel = l.kitPad(s.uiDigits('${_pad + 1}'), noteName(kitBaseKey + _pad));

    /// [key] is also the automation field (`pad:<id>:<pad>:<key>`).
    Widget knob(
      String key,
      String label,
      double norm,
      double def,
      KitPad Function(double) f,
      String Function(double) txt, {
      bool bipolar = false,
    }) => AutoControl(
      target: padTarget(id, _pad, key),
      name: '$channelName · $padLabel · $label',
      value: norm,
      onChanged: (v) => setPad(f(v), key),
      onChangeEnd: (_) => pn.seal(),
      builder: (context, b) => ControlCell(
        width: 62,
        label: label,
        value: txt(b.value),
        control: Mm6Knob(
          value: b.value,
          automated: b.automated,
          defaultValue: def,
          size: 36,
          bipolar: bipolar,
          label: label,
          showLabel: false,
          valueText: txt,
          onChanged: b.onChanged,
          onChangeEnd: b.onChangeEnd,
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 4×4 pads, pad 1 bottom-left like a hardware drum machine.
        SizedBox(
          width: 360,
          child: Column(
            children: [
              for (var row = 3; row >= 0; row--)
                Padding(
                  padding: const EdgeInsets.only(bottom: Sp.x1),
                  child: Row(
                    children: [
                      for (var col = 0; col < 4; col++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: Sp.x1),
                            child: _Pad(
                              number: s.uiDigits('${row * 4 + col + 1}'),
                              name: _padName(l, pads[row * 4 + col]),
                              keyName: noteName(kitBaseKey + row * 4 + col),
                              selected: _pad == row * 4 + col,
                              lit: held.contains(kitBaseKey + row * 4 + col),
                              missing:
                                  pads[row * 4 + col].sampleId != null &&
                                  missing.contains(pads[row * 4 + col].sampleId),
                              onDown: () {
                                setState(() => _pad = row * 4 + col);
                                ref
                                    .read(liveInputProvider)
                                    .noteOn(kitBaseKey + row * 4 + col, defaultVelocity, NoteSource.mouse);
                              },
                              onUp: () =>
                                  ref.read(liveInputProvider).noteOff(kitBaseKey + row * 4 + col, NoteSource.mouse),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: Sp.x3),
        Expanded(
          child: _Block(
            title: l.kitPad(s.uiDigits('${_pad + 1}'), noteName(kitBaseKey + _pad)),
            header: Wrap(
              spacing: Sp.x1,
              runSpacing: Sp.x1,
              children: [
                Mm6MenuButton(
                  label: _padName(l, pad),
                  hint: l.kitSoundHint,
                  entries: () => [
                    for (final b in ref.read(engineApiProvider).builtinSounds())
                      Mm6MenuEntry(
                        label: builtinSoundName(l, b.id) ?? b.name,
                        checked: b.id == pad.sampleId,
                        onSelected: () => setPad(pad.copyWith(sampleId: b.id)),
                      ),
                    Mm6MenuEntry(label: l.kitClearPad, onSelected: () => setPad(pad.copyWith(clearSample: true))),
                  ],
                ),
                Mm6Button(
                  label: l.rackLoadFile,
                  dense: true,
                  onPressed: () async {
                    final info = await pickAndLoadSample(context, ref);
                    if (info != null) setPad(pad.copyWith(sampleId: info.id));
                  },
                ),
              ],
            ),
            children: [
              knob(
                'tune',
                l.paramTune,
                (pad.tune + 24) / 48,
                0.5,
                (v) => pad.copyWith(tune: ((v * 48 - 24) * 10).round() / 10),
                (v) => s.uiDigits('${plusSigned(fixedBy(v * 48 - 24, (_) => 1))} st'),
                bipolar: true,
              ),
              knob(
                'decay',
                l.csDecay,
                pad.decay,
                1,
                (v) => pad.copyWith(decay: math.max(0.02, v)),
                (v) => s.uiDigits('${(math.max(0.02, v) * 100).round()}%'),
              ),
              knob('level', l.paramLevel, pad.level, 0.8, (v) => pad.copyWith(level: v), (v) => volumeText(s, v)),
              knob(
                'pan',
                l.csPan,
                (pad.pan + 1) / 2,
                0.5,
                (v) => pad.copyWith(pan: v * 2 - 1),
                (v) => panText(s, v * 2 - 1),
                bipolar: true,
              ),
              SizedBox(
                width: 110,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Text(l.kitChoke, style: context.type.sm.copyWith(color: c.text2)),
                    ),
                    const SizedBox(height: Sp.x1),
                    Mm6Dropdown<int>(
                      width: 96,
                      value: pad.choke,
                      semanticLabel: l.kitChoke,
                      hint: l.kitChokeHint,
                      options: [(0, l.kitChokeNone), for (var g = 1; g <= 8; g++) (g, s.uiDigits('$g'))],
                      onChanged: (g) => setPad(pad.copyWith(choke: g)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Pad extends StatelessWidget {
  const _Pad({
    required this.number,
    required this.name,
    required this.keyName,
    required this.selected,
    required this.lit,
    required this.missing,
    required this.onDown,
    required this.onUp,
  });
  final String number;
  final String name;
  final String keyName;
  final bool selected;
  final bool lit;
  final bool missing;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    return Holdable(
      label: '${missing ? l.spokenMissing(name) : name}, ${l.kitPad(number, keyName)}',
      selected: selected,
      onDown: onDown,
      onUp: onUp,
      builder: (context, _, focused) => AnimatedContainer(
        duration: context.motion(Motion.fast),
        height: 62,
        padding: const EdgeInsets.all(Sp.x1),
        decoration: BoxDecoration(
          color: lit ? c.accent : c.surface2,
          borderRadius: Radii.controlBr,
          border: Border.all(
            color: focused
                ? c.accent
                : selected
                ? c.text1
                : c.hairline,
            width: focused || selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(number, style: context.type.mono(10).copyWith(color: lit ? c.onAccent : c.text3)),
                const Spacer(),
                Text(keyName, style: context.type.mono(9).copyWith(color: lit ? c.onAccent : c.text3)),
              ],
            ),
            const Spacer(),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.type.xs.copyWith(color: lit ? c.onAccent : (missing ? c.recordText : c.text1)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SoundFontBody extends ConsumerWidget {
  const _SoundFontBody({required this.channelId});
  final int channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final inst = ref.watch(projectProvider.select((p) => p.channelById(channelId)?.instrument));
    if (inst == null) return const SizedBox.shrink();
    final missing = inst.fontId != null && ref.watch(missingSamplesProvider).contains(inst.fontId);
    final presets = inst.fontId == null
        ? const <Sf2PresetDto>[]
        : ref.read(engineApiProvider).soundFontPresets(inst.fontId!);
    final pn = ref.read(projectProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    inst.fontPath == null ? l.sfNone : inst.fontPath!.split(RegExp(r'[\\/]')).last,
                    style: context.type.body.copyWith(color: missing ? c.recordText : c.text1),
                  ),
                  if (inst.fontPath != null)
                    Text(
                      missing ? l.csMissing(inst.fontPath!) : inst.fontPath!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.xs.copyWith(color: missing ? c.recordText : c.text3),
                    ),
                ],
              ),
            ),
            Mm6Button(
              label: l.sfLoad,
              dense: true,
              onPressed: () async {
                final next = await pickSoundFont(context, ref);
                if (next != null) pn.setInstrument(channelId, next);
              },
            ),
          ],
        ),
        const SizedBox(height: Sp.x2),
        Text(l.sfPresets(s.uiDigits('${presets.length}')), style: context.type.label.copyWith(color: c.text2)),
        const SizedBox(height: Sp.x1),
        Container(
          height: 220,
          decoration: BoxDecoration(
            border: Border.all(color: c.hairline),
            borderRadius: Radii.controlBr,
          ),
          child: PickList(
            // Another SoundFont starts at its own preset.
            key: ValueKey(inst.fontId),
            label: l.sfPresets(s.uiDigits('${presets.length}')),
            count: presets.length,
            chosen: presets.indexWhere((p) => p.bank == inst.bank && p.preset == inst.preset),
            nameOf: (i) => presets[i].name,
            onChoose: (i) {
              final p = presets[i];
              pn.setInstrument(channelId, inst.copyWith(bank: p.bank, preset: p.preset, presetName: p.name));
            },
            rowBuilder: (context, i) {
              final p = presets[i];
              final on = p.bank == inst.bank && p.preset == inst.preset;
              return Container(
                color: on ? c.accent : null,
                padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(
                        '${p.bank.toString().padLeft(3, '0')}:${p.preset.toString().padLeft(3, '0')}',
                        style: context.type.mono(11).copyWith(color: on ? c.onAccent : c.text3),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        p.name,
                        overflow: TextOverflow.ellipsis,
                        style: context.type.sm.copyWith(color: on ? c.onAccent : c.text1),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: Sp.x1),
        Text(l.sfLicenseNote, style: context.type.xs.copyWith(color: c.text3)),
      ],
    );
  }
}

/// The channel's place in the mix.
class _MixBlock extends ConsumerWidget {
  const _MixBlock({required this.channel});
  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final p = channel.params;
    final id = channel.id;

    Widget knob(
      String key,
      String label,
      double value,
      double def,
      ChannelParams Function(ChannelParams x, double v) set,
      String Function(double) text, {
      bool bipolar = false,
    }) => AutoControl(
      target: channelTarget(id, key),
      name: '${channel.name} · $label',
      value: value,
      onChanged: (v) => pn.setParams(id, (x) => set(x, v), mergeKey: 'ie:$key:$id'),
      onChangeEnd: (_) => pn.seal(),
      builder: (context, b) => ControlCell(
        width: _cellWidth,
        label: label,
        value: text(b.value),
        control: Mm6Knob(
          value: b.value,
          automated: b.automated,
          defaultValue: def,
          size: 36,
          bipolar: bipolar,
          label: label,
          showLabel: false,
          valueText: text,
          onChanged: b.onChanged,
          onChangeEnd: b.onChangeEnd,
        ),
      ),
    );

    return _Block(
      title: l.csMix,
      children: [
        knob('vol', l.csVolume, p.volume, 0.78, (x, v) => x.copyWith(volume: v), (v) => volumeText(s, v)),
        knob(
          'pan',
          l.csPan,
          (p.pan + 1) / 2,
          0.5,
          (x, v) => x.copyWith(pan: v * 2 - 1),
          (v) => panText(s, v * 2 - 1),
          bipolar: true,
        ),
        ControlCell(
          width: _cellWidth,
          label: l.csInsert,
          control: SizedBox(
            height: 36,
            child: Center(
              child: InsertBox(
                value: p.insert,
                text: insertText(s, p.insert),
                hint: l.rackInsertHint,
                onChanged: (v) => pn.setParams(id, (x) => x.copyWith(insert: v), mergeKey: 'ie:ins:$id'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Two-octave audition keyboard (C3–B4) for the editor.
class _PreviewKeys extends ConsumerStatefulWidget {
  const _PreviewKeys({required this.channelId});
  final int channelId;

  @override
  ConsumerState<_PreviewKeys> createState() => _PreviewKeysState();
}

class _PreviewKeysState extends ConsumerState<_PreviewKeys> {
  static const first = 48;
  static const count = 25;
  int? _key;

  int _keyAt(Offset p, Size size) {
    final whites = [
      for (var k = first; k < first + count; k++)
        if (!isBlackKey(k)) k,
    ];
    final w = size.width / whites.length;
    if (p.dy < size.height * 0.6) {
      for (var i = 0; i < whites.length - 1; i++) {
        final k = whites[i];
        if (isBlackKey(k + 1) && (p.dx - (i + 1) * w).abs() < w * 0.32) return k + 1;
      }
    }
    return whites[(p.dx / w).floor().clamp(0, whites.length - 1)];
  }

  void _play(int k) {
    if (_key == k) return;
    _stop();
    _key = k;
    ref.read(liveInputProvider).noteOn(k, defaultVelocity, NoteSource.mouse);
  }

  void _stop() {
    final k = _key;
    if (k != null) ref.read(liveInputProvider).noteOff(k, NoteSource.mouse);
    _key = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final held = ref.watch(heldKeysProvider);
    return LtrEditor(
      child: SizedBox(
        height: 64,
        child: LayoutBuilder(
          builder: (context, box) => Listener(
            onPointerDown: (e) => _play(_keyAt(e.localPosition, box.biggest)),
            onPointerMove: (e) => _play(_keyAt(e.localPosition, box.biggest)),
            onPointerUp: (_) => _stop(),
            onPointerCancel: (_) => _stop(),
            child: CustomPaint(
              size: Size.infinite,
              painter: KeyboardPainter(
                first: first,
                count: count,
                held: held,
                white: c.text1,
                black: c.bg,
                line: c.text3,
                lit: c.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal piano keyboard.
class KeyboardPainter extends CustomPainter {
  KeyboardPainter({
    required this.first,
    required this.count,
    required this.held,
    required this.white,
    required this.black,
    required this.line,
    required this.lit,
  });
  final int first;
  final int count;
  final Set<int> held;
  final Color white;
  final Color black;
  final Color line;
  final Color lit;

  @override
  void paint(Canvas canvas, Size size) {
    final whites = [
      for (var k = first; k < first + count; k++)
        if (!isBlackKey(k)) k,
    ];
    final w = size.width / whites.length;
    for (var i = 0; i < whites.length; i++) {
      final r = Rect.fromLTWH(i * w, 0, w - 1, size.height);
      canvas.drawRect(r, Paint()..color = held.contains(whites[i]) ? lit : white);
      canvas.drawRect(Rect.fromLTWH(i * w + w - 1, 0, 1, size.height), Paint()..color = line);
    }
    for (var i = 0; i < whites.length - 1; i++) {
      final k = whites[i] + 1;
      if (!isBlackKey(k) || k >= first + count) continue;
      final r = Rect.fromCenter(
        center: Offset((i + 1) * w, size.height * 0.3),
        width: w * 0.6,
        height: size.height * 0.6,
      );
      canvas.drawRect(r, Paint()..color = held.contains(k) ? lit : black);
    }
  }

  @override
  bool shouldRepaint(KeyboardPainter old) => old.held != held || old.white != white;
}
