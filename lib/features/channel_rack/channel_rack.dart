import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/units.dart';
import '../../core/values.dart';
import '../../design/adjustable.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../design/pressable.dart';
import '../../design/shape_batch.dart';
import '../../design/spoken.dart';
import '../../design/still.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart';
import '../automation/auto_control.dart';
import '../automation/automation_state.dart' show midiLearnProvider;
import '../browser/browser_actions.dart';
import '../browser/browser_drop.dart';
import '../transport/transport_state.dart';
import '../instruments/channel_window.dart';
import '../instruments/instrument_editor.dart';
import '../mixer/mixer_state.dart' show insertName;
import '../plugins/plugin_menu.dart';
import '../plugins/plugin_state.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/editor_commands.dart' show CopiedNotes, clipboardProvider;
import '../shortcuts/shortcuts_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart';
import 'mini_roll.dart';
import 'rack_commands.dart';
import 'rack_state.dart';
import 'step_graph.dart';

/// Fixed geometry of the rack. The step grid fills the remaining width.
abstract final class RackGeometry {
  static const double rowHeight = RackViewNotifier.rowHeight;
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
    // The rows and the graph watch their own channel: an edit rebuilds
    // what it changes and not the whole rack.
    final (group, graph) = ref.watch(rackViewProvider.select((v) => (v.group, v.graphLane != null)));
    final shown = ref
        .watch(projectProvider.select((p) => Values([for (final ch in channelsIn(p.channels, group)) ch.id])))
        .items;
    final (patternSteps, empty) = ref.watch(projectProvider.select((p) => (p.pattern.steps, p.channels.isEmpty)));
    final l = L10n.of(context);
    final c = context.colors;
    final steps = math.min(patternSteps, RackGeometry.maxSteps);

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
              onDropAll: (all, _) async {
                for (final e in all) {
                  if (context.mounted) await addChannelFromBrowser(context, ref, e);
                }
              },
              child: _RackKeys(
                steps: steps,
                builder: (context, box, scroller) {
                  if (empty) {
                    return Center(
                      child: Text(l.rackEmpty, style: context.type.sm.copyWith(color: c.text3)),
                    );
                  }
                  const chrome = RackGeometry.headerWidth + Sp.x2 * 2;
                  final cell = RackGeometry.cellWidth(box.maxWidth - chrome, steps);
                  final contentWidth = math.max(box.maxWidth, chrome + cell * steps);
                  Widget content = SizedBox(
                    width: contentWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Stack(
                            children: [
                              ListView.builder(
                                controller: scroller,
                                padding: const EdgeInsets.symmetric(vertical: Sp.x1),
                                itemExtent: RackGeometry.rowHeight,
                                itemCount: shown.length,
                                addRepaintBoundaries: false,
                                itemBuilder: (context, i) {
                                  final id = shown[i];
                                  Channel? channel() => ref.read(projectProvider).channelById(id);
                                  // A sound dropped on a sampler replaces its sample.
                                  return Still(
                                    key: ValueKey(id),
                                    child: BrowserDropTarget(
                                      accept: (e) => e.isSound && (channel()?.isSampler ?? false),
                                      hint: (_) => l.browserDropReplace(channel()?.name ?? ''),
                                      onDrop: (e, _) => replaceChannelSound(context, ref, id, e),
                                      child: ChannelRow(id: id, first: i == 0, steps: steps, cellWidth: cell),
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
                                      patternTicks: patternSteps * stepTicks,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (graph) ...[
                          Container(height: 1, color: c.hairline),
                          _Graph(shown: shown, steps: steps, cellWidth: cell),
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

/// The step graph of the first selected channel, or else of the first one.
class _Graph extends ConsumerWidget {
  const _Graph({required this.shown, required this.steps, required this.cellWidth});

  /// Ids of the channels in the rack.
  final List<int> shown;
  final int steps;
  final double cellWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (lane, selected) = ref.watch(rackViewProvider.select((v) => (v.graphLane, v.selected)));
    final (channels, pattern) = ref.watch(projectProvider.select((p) => (p.channels, p.pattern)));
    if (lane == null || channels.isEmpty) return const SizedBox.shrink();
    Channel? first(bool Function(int id) test) => channels.where((ch) => test(ch.id)).firstOrNull;
    final channel = first(selected.contains) ?? first((id) => id == shown.firstOrNull) ?? channels.first;
    return StepGraph(
      lane: lane,
      channel: channel,
      notes: pattern.notesOf(channel.id),
      steps: steps,
      cellWidth: cellWidth,
    );
  }
}

/// The part of the rack that takes its keys: up and down go through the
/// channels, left and right through the steps.
class _RackKeys extends ConsumerStatefulWidget {
  const _RackKeys({required this.steps, required this.builder});

  final int steps;
  final Widget Function(BuildContext context, BoxConstraints box, ScrollController scroller) builder;

  @override
  ConsumerState<_RackKeys> createState() => _RackKeysState();
}

class _RackKeysState extends ConsumerState<_RackKeys> with KeyMenu {
  final _scroller = ScrollController();
  final _menu = GlobalKey<MenuHostState>();
  late final _view = ref.read(rackViewProvider.notifier);
  late final _focus = ref.read(panelFocusProvider.notifier).nodeOf(PanelId.channelRack);

  @override
  void initState() {
    super.initState();
    _view.scroller = _scroller;
  }

  @override
  void dispose() {
    if (_view.scroller == _scroller) _view.scroller = null;
    _scroller.dispose();
    super.dispose();
  }

  /// The menu of the first selected channel, under its row.
  @override
  bool openKeyMenu() {
    final view = ref.read(rackViewProvider);
    final shown = view.shownOf(ref.read(projectProvider).channels);
    final at = shown.indexWhere((ch) => view.selected.contains(ch.id));
    if (at < 0) return false;
    _view.reveal(at);
    final scrolled = _scroller.hasClients ? _scroller.position.pixels : 0.0;
    final bottom = Sp.x1 + (at + 1) * RackGeometry.rowHeight - scrolled;
    _menu.currentState?.open(Offset(Sp.x2, bottom), channelMenuEntries(context, ref, shown[at]), keyboard: true);
    return true;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    final view = ref.read(rackViewProvider);
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (ref.read(midiLearnProvider) != null) return KeyEventResult.ignored;
      if (!node.hasPrimaryFocus) {
        node.requestFocus();
      } else if (view.cursor != null) {
        _view.setCursor(null);
      } else if (view.selected.isNotEmpty) {
        _view.clearSelection();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    // A knob or button in a row has its own use for the rest.
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    final commands = RackCommands(context, ref);
    switch (k) {
      case LogicalKeyboardKey.arrowUp:
        commands.selectBeside(-1, extend: kb.isShiftPressed);
      case LogicalKeyboardKey.arrowDown:
        commands.selectBeside(1, extend: kb.isShiftPressed);
      case LogicalKeyboardKey.arrowLeft:
        commands.moveCursor(-1, widget.steps);
      case LogicalKeyboardKey.arrowRight:
        commands.moveCursor(1, widget.steps);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when e is KeyDownEvent:
        return commands.toggleStep(widget.steps) ? KeyEventResult.handled : KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => SpokenArea(
    label: L10n.of(context).spokenChannels,
    child: Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: MenuHost(
        key: _menu,
        // An automated knob in a row has the LayoutBuilder laid out again
        // with every frame. The rows are pictures of their own, so nothing
        // is drawn for that in here; the boundary keeps the toolbar out.
        child: RepaintBoundary(
          child: LayoutBuilder(builder: (context, box) => widget.builder(context, box, _scroller)),
        ),
      ),
    ),
  );
}

/// Pattern selector, length, swing, graph lanes, group filter, add channel.
class RackToolbar extends ConsumerWidget {
  const RackToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final (current, steps, swing) = ref.watch(
      projectProvider.select((p) => (p.currentPattern, p.pattern.steps, p.swing)),
    );
    final patterns = ref.watch(projectProvider.select((p) => Values([for (final x in p.patterns) x.name]))).items;
    final groups = ref.watch(projectProvider.select((p) => Values(p.groups))).items;
    final (group, graphLane) = ref.watch(rackViewProvider.select((v) => (v.group, v.graphLane)));
    final pn = ref.read(projectProvider.notifier);
    final vn = ref.read(rackViewProvider.notifier);
    final keys = ref.watch(shortcutsProvider);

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
              hint: keys.hint(l, l.rackPrevPattern, const [AppCommand.previousPattern]),
              onPressed: current > 0 ? () => pn.selectPattern(current - 1) : null,
            ),
            gap(Sp.x1),
            Mm6Dropdown<int>(
              width: 150,
              value: current,
              hint: l.rackPatternHint,
              options: patterns.indexed.toList(),
              onChanged: pn.selectPattern,
            ),
            gap(Sp.x1),
            Mm6Button(
              icon: Mm6Icons.chevronRight,
              iconSize: 14,
              minWidth: 24,
              height: 26,
              semanticLabel: l.rackNextPattern,
              hint: keys.hint(l, l.rackNextPattern, const [AppCommand.nextPattern]),
              onPressed: current < patterns.length - 1 ? () => pn.selectPattern(current + 1) : null,
            ),
            gap(Sp.x1),
            Mm6Button(
              icon: Mm6Icons.plus,
              iconSize: 14,
              minWidth: 24,
              height: 26,
              semanticLabel: l.rackAddPattern,
              hint: keys.hint(l, l.rackAddPattern, const [AppCommand.newPattern]),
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
                      initial: ref.read(projectProvider).pattern.name,
                      okLabel: l.dialogOk,
                      cancelLabel: l.dialogCancel,
                    );
                    if (name != null) pn.renamePattern(name);
                  },
                ),
                Mm6MenuEntry(label: l.rackClonePattern, onSelected: pn.clonePattern),
                Mm6MenuEntry(label: l.rackDeletePattern, onSelected: patterns.length > 1 ? pn.deletePattern : null),
              ],
            ),
            divider(),
            _Caption(l.rackSteps),
            gap(Sp.x1),
            Mm6Stepper(
              label: l.rackSteps,
              value: steps.toDouble(),
              textOf: (v) => s.uiDigits('${v.round()}'),
              next: (dir) => (steps + dir).clamp(1, RackGeometry.maxSteps).toDouble(),
              onChanged: (v) => pn.setPatternSteps(v.round()),
              hint: l.rackStepsHint,
              width: 36,
              buttonWidth: 22,
              iconSize: 12,
              gap: 2,
            ),
            divider(),
            AutoControl(
              target: swingTarget,
              name: l.rackSwing,
              value: swing,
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
                selected: graphLane == lane,
                hint: l.rackGraphHint,
                onPressed: () => vn.showGraph(lane),
              ),
              gap(Sp.x1),
            ],
            if (groups.isNotEmpty) ...[
              divider(),
              Mm6Dropdown<String>(
                width: 140,
                value: group,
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
    ...pluginPickerEntries(
      context,
      ref,
      instruments: true,
      pick: (x) {
        final id = pn.addInstrumentChannel(Instrument.plugin(x.toUse()), x.name, after: after);
        openChannelWindow(ref, id);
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

/// The name printed beside a control, which says it itself.
class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return ExcludeSemantics(
      child: Text(
        t.isPersian ? text : text.toUpperCase(),
        style: t.label.copyWith(color: context.colors.text3, fontSize: 10),
      ),
    );
  }
}

/// One channel: mute LED, pan, volume, insert, name button, steps. It
/// watches its own part of the project only.
class ChannelRow extends ConsumerWidget {
  const ChannelRow({super.key, required this.id, required this.first, required this.steps, required this.cellWidth});

  /// The channel.
  final int id;

  /// The first row of the rack.
  final bool first;
  final int steps;
  final double cellWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channel = ref.watch(projectProvider.select((p) => p.channelById(id)));
    // Just deleted: the rack leaves the row out in the same frame.
    if (channel == null) return const SizedBox.shrink();
    final (notes, lengthTicks, anySolo) = ref.watch(
      projectProvider.select((p) => (p.pattern.notesOf(id), p.pattern.lengthTicks, p.anySolo)),
    );
    final (selected, anySelected, cursor) = ref.watch(
      rackViewProvider.select((v) {
        final on = v.selected.contains(id);
        return (on, v.selected.isNotEmpty, on ? v.cursor : null);
      }),
    );
    // Tab goes through the controls of the selected channels, not of all:
    // up and down bring the keyboard to the others.
    final tabStop = anySelected ? selected : first;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final p = channel.params;
    final audible = !p.mute && (!anySolo || p.solo);
    Widget grid = isStepLike(notes)
        ? Hint(
            message: l.rackStepsGridHint,
            child: StepRow(channel: channel, notes: notes, steps: steps, cellWidth: cellWidth, dim: !audible),
          )
        : Hint(
            message: l.rackMiniRollHint,
            child: MiniRoll(
              channel: channel,
              notes: notes,
              lengthTicks: lengthTicks,
              width: steps * cellWidth,
              dim: !audible,
            ),
          );
    // The step the keyboard is at.
    if (cursor case final at? when at < steps) {
      grid = Stack(
        children: [
          grid,
          Positioned(
            left: at * cellWidth,
            width: cellWidth,
            top: 3,
            bottom: 3,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: context.colors.accent, width: 1.5),
                  borderRadius: Radii.controlBr,
                ),
              ),
            ),
          ),
        ],
      );
    }
    final row = Padding(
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
          grid,
        ],
      ),
    );
    return SpokenGroup(
      label: channel.name,
      selected: selected,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        descendantsAreTraversable: tabStop,
        child: row,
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

/// Small square LED: lit = audible. Click mutes, right-click (Shift+Enter)
/// solos.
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
    final l = L10n.of(context);
    final led = Pressable(
      label: solo ? l.spokenAudibleSolo : l.spokenAudible,
      hint: hint,
      on: audible,
      onPressed: onToggleMute,
      onSecondaryPressed: onToggleSolo,
      builder: (context, _, focused) => Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: audible ? c.meterLow : c.surface3,
          borderRadius: BorderRadius.circular(2),
          border: Border.all(
            color: focused
                ? c.text1
                : solo
                ? c.accent
                : c.hairline,
            width: focused || solo ? 2 : 1,
          ),
        ),
      ),
    );
    return hint == null ? led : Hint(message: hint!, child: led);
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
    String nameOf(Project p, int i) => insertName(l, s, p.mixer[i], i);
    final (name, more, less) = ref.watch(
      projectProvider.select(
        (p) => (
          nameOf(p, insert),
          nameOf(p, math.min(insert + 1, mixerInsertCount - 1)),
          nameOf(p, math.max(insert - 1, 0)),
        ),
      ),
    );
    return Hint(
      message: widget.hint == null ? name : '$name · ${widget.hint}',
      child: Adjustable(
        label: l.csInsert,
        value: name,
        hint: widget.hint,
        more: more,
        less: less,
        onStep: (dir, _) => _set(widget.value + dir),
        onReset: () => _set(0),
        builder: (context, focused) => MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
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
                border: Border.all(color: focused ? c.accent : c.hairline),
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
      ),
    );
  }
}

/// Channel name: press to preview the sound and select; double-click for
/// settings; right-click for the channel menu.
class ChannelNameButton extends ConsumerWidget {
  const ChannelNameButton({super.key, required this.channel, required this.selected});
  final Channel channel;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final ch = channel;
    final missing = ref.watch(missingSamplesProvider).contains(ch.sampleId);
    final view = ref.read(rackViewProvider.notifier);
    // Also needed when the row goes away under the finger.
    final engine = ref.read(engineApiProvider);
    return Hint(
      message: l.rackNameHint,
      child: Mm6ContextMenu(
        entries: () => channelMenuEntries(context, ref, ch),
        child: Holdable(
          label: missing ? l.spokenMissing(ch.name) : ch.name,
          value: ch.group.isEmpty ? null : ch.group,
          hint: l.rackNameHint,
          selected: selected,
          onDown: () {
            view.select(ch.id, additive: HardwareKeyboard.instance.isControlPressed);
            engine.noteOn(ch.id, defaultStepKey, defaultVelocity);
          },
          onUp: () => engine.noteOff(ch.id, defaultStepKey),
          onDoubleTap: () => openChannelWindow(ref, ch.id),
          builder: (context, hover, focused) => Container(
            height: 22,
            decoration: BoxDecoration(
              color: hover || selected ? c.surface3 : c.surface2,
              borderRadius: Radii.controlBr,
              border: Border.all(
                color: focused
                    ? c.text1
                    : selected
                    ? c.accent
                    : c.hairline,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 4,
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: c.paletteAt(ch.color), borderRadius: BorderRadius.circular(1)),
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
    );
  }
}

Future<void> renameChannelDialog(BuildContext context, WidgetRef ref, Channel ch) async {
  final l = L10n.of(context);
  final name = await showTextInputDialog(
    context,
    title: l.chRename,
    initial: ch.name,
    okLabel: l.dialogOk,
    cancelLabel: l.dialogCancel,
  );
  if (name != null) ref.read(projectProvider.notifier).renameChannel(ch.id, name);
}

/// Shows the piano roll for a channel (it edits the selected channel).
void openPianoRoll(WidgetRef ref, int channelId) {
  ref.read(rackViewProvider.notifier).select(channelId);
  ref.read(workspaceProvider.notifier).show(PanelId.pianoRoll);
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
  final keys = ref.read(shortcutsProvider);
  // A command works on the selection; on this channel if it is not in it.
  Mm6MenuEntry entry(AppCommand c, String label, {bool enabled = true}) => Mm6MenuEntry(
    label: label,
    shortcut: keys.label(c),
    onSelected: enabled
        ? () {
            if (!ref.read(rackViewProvider).selected.contains(id)) ref.read(rackViewProvider.notifier).select(id);
            RackCommands(context, ref).run(c);
          }
        : null,
  );
  final hasNotes = targets.any((t) => p.pattern.notesOf(t).isNotEmpty);
  return [
    entry(AppCommand.channelSettings, l.chSettings),
    if (ch.instrument.plugin != null)
      Mm6MenuEntry(
        label: l.plugParameters,
        onSelected: () => ref.read(pluginLinkProvider).showPanel(channelPluginKey(id)),
      ),
    Mm6MenuEntry(
      label: l.chPianoRoll,
      shortcut: keys.label(AppCommand.panelPianoRoll),
      onSelected: () => openPianoRoll(ref, id),
    ),
    Mm6MenuEntry(
      label: l.chRename,
      shortcut: keys.label(AppCommand.renameChannel),
      onSelected: () => renameChannelDialog(context, ref, ch),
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
    entry(AppCommand.cut, l.histCutNotes, enabled: hasNotes),
    entry(AppCommand.copy, l.chCopyNotes, enabled: hasNotes),
    entry(AppCommand.paste, l.histPasteNotes, enabled: ref.read(clipboardProvider) is CopiedNotes),
    entry(AppCommand.delete, l.chClear, enabled: hasNotes),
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
    entry(AppCommand.duplicate, l.chClone),
    entry(AppCommand.channelUp, l.chMoveUp, enabled: index > 0),
    entry(AppCommand.channelDown, l.chMoveDown, enabled: index < p.channels.length - 1),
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
    required this.notes,
    required this.steps,
    required this.cellWidth,
    this.dim = false,
  });

  final Channel channel;
  final List<Note> notes;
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
    // The mouse takes over from the keyboard.
    ref.read(rackViewProvider.notifier).setCursor(null);
    _stroke++;
    if (e.buttons == kSecondaryMouseButton) {
      _paint = false;
    } else if (e.buttons == kPrimaryButton) {
      _paint = ref.read(projectProvider).pattern.stepNote(widget.channel.id, step) == null;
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

  /// What a screen reader calls a step: its number, and how loud it is.
  String _name(L10n l, AppSettings s, int step, Note? note) {
    final number = l.stepN(s.uiDigits('${step + 1}'));
    return note == null ? number : '$number · ${s.uiDigits('${(note.velocity * 100).round()}%')}';
  }

  void _toggle(int step) {
    final pn = ref.read(projectProvider.notifier);
    pn.setStep(widget.channel.id, step, ref.read(projectProvider).pattern.stepNote(widget.channel.id, step) == null);
    pn.seal();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final width = widget.cellWidth * widget.steps;
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _up(),
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: Still(
          child: CustomPaint(
            size: Size(width, RackGeometry.rowHeight),
            painter: StepRowPainter(
              notes: widget.notes,
              steps: widget.steps,
              cellWidth: widget.cellWidth,
              on: c.paletteAt(widget.channel.color),
              offA: c.surface2,
              offB: c.surface3,
              edge: c.hairline,
              outline: c.highContrast ? c.hairline : null,
              dim: widget.dim,
              nameOf: (step, note) => _name(l, s, step, note),
              onToggle: _toggle,
              textDirection: s.shellDirection,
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
    this.outline,
    required this.dim,
    this.nameOf,
    this.onToggle,
    this.textDirection = TextDirection.ltr,
  });

  final List<Note> notes;
  final int steps;
  final double cellWidth;
  final Color on;
  final Color offA;
  final Color offB;
  final Color edge;

  /// Edge of the empty steps; null = their fill is enough.
  final Color? outline;
  final bool dim;

  /// For screen readers: every step is a switch.
  final String Function(int step, Note? note)? nameOf;
  final ValueChanged<int>? onToggle;
  final TextDirection textDirection;

  List<Note?> get _stepNotes {
    final all = List<Note?>.filled(steps, null);
    for (final n in notes) {
      if (n.start % stepTicks == 0) {
        final s = n.start ~/ stepTicks;
        if (s < steps) all[s] = n;
      }
    }
    return all;
  }

  @override
  SemanticsBuilderCallback? get semanticsBuilder => nameOf == null
      ? null
      : (size) => [
          for (final (s, note) in _stepNotes.indexed)
            CustomPainterSemantics(
              key: ValueKey(s),
              rect: Rect.fromLTWH(s * cellWidth, 0, cellWidth, size.height),
              properties: SemanticsProperties(
                label: nameOf!(s, note),
                toggled: note != null,
                textDirection: textDirection,
                onTap: () => onToggle?.call(s),
              ),
            ),
        ];

  @override
  bool shouldRebuildSemantics(StepRowPainter oldDelegate) =>
      !identical(oldDelegate.notes, notes) ||
      oldDelegate.steps != steps ||
      oldDelegate.cellWidth != cellWidth ||
      oldDelegate.textDirection != textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    const vPad = 5.0;
    final bottom = size.height - vPad;
    final marks = ShapeBatch(canvas, shapes: 16);
    final stepOn = _stepNotes;
    final r = Radius.circular(math.min(2.0, cellWidth / 6));
    final (a, b) = (Paint()..color = offA, Paint()..color = offB);
    final line = switch (outline) {
      null => null,
      final color =>
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke,
    };
    for (var s = 0; s < steps; s++) {
      final x0 = s * cellWidth + 1;
      final x1 = x0 + cellWidth - 2;
      final n = stepOn[s];
      canvas.drawRRect(
        RRect.fromLTRBR(x0, vPad, x1, bottom, r),
        n == null
            ? ((s ~/ 4).isEven ? a : b)
            : (Paint()..color = on.withValues(alpha: (0.35 + 0.65 * n.velocity) * (dim ? 0.45 : 1))),
      );
      if (line != null && n == null) {
        canvas.drawRRect(RRect.fromLTRBR(x0 + 0.5, vPad + 0.5, x1 - 0.5, bottom - 0.5, r), line);
      }
      // Pitched steps get a small notch at the top.
      if (n != null && n.key != defaultStepKey && cellWidth > 10) {
        marks.rect(x0 + 2, vPad + 2, x1 - 2, vPad + 4, argb(edge));
      }
    }
    // Off-grid notes (from the piano roll) as thin ticks along the bottom.
    final tick = argb(on, dim ? 0.4 : 0.9);
    for (final n in notes) {
      if (n.start % stepTicks != 0 && n.start < steps * stepTicks) {
        final x = n.start / stepTicks * cellWidth;
        marks.rect(x, bottom - 2, x + 2, bottom, tick);
      }
    }
    marks.flush();
  }

  @override
  bool shouldRepaint(StepRowPainter old) =>
      !identical(old.notes, notes) ||
      old.steps != steps ||
      old.cellWidth != cellWidth ||
      old.on != on ||
      old.offA != offA ||
      old.offB != offB ||
      old.edge != edge ||
      old.outline != outline ||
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
    if (!playing || songMode || patternTicks <= 0) return const SizedBox.shrink();
    // Built again when the step changes, not with every report.
    final step = ref.watch(playheadProvider.select((ticks) => (ticks % patternTicks) ~/ stepTicks));
    return CustomPaint(
      painter: _PlayheadPainter(step: step < steps ? step : -1, cell: cell, color: context.colors.accent),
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
