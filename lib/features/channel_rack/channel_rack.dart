import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/units.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart';
import '../automation/auto_control.dart';
import '../browser/browser_actions.dart';
import '../browser/browser_drop.dart';
import '../transport/transport_state.dart';
import '../instruments/instrument_editor.dart';
import '../mixer/mixer_state.dart' show insertName;
import '../workspace/workspace_state.dart';
import 'mini_roll.dart';
import 'rack_state.dart';
import 'step_graph.dart';

/// Fixed geometry of the rack. The step grid fills the remaining width.
abstract final class RackGeometry {
  static const double rowHeight = 30;
  static const double headerWidth = 252;
  static const double minCell = 12;
  static const double maxCell = 30;
  static const int maxSteps = 64;

  static double cellWidth(double gridWidth, int steps) =>
      (gridWidth / math.max(1, steps)).clamp(minCell, maxCell).floorToDouble();
}

/// Channel Rack: one row per channel with mixer-style controls and a
/// 16th-note step sequencer for the current pattern.
class ChannelRack extends ConsumerWidget {
  const ChannelRack({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the engine in step with the project while the rack is visible
    // (the shell also holds it; this makes the widget self-sufficient).
    ref.watch(engineSyncProvider);
    final project = ref.watch(projectProvider);
    final view = ref.watch(rackViewProvider);
    final l = L10n.of(context);
    final c = context.colors;
    final visible = [
      for (final ch in project.channels)
        if (view.group.isEmpty || ch.group == view.group) ch,
    ];
    final steps = math.min(project.pattern.steps, RackGeometry.maxSteps);

    return LtrEditor(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const RackToolbar(),
          Container(height: 1, color: c.hairline),
          Expanded(
            // A browser row dropped here becomes a new channel.
            child: BrowserDropTarget(
              accept: (e) => e.isDraggable,
              hint: (_) => l.browserDropAdd,
              onDrop: (e, _) => addChannelFromBrowser(context, ref, e),
              child: LayoutBuilder(
                builder: (context, box) {
                  if (project.channels.isEmpty) {
                    return Center(
                      child: Text(l.rackEmpty, style: context.type.sm.copyWith(color: c.text3)),
                    );
                  }
                  const chrome = RackGeometry.headerWidth + Sp.x2 * 2;
                  final cell = RackGeometry.cellWidth(box.maxWidth - chrome, steps);
                  final contentWidth = math.max(box.maxWidth, chrome + cell * steps);
                  final graphTarget = view.graphLane == null
                      ? null
                      : project.channels.firstWhere(
                          (ch) => view.selected.contains(ch.id),
                          orElse: () => visible.isNotEmpty ? visible.first : project.channels.first,
                        );
                  Widget content = SizedBox(
                    width: contentWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Stack(
                            children: [
                              ListView.builder(
                                padding: const EdgeInsets.symmetric(vertical: Sp.x1),
                                itemExtent: RackGeometry.rowHeight,
                                itemCount: visible.length,
                                itemBuilder: (context, i) {
                                  final ch = visible[i];
                                  // A sound dropped on a sampler replaces its sample.
                                  return BrowserDropTarget(
                                    key: ValueKey(ch.id),
                                    accept: (e) => ch.isSampler && e.isSound,
                                    hint: (_) => l.browserDropReplace(ch.name),
                                    onDrop: (e, _) => replaceChannelSound(context, ref, ch.id, e),
                                    child: ChannelRow(
                                      channel: ch,
                                      pattern: project.pattern,
                                      steps: steps,
                                      cellWidth: cell,
                                      anySolo: project.anySolo,
                                      selected: view.selected.contains(ch.id),
                                    ),
                                  );
                                },
                              ),
                              Positioned(
                                left: Sp.x2 + RackGeometry.headerWidth,
                                top: 0,
                                bottom: 0,
                                width: cell * steps,
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: _PlayheadOverlay(
                                      cell: cell,
                                      steps: steps,
                                      patternTicks: project.pattern.lengthTicks,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (graphTarget != null) ...[
                          Container(height: 1, color: c.hairline),
                          StepGraph(
                            lane: view.graphLane!,
                            channel: graphTarget,
                            pattern: project.pattern,
                            steps: steps,
                            cellWidth: cell,
                          ),
                        ],
                      ],
                    ),
                  );
                  // Narrow panel: scroll sideways instead of squeezing cells.
                  if (contentWidth > box.maxWidth) {
                    content = SingleChildScrollView(scrollDirection: Axis.horizontal, child: content);
                  }
                  return content;
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pattern selector, length, swing, graph lanes, group filter, add channel.
class RackToolbar extends ConsumerWidget {
  const RackToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final p = ref.watch(projectProvider);
    final view = ref.watch(rackViewProvider);
    final pn = ref.read(projectProvider.notifier);
    final vn = ref.read(rackViewProvider.notifier);
    final groups = p.groups;

    Widget gap([double w = Sp.x2]) => SizedBox(width: w);
    Widget divider() => Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: Sp.x2),
      color: c.hairline,
    );

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Mm6MenuButton(
              icon: Mm6Icons.plus,
              label: l.rackAddChannel,
              hint: l.rackAddChannelHint,
              entries: () => _addChannelEntries(context, ref),
            ),
            divider(),
            Mm6Button(
              icon: Mm6Icons.chevronLeft,
              iconSize: 14,
              minWidth: 24,
              height: 26,
              semanticLabel: l.rackPrevPattern,
              hint: l.rackPrevPattern,
              onPressed: p.currentPattern > 0 ? () => pn.selectPattern(p.currentPattern - 1) : null,
            ),
            gap(Sp.x1),
            Mm6Dropdown<int>(
              width: 150,
              value: p.currentPattern,
              hint: l.rackPatternHint,
              options: [for (var i = 0; i < p.patterns.length; i++) (i, p.patterns[i].name)],
              onChanged: pn.selectPattern,
            ),
            gap(Sp.x1),
            Mm6Button(
              icon: Mm6Icons.chevronRight,
              iconSize: 14,
              minWidth: 24,
              height: 26,
              semanticLabel: l.rackNextPattern,
              hint: l.rackNextPattern,
              onPressed: p.currentPattern < p.patterns.length - 1 ? () => pn.selectPattern(p.currentPattern + 1) : null,
            ),
            gap(Sp.x1),
            Mm6Button(
              icon: Mm6Icons.plus,
              iconSize: 14,
              minWidth: 24,
              height: 26,
              semanticLabel: l.rackAddPattern,
              hint: l.rackAddPattern,
              onPressed: pn.addPattern,
            ),
            gap(Sp.x1),
            Mm6MenuButton(
              icon: Mm6Icons.chevronDown,
              hint: l.rackPatternMenu,
              semanticLabel: l.rackPatternMenu,
              entries: () => [
                Mm6MenuEntry(
                  label: l.rackRenamePattern,
                  onSelected: () async {
                    final name = await showTextInputDialog(
                      context,
                      title: l.rackRenamePattern,
                      initial: p.pattern.name,
                      okLabel: l.dialogOk,
                      cancelLabel: l.dialogCancel,
                    );
                    if (name != null) pn.renamePattern(name);
                  },
                ),
                Mm6MenuEntry(label: l.rackClonePattern, onSelected: pn.clonePattern),
                Mm6MenuEntry(label: l.rackDeletePattern, onSelected: p.patterns.length > 1 ? pn.deletePattern : null),
              ],
            ),
            divider(),
            _Caption(l.rackSteps),
            gap(Sp.x1),
            _Stepper(
              value: p.pattern.steps,
              min: 1,
              max: RackGeometry.maxSteps,
              text: s.uiDigits('${p.pattern.steps}'),
              hint: l.rackStepsHint,
              onChanged: pn.setPatternSteps,
            ),
            divider(),
            AutoControl(
              target: swingTarget,
              name: l.rackSwing,
              value: p.swing,
              onChanged: (v) => pn.setSwing(v),
              onChangeEnd: (_) => pn.seal(),
              builder: (context, b) => Mm6Knob(
                value: b.value,
                automated: b.automated,
                defaultValue: 0,
                size: 24,
                label: l.rackSwing,
                showLabel: false,
                hint: l.rackSwingHint,
                valueText: (v) => s.uiDigits('${(v * 100).round()}%'),
                onChanged: b.onChanged,
                onChangeEnd: b.onChangeEnd,
              ),
            ),
            gap(Sp.x1),
            _Caption(l.rackSwing),
            divider(),
            for (final (lane, label) in [
              (StepLane.velocity, l.rackGraphVelocity),
              (StepLane.pan, l.rackGraphPan),
              (StepLane.pitch, l.rackGraphPitch),
            ]) ...[
              Mm6Button(
                label: label,
                dense: true,
                height: 26,
                selected: view.graphLane == lane,
                hint: l.rackGraphHint,
                onPressed: () => vn.showGraph(lane),
              ),
              gap(Sp.x1),
            ],
            if (groups.isNotEmpty) ...[
              divider(),
              Mm6Dropdown<String>(
                width: 140,
                value: view.group,
                hint: l.rackGroupHint,
                options: [('', l.rackGroupAll), for (final g in groups) (g, g)],
                onChanged: vn.setGroup,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Add channel" menu: built-in sounds and "load file".
List<Mm6MenuEntry> _addChannelEntries(BuildContext context, WidgetRef ref, {int? after}) {
  final l = L10n.of(context);
  final engine = ref.read(engineApiProvider);
  final pn = ref.read(projectProvider.notifier);
  void addInstrument(Instrument inst, String name) {
    final id = pn.addInstrumentChannel(inst, name, after: after);
    ref.read(rackViewProvider.notifier).select(id);
  }

  return [
    Mm6MenuEntry(
      label: l.instTrio,
      children: [
        for (final p in trioPresets)
          Mm6MenuEntry(
            label: p.name,
            onSelected: () => addInstrument(Instrument.trio(p.values, p.name), p.name == 'Init' ? l.instTrio : p.name),
          ),
      ],
    ),
    Mm6MenuEntry(
      label: l.instOrbit,
      children: [
        for (final p in orbitPresets)
          Mm6MenuEntry(
            label: p.name,
            onSelected: () =>
                addInstrument(Instrument.orbit(p.values, p.name), p.name == 'Init' ? l.instOrbit : p.name),
          ),
      ],
    ),
    Mm6MenuEntry(label: l.instKit, onSelected: () => addInstrument(Instrument.kit(), l.instKit)),
    Mm6MenuEntry(
      label: l.instSoundFontLoad,
      onSelected: () async {
        final inst = await pickSoundFont(context, ref);
        if (inst == null) return;
        addInstrument(inst, inst.presetName.isEmpty ? l.instSoundFont : inst.presetName);
      },
    ),
    Mm6MenuEntry(
      label: l.rackLoadFile,
      onSelected: () async {
        final info = await pickAndLoadSample(context, ref);
        if (info == null) return;
        final id = pn.addChannel(sampleId: info.id, name: info.name, after: after);
        ref.read(rackViewProvider.notifier).select(id);
      },
    ),
    Mm6MenuEntry(
      label: l.rackBuiltinSounds,
      children: [
        for (final b in engine.builtinSounds())
          Mm6MenuEntry(
            label: builtinSoundName(l, b.id) ?? b.name,
            onSelected: () {
              final id = pn.addChannel(sampleId: b.id, name: builtinSoundName(l, b.id) ?? b.name, after: after);
              ref.read(rackViewProvider.notifier).select(id);
            },
          ),
      ],
    ),
  ];
}

/// Opens the file dialog and decodes the chosen file in the engine.
/// Shows an error dialog when decoding fails; null on cancel/failure.
Future<SampleInfo?> pickAndLoadSample(BuildContext context, WidgetRef ref) async {
  final l = L10n.of(context);
  final path = await ref.read(openFileDialogProvider)(FileKind(l.fileKindAudio, audioExtensions));
  if (path == null) return null;
  try {
    return await ref.read(engineApiProvider).loadSample(path);
  } catch (e) {
    if (context.mounted) {
      await showMessageDialog(
        context,
        title: l.rackLoadFile,
        message: l.rackLoadFailed(path, '$e'),
        okLabel: l.dialogOk,
      );
    }
    return null;
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Text(
      t.isPersian ? text : text.toUpperCase(),
      style: t.label.copyWith(color: context.colors.text3, fontSize: 10),
    );
  }
}

/// [−] value [+] with drag/scroll on the value.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.min,
    required this.max,
    required this.text,
    required this.onChanged,
    this.hint,
  });

  final int value;
  final int min;
  final int max;
  final String text;
  final String? hint;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget body = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Mm6Button(
          icon: Mm6Icons.minus,
          iconSize: 12,
          minWidth: 22,
          height: 26,
          semanticLabel: '−',
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) onChanged((value + (e.scrollDelta.dy < 0 ? 1 : -1)).clamp(min, max));
          },
          child: Container(
            width: 36,
            height: 26,
            alignment: Alignment.center,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: Radii.controlBr,
              border: Border.all(color: c.hairline),
            ),
            child: Text(text, style: context.type.mono(12).copyWith(color: c.text1)),
          ),
        ),
        Mm6Button(
          icon: Mm6Icons.plus,
          iconSize: 12,
          minWidth: 22,
          height: 26,
          semanticLabel: '+',
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
    if (hint != null) body = Hint(message: hint!, child: body);
    return body;
  }
}

/// One channel: mute LED, pan, volume, insert, name button, steps.
class ChannelRow extends ConsumerWidget {
  const ChannelRow({
    super.key,
    required this.channel,
    required this.pattern,
    required this.steps,
    required this.cellWidth,
    required this.anySolo,
    required this.selected,
  });

  final Channel channel;
  final Pattern pattern;
  final int steps;
  final double cellWidth;
  final bool anySolo;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final p = channel.params;
    final audible = !p.mute && (!anySolo || p.solo);
    final id = channel.id;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
      child: Row(
        children: [
          SizedBox(
            width: RackGeometry.headerWidth,
            child: Row(
              children: [
                MuteLed(
                  audible: audible,
                  solo: p.solo,
                  hint: l.rackMuteHint,
                  onToggleMute: () => pn.toggleMute(id),
                  onToggleSolo: () => pn.toggleSolo(id),
                ),
                const SizedBox(width: Sp.x2),
                AutoControl(
                  target: channelTarget(id, 'pan'),
                  name: '${channel.name} · ${l.csPan}',
                  value: (p.pan + 1) / 2,
                  onChanged: (v) => pn.setParams(id, (x) => x.copyWith(pan: v * 2 - 1), mergeKey: 'pan:$id'),
                  onChangeEnd: (_) => pn.seal(),
                  builder: (context, b) => Mm6Knob(
                    value: b.value,
                    automated: b.automated,
                    defaultValue: 0.5,
                    bipolar: true,
                    size: 22,
                    label: l.csPan,
                    showLabel: false,
                    hint: l.rackPanHint,
                    valueText: (v) => panText(s, v * 2 - 1),
                    onChanged: b.onChanged,
                    onChangeEnd: b.onChangeEnd,
                  ),
                ),
                const SizedBox(width: Sp.x1),
                AutoControl(
                  target: channelTarget(id, 'vol'),
                  name: '${channel.name} · ${l.csVolume}',
                  value: p.volume,
                  onChanged: (v) => pn.setParams(id, (x) => x.copyWith(volume: v), mergeKey: 'vol:$id'),
                  onChangeEnd: (_) => pn.seal(),
                  builder: (context, b) => Mm6Knob(
                    value: b.value,
                    automated: b.automated,
                    defaultValue: 0.78,
                    size: 22,
                    label: l.csVolume,
                    showLabel: false,
                    hint: l.rackVolumeHint,
                    valueText: (v) => volumeText(s, v),
                    onChanged: b.onChanged,
                    onChangeEnd: b.onChangeEnd,
                  ),
                ),
                const SizedBox(width: Sp.x2),
                InsertBox(
                  value: p.insert,
                  text: insertText(s, p.insert),
                  hint: l.rackInsertHint,
                  onChanged: (v) => pn.setParams(id, (x) => x.copyWith(insert: v), mergeKey: 'insert:$id'),
                ),
                const SizedBox(width: Sp.x2),
                Expanded(
                  child: ChannelNameButton(channel: channel, selected: selected),
                ),
                const SizedBox(width: Sp.x2),
              ],
            ),
          ),
          if (isStepLike(pattern.notesOf(id)))
            Hint(
              message: l.rackStepsGridHint,
              child: StepRow(channel: channel, pattern: pattern, steps: steps, cellWidth: cellWidth, dim: !audible),
            )
          else
            Hint(
              message: l.rackMiniRollHint,
              child: MiniRoll(channel: channel, pattern: pattern, width: steps * cellWidth, dim: !audible),
            ),
        ],
      ),
    );
  }
}

String panText(AppSettings s, double pan) {
  final pct = (pan.abs() * 100).round();
  if (pct == 0) return 'C';
  return s.uiDigits('${pan < 0 ? 'L' : 'R'}$pct');
}

String volumeText(AppSettings s, double v) {
  final g = (v / 0.8) * (v / 0.8);
  if (g <= 1e-5) return '-∞ dB';
  final db = 20 * math.log(g) / math.ln10;
  return s.uiDigits('${plusSigned(fixedBy(db, (_) => 1))} dB');
}

String insertText(AppSettings s, int insert) => insert == 0 ? '—' : s.uiDigits(insert.toString().padLeft(2, '0'));

/// Small square LED: lit = audible. Click mutes, right-click solos.
class MuteLed extends StatelessWidget {
  const MuteLed({
    super.key,
    required this.audible,
    required this.solo,
    required this.onToggleMute,
    required this.onToggleSolo,
    this.hint,
  });

  final bool audible;
  final bool solo;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSolo;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget led = Semantics(
      toggled: audible,
      button: true,
      label: hint,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onToggleMute,
          onSecondaryTap: onToggleSolo,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: audible ? c.meterLow : c.surface3,
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: solo ? c.accent : c.hairline, width: solo ? 2 : 1),
            ),
          ),
        ),
      ),
    );
    if (hint != null) led = Hint(message: hint!, child: led);
    return led;
  }
}

/// Mixer insert number: drag vertically or scroll to change (— = master).
class InsertBox extends ConsumerStatefulWidget {
  const InsertBox({super.key, required this.value, required this.text, required this.onChanged, this.hint});

  final int value;
  final String text;
  final ValueChanged<int> onChanged;
  final String? hint;

  @override
  ConsumerState<InsertBox> createState() => _InsertBoxState();
}

class _InsertBoxState extends ConsumerState<InsertBox> {
  double _drag = 0;

  void _set(int v) => widget.onChanged(v.clamp(0, mixerInsertCount - 1));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    // The box shows the number; its hint and screen-reader value name the
    // insert as the mixer does ("Drums", "Insert 3", "Master").
    final insert = widget.value.clamp(0, mixerInsertCount - 1);
    final name = ref.watch(projectProvider.select((p) => insertName(l, s, p.mixer[insert], insert)));
    Widget box = MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) _set(widget.value + (e.scrollDelta.dy < 0 ? 1 : -1));
        },
        child: GestureDetector(
          onVerticalDragStart: (_) => _drag = widget.value.toDouble(),
          onVerticalDragUpdate: (d) {
            _drag -= d.delta.dy / 6;
            if (_drag.round() != widget.value) _set(_drag.round());
          },
          onDoubleTap: () => _set(0),
          child: Container(
            width: 28,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.displayBg,
              borderRadius: Radii.controlBr,
              border: Border.all(color: c.hairline),
            ),
            child: Text(
              widget.text,
              style: context.type
                  .mono(11, weight: FontWeight.w600)
                  .copyWith(color: widget.value == 0 ? Mm6Colors.dark.text3 : c.segmentOn),
            ),
          ),
        ),
      ),
    );
    box = Hint(message: widget.hint == null ? name : '$name · ${widget.hint}', child: box);
    return Semantics(
      slider: true,
      value: name,
      increasedValue: '${(widget.value + 1).clamp(0, mixerInsertCount - 1)}',
      decreasedValue: '${(widget.value - 1).clamp(0, mixerInsertCount - 1)}',
      onIncrease: () => _set(widget.value + 1),
      onDecrease: () => _set(widget.value - 1),
      child: box,
    );
  }
}

/// Channel name: press to preview the sound and select; double-click for
/// settings; right-click for the channel menu.
class ChannelNameButton extends ConsumerStatefulWidget {
  const ChannelNameButton({super.key, required this.channel, required this.selected});
  final Channel channel;
  final bool selected;

  @override
  ConsumerState<ChannelNameButton> createState() => _ChannelNameButtonState();
}

class _ChannelNameButtonState extends ConsumerState<ChannelNameButton> {
  bool _down = false;
  bool _hover = false;

  void _press(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton) return;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    ref.read(rackViewProvider.notifier).select(widget.channel.id, additive: ctrl);
    ref.read(engineApiProvider).noteOn(widget.channel.id, defaultStepKey, defaultVelocity);
    setState(() => _down = true);
  }

  void _release() {
    if (!_down) return;
    ref.read(engineApiProvider).noteOff(widget.channel.id, defaultStepKey);
    setState(() => _down = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final ch = widget.channel;
    final color = c.paletteAt(ch.color);
    final missing = ref.watch(missingSamplesProvider).contains(ch.sampleId);
    final bg = _down || _hover || widget.selected ? c.surface3 : c.surface2;
    return Hint(
      message: l.rackNameHint,
      child: Mm6ContextMenu(
        entries: () => channelMenuEntries(context, ref, ch),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Listener(
            onPointerDown: _press,
            onPointerUp: (_) => _release(),
            onPointerCancel: (_) => _release(),
            child: GestureDetector(
              onDoubleTap: () => showInstrumentEditor(context, ref, ch.id),
              child: Semantics(
                button: true,
                selected: widget.selected,
                label: ch.name,
                child: Container(
                  height: 22,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: Radii.controlBr,
                    border: Border.all(color: widget.selected ? c.accent : c.hairline),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 4,
                        margin: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1)),
                      ),
                      const SizedBox(width: Sp.x1),
                      Expanded(
                        child: Text(
                          ch.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.type.sm.copyWith(color: missing ? c.recordText : c.text1, height: 1.1),
                        ),
                      ),
                      if (ch.group.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: Sp.x1),
                          child: Text(ch.group, style: context.type.mono(9).copyWith(color: c.text3)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the piano roll for a channel (it edits the selected channel).
void openPianoRoll(WidgetRef ref, int channelId) {
  ref.read(rackViewProvider.notifier).select(channelId);
  ref.read(workspaceProvider.notifier).activateTab(PanelId.pianoRoll);
}

/// Right-click menu of a channel.
List<Mm6MenuEntry> channelMenuEntries(BuildContext context, WidgetRef ref, Channel ch) {
  final l = L10n.of(context);
  final s = ref.read(settingsProvider);
  final c = context.colors;
  final pn = ref.read(projectProvider.notifier);
  final p = ref.read(projectProvider);
  final engine = ref.read(engineApiProvider);
  final id = ch.id;
  final index = p.indexOfChannel(id);
  final view = ref.read(rackViewProvider);
  final targets = view.selected.contains(id) && view.selected.length > 1 ? view.selected : {id};
  return [
    Mm6MenuEntry(label: l.chSettings, onSelected: () => showInstrumentEditor(context, ref, id)),
    Mm6MenuEntry(label: l.chPianoRoll, shortcut: 'F7', onSelected: () => openPianoRoll(ref, id)),
    Mm6MenuEntry(
      label: l.chRename,
      onSelected: () async {
        final name = await showTextInputDialog(
          context,
          title: l.chRename,
          initial: ch.name,
          okLabel: l.dialogOk,
          cancelLabel: l.dialogCancel,
        );
        if (name != null) pn.renameChannel(id, name);
      },
    ),
    Mm6MenuEntry(
      label: l.chColor,
      children: [
        for (var i = 0; i < c.palette.length; i++)
          Mm6MenuEntry(
            label: s.uiDigits(l.chColorN(i + 1)),
            swatch: c.palette[i],
            checked: ch.color == i,
            onSelected: () => pn.setChannelColor(id, i),
          ),
      ],
    ),
    Mm6MenuEntry(
      label: l.chGroup,
      children: [
        Mm6MenuEntry(label: l.chGroupNone, checked: ch.group.isEmpty, onSelected: () => pn.setChannelGroup(id, '')),
        for (final g in p.groups)
          Mm6MenuEntry(label: g, checked: ch.group == g, onSelected: () => pn.setChannelGroup(id, g)),
        Mm6MenuEntry(
          label: l.chGroupNew,
          onSelected: () async {
            final g = await showTextInputDialog(
              context,
              title: l.chGroupNew,
              initial: '',
              okLabel: l.dialogOk,
              cancelLabel: l.dialogCancel,
            );
            if (g != null && g.trim().isNotEmpty) pn.setChannelGroup(id, g);
          },
        ),
      ],
    ),
    Mm6MenuEntry(
      label: l.chFill,
      children: [
        for (final n in const [1, 2, 4, 8])
          Mm6MenuEntry(label: s.uiDigits(l.chFillEvery(n)), onSelected: () => pn.fillEvery(id, n)),
      ],
    ),
    Mm6MenuEntry(label: l.chShiftLeft, onSelected: () => pn.shiftSteps(id, -1)),
    Mm6MenuEntry(label: l.chShiftRight, onSelected: () => pn.shiftSteps(id, 1)),
    Mm6MenuEntry(label: l.chClear, onSelected: () => pn.clearChannel(id)),
    if (ch.isSampler)
      Mm6MenuEntry(
        label: l.chReplaceSample,
        children: [
          Mm6MenuEntry(
            label: l.rackLoadFile,
            onSelected: () async {
              final info = await pickAndLoadSample(context, ref);
              if (info != null) pn.setChannelSample(id, sampleId: info.id, name: info.name, rootKey: 60);
            },
          ),
          for (final b in engine.builtinSounds())
            Mm6MenuEntry(
              label: builtinSoundName(l, b.id) ?? b.name,
              checked: ch.sampleId == b.id,
              onSelected: () =>
                  pn.setChannelSample(id, sampleId: b.id, name: builtinSoundName(l, b.id) ?? b.name, rootKey: 60),
            ),
        ],
      ),
    Mm6MenuEntry(
      label: l.chAddAfter,
      children: _addChannelEntries(context, ref, after: id),
    ),
    Mm6MenuEntry(label: l.chClone, onSelected: () => pn.cloneChannel(id)),
    Mm6MenuEntry(label: l.chMoveUp, onSelected: index > 0 ? () => pn.moveChannel(id, -1) : null),
    Mm6MenuEntry(label: l.chMoveDown, onSelected: index < p.channels.length - 1 ? () => pn.moveChannel(id, 1) : null),
    Mm6MenuEntry(
      label: targets.length > 1 ? s.uiDigits(l.chDeleteN(targets.length)) : l.chDelete,
      onSelected: () {
        pn.deleteChannels(targets);
        ref.read(rackViewProvider.notifier).clearSelection();
      },
    ),
  ];
}

/// The step cells of one channel. Click toggles, drag paints the state of
/// the first cell, right-drag erases. One drag = one undo step.
class StepRow extends ConsumerStatefulWidget {
  const StepRow({
    super.key,
    required this.channel,
    required this.pattern,
    required this.steps,
    required this.cellWidth,
    this.dim = false,
  });

  final Channel channel;
  final Pattern pattern;
  final int steps;
  final double cellWidth;
  final bool dim;

  @override
  ConsumerState<StepRow> createState() => _StepRowState();
}

class _StepRowState extends ConsumerState<StepRow> {
  bool? _paint;
  int _last = -1;
  int _stroke = 0;

  int _stepAt(Offset p) => (p.dx / widget.cellWidth).floor();

  void _down(PointerDownEvent e) {
    final step = _stepAt(e.localPosition);
    if (step < 0 || step >= widget.steps) return;
    final pn = ref.read(projectProvider.notifier);
    _stroke++;
    if (e.buttons == kSecondaryMouseButton) {
      _paint = false;
    } else if (e.buttons == kPrimaryButton) {
      _paint = widget.pattern.stepNote(widget.channel.id, step) == null;
    } else {
      return;
    }
    _last = step;
    pn.setStep(widget.channel.id, step, _paint!, mergeKey: 'paint:${widget.channel.id}:$_stroke');
  }

  void _move(PointerMoveEvent e) {
    final paint = _paint;
    if (paint == null) return;
    final step = _stepAt(e.localPosition).clamp(0, widget.steps - 1);
    if (step == _last) return;
    final pn = ref.read(projectProvider.notifier);
    // Fill every cell between the last and this one (fast drags skip cells).
    final dir = step > _last ? 1 : -1;
    for (var s = _last + dir; s != step + dir; s += dir) {
      pn.setStep(widget.channel.id, s, paint, mergeKey: 'paint:${widget.channel.id}:$_stroke');
    }
    _last = step;
  }

  void _up() {
    if (_paint == null) return;
    _paint = null;
    _last = -1;
    ref.read(projectProvider.notifier).seal();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final width = widget.cellWidth * widget.steps;
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _up(),
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(width, RackGeometry.rowHeight),
            painter: StepRowPainter(
              notes: widget.pattern.notesOf(widget.channel.id),
              steps: widget.steps,
              cellWidth: widget.cellWidth,
              on: c.paletteAt(widget.channel.color),
              offA: c.surface2,
              offB: c.surface3,
              edge: c.hairline,
              dim: widget.dim,
            ),
          ),
        ),
      ),
    );
  }
}

class StepRowPainter extends CustomPainter {
  StepRowPainter({
    required this.notes,
    required this.steps,
    required this.cellWidth,
    required this.on,
    required this.offA,
    required this.offB,
    required this.edge,
    required this.dim,
  });

  final List<Note> notes;
  final int steps;
  final double cellWidth;
  final Color on;
  final Color offA;
  final Color offB;
  final Color edge;
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    const vPad = 5.0;
    final h = size.height - vPad * 2;
    final paint = Paint();
    final stepOn = List<Note?>.filled(steps, null);
    for (final n in notes) {
      if (n.start % stepTicks == 0) {
        final s = n.start ~/ stepTicks;
        if (s < steps) stepOn[s] = n;
      }
    }
    final r = Radius.circular(math.min(2.0, cellWidth / 6));
    for (var s = 0; s < steps; s++) {
      final rect = Rect.fromLTWH(s * cellWidth + 1, vPad, cellWidth - 2, h);
      final n = stepOn[s];
      if (n == null) {
        paint.color = (s ~/ 4).isEven ? offA : offB;
        canvas.drawRRect(RRect.fromRectAndRadius(rect, r), paint);
      } else {
        final alpha = (0.35 + 0.65 * n.velocity) * (dim ? 0.45 : 1);
        paint.color = on.withValues(alpha: alpha);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, r), paint);
        // Pitched steps get a small notch at the top.
        if (n.key != defaultStepKey && cellWidth > 10) {
          paint.color = edge;
          canvas.drawRect(Rect.fromLTWH(rect.left + 2, rect.top + 2, rect.width - 4, 2), paint);
        }
      }
    }
    // Off-grid notes (from the piano roll) as thin ticks along the bottom.
    paint.color = on.withValues(alpha: dim ? 0.4 : 0.9);
    for (final n in notes) {
      if (n.start % stepTicks != 0 && n.start < steps * stepTicks) {
        final x = n.start / stepTicks * cellWidth;
        canvas.drawRect(Rect.fromLTWH(x, size.height - vPad - 2, 2, 2), paint);
      }
    }
  }

  @override
  bool shouldRepaint(StepRowPainter old) =>
      !identical(old.notes, notes) ||
      old.steps != steps ||
      old.cellWidth != cellWidth ||
      old.on != on ||
      old.offA != offA ||
      old.dim != dim;
}

/// Highlights the step under the playhead while the current pattern plays.
class _PlayheadOverlay extends ConsumerWidget {
  const _PlayheadOverlay({required this.cell, required this.steps, required this.patternTicks});
  final double cell;
  final int steps;
  final int patternTicks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(enginePlayingProvider);
    final songMode = ref.watch(transportProvider.select((t) => t.songMode));
    final ticks = ref.watch(playheadProvider);
    final c = context.colors;
    final step = playing && !songMode && patternTicks > 0 ? (ticks % patternTicks) ~/ stepTicks : -1;
    return CustomPaint(
      painter: _PlayheadPainter(step: step < steps ? step : -1, cell: cell, color: c.accent),
    );
  }
}

class _PlayheadPainter extends CustomPainter {
  _PlayheadPainter({required this.step, required this.cell, required this.color});
  final int step;
  final double cell;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (step < 0) return;
    final x = step * cell;
    canvas.drawRect(Rect.fromLTWH(x, 0, cell, size.height), Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawRect(Rect.fromLTWH(x, 0, cell, 2), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PlayheadPainter old) => old.step != step || old.cell != cell || old.color != color;
}
