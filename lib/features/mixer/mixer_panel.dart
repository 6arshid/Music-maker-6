import 'dart:math' as math;

import 'package:flutter/material.dart' show MenuAnchor, MenuController;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/scrolling.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/fader.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/meter.dart';
import '../../design/panel.dart';
import '../../design/pressable.dart';
import '../../design/shape_batch.dart';
import '../../design/spoken.dart';
import '../../design/still.dart';
import '../../engine/audio_input.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../plugins/plugin_menu.dart';
import '../plugins/plugin_state.dart';
import '../automation/auto_control.dart';
import '../automation/automation_state.dart' show automationLanesProvider, automationProvider;
import '../channel_rack/channel_rack.dart' show panText;
import '../recording/recording_state.dart' show inputPeaksProvider;
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/windows_state.dart';
import '../workspace/workspace_state.dart' show PanelId;
import 'fx_window.dart';
import 'mixer_state.dart';

/// Mixer panel: the master and 32 insert strips, and for the selected
/// insert its ten effect slots and its routing.
class MixerPanel extends ConsumerWidget {
  const MixerPanel({super.key});

  /// Below this width the effects and the routing share one column.
  static const _wide = _SlotList.width + _RoutingList.width + MixerStrip.masterWidth + MixerStrip.width * 1.5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the meter feed alive while the mixer is shown.
    ref.watch(mixerMetersProvider);
    // An automated fader has the LayoutBuilder laid out again with every
    // frame: all that is in it are pictures of their own.
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(child: _StripRow()),
          const Hairline(vertical: true),
          if (box.maxWidth < _wide)
            const SizedBox(
              width: _SlotList.width,
              child: Still(child: _SlotsOrRouting()),
            )
          else ...const [
            SizedBox(
              width: _SlotList.width,
              child: Still(child: _SlotList()),
            ),
            Hairline(vertical: true),
            SizedBox(
              width: _RoutingList.width,
              child: Still(child: _RoutingList()),
            ),
          ],
        ],
      ),
    );
  }
}

/// The effects or the routing of the selected insert, one at a time.
class _SlotsOrRouting extends StatefulWidget {
  const _SlotsOrRouting();

  @override
  State<_SlotsOrRouting> createState() => _SlotsOrRoutingState();
}

class _SlotsOrRoutingState extends State<_SlotsOrRouting> {
  bool _routing = false;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: Sp.x1),
          child: Mm6Segmented<bool>(
            dense: true,
            height: 22,
            options: [(false, l.mixEffects), (true, l.mixRouting)],
            value: _routing,
            onChanged: (v) => setState(() => _routing = v),
          ),
        ),
        Expanded(child: _routing ? const _RoutingList() : const _SlotList()),
      ],
    );
  }
}

/// The strips. With the keyboard here, left and right go from strip to
/// strip and up and down move the fader; Tab goes on to the controls of
/// the selected strip.
class _StripRow extends ConsumerStatefulWidget {
  const _StripRow();

  @override
  ConsumerState<_StripRow> createState() => _StripRowState();
}

class _StripRowState extends ConsumerState<_StripRow> with KeyMenu {
  late final _focus = ref.read(panelFocusProvider.notifier).nodeOf(PanelId.mixer);
  final _scroll = ScrollController();
  final _menu = GlobalKey<MenuHostState>();

  /// Where a strip starts and how wide it is.
  static (double, double) _place(int i) => i == masterInsert
      ? (0, MixerStrip.masterWidth)
      : (MixerStrip.masterWidth + Sp.x1 + (i - 1) * MixerStrip.width, MixerStrip.width);

  /// The menu of the selected strip, under its name.
  @override
  bool openKeyMenu() {
    final i = ref.read(mixerSelectionProvider);
    _go(i, say: false);
    final (left, width) = _place(i);
    final x = left - (_scroll.hasClients ? _scroll.position.pixels : 0);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _menu.currentState?.open(
      Offset(rtl ? context.size!.width - x - width : x, _StripHeader.height),
      insertMenuEntries(context, ref, i),
      keyboard: true,
    );
    return true;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed || !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final at = ref.read(mixerSelectionProvider);
    final forward = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        _go(at + forward);
      case LogicalKeyboardKey.arrowLeft:
        _go(at - forward);
      case LogicalKeyboardKey.home:
        _go(masterInsert);
      case LogicalKeyboardKey.end:
        _go(mixerInsertCount - 1);
      case LogicalKeyboardKey.arrowUp:
        _moveFader(at, kb.isShiftPressed ? 0.002 : 0.02);
      case LogicalKeyboardKey.arrowDown:
        _moveFader(at, kb.isShiftPressed ? -0.002 : -0.02);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Selects a strip and scrolls to it.
  void _go(int strip, {bool say = true}) {
    final i = strip.clamp(0, mixerInsertCount - 1);
    ref.read(mixerSelectionProvider.notifier).select(i);
    if (say) {
      announce(
        context,
        insertName(L10n.of(context), ref.read(settingsProvider), ref.read(projectProvider).mixer[i], i),
      );
    }
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final (left, width) = _place(i);
    final to = scrollInto(left, left + width, p.pixels, p.viewportDimension);
    if (to != p.pixels) p.jumpTo(to.clamp(0.0, p.maxScrollExtent));
  }

  void _moveFader(int i, double by) {
    final l = L10n.of(context);
    final s = ref.read(settingsProvider);
    final ins = ref.read(projectProvider).mixer[i];
    final v = (ins.volume + by).clamp(0.0, 1.0);
    final name = insertName(l, s, ins, i);
    ref.read(automationProvider).moved(insertTarget(i, 'vol'), '$name · ${l.csVolume}', v);
    ref.read(projectProvider.notifier).setInsertVolume(i, v);
    announce(context, '${faderDbText(s, v)} dB');
  }

  @override
  Widget build(BuildContext context) {
    return SpokenArea(
      label: L10n.of(context).spokenStrips,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: MenuHost(
          key: _menu,
          child: RawScrollbar(
            controller: _scroll,
            thumbVisibility: true,
            thickness: 6,
            radius: const Radius.circular(Radii.control),
            thumbColor: context.colors.hairline,
            child: ListView.builder(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 8),
              itemCount: mixerInsertCount,
              addRepaintBoundaries: false,
              itemBuilder: (_, i) => Still(
                child: i == masterInsert
                    ? const Padding(
                        padding: EdgeInsetsDirectional.only(end: Sp.x1),
                        child: MixerStrip(index: masterInsert),
                      )
                    : MixerStrip(index: i),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The level under a fader, which goes with the fader.
class _FaderText extends ConsumerWidget {
  const _FaderText({required this.index, required this.color});

  final int index;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final target = insertTarget(index, 'vol');
    final volume = ref.watch(projectProvider.select((p) => p.mixer[index].volume));
    final automated = ref.watch(automationLanesProvider.select((m) => m.containsKey(target)));
    final text = Text(
      faderDbText(s, shownPosition(ref, target, volume)),
      textAlign: TextAlign.center,
      style: context.type.mono(10).copyWith(color: color),
    );
    return SizedBox(
      width: double.infinity,
      height: 14,
      // The fader says it.
      child: ExcludeSemantics(child: automated ? RepaintBoundary(child: text) : text),
    );
  }
}

/// One channel strip.
class MixerStrip extends ConsumerWidget {
  const MixerStrip({super.key, required this.index});
  final int index;

  static const width = 64.0;
  static const masterWidth = 72.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final ins = ref.watch(projectProvider.select((p) => p.mixer[index]));
    final anySolo = ref.watch(projectProvider.select((p) => p.mixer.anySolo));
    final selected = ref.watch(mixerSelectionProvider) == index;
    final pn = ref.read(projectProvider.notifier);
    final meters = ref.watch(mixerMetersProvider);
    final name = insertName(l, s, ins, index);
    final isMaster = index == masterInsert;
    final keys = ref.watch(shortcutsProvider);
    final dim = ins.mute || (anySolo && !ins.solo && !isMaster);
    final color = ins.color >= 0 ? c.paletteAt(ins.color) : null;

    final upper = Column(
      children: [
        _StripHeader(index: index, name: name, number: insertNumber(s, index), color: color, selected: selected),
        _FxDots(insert: ins),
        const SizedBox(height: Sp.x1),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AutoControl(
              target: insertTarget(index, 'pan'),
              name: '$name · ${l.mixPan}',
              value: (ins.pan + 1) / 2,
              onChanged: (v) => pn.setInsertPan(index, v * 2 - 1),
              onChangeEnd: (_) => pn.seal(),
              builder: (context, b) => Mm6Knob(
                value: b.value,
                automated: b.automated,
                defaultValue: 0.5,
                bipolar: true,
                size: 24,
                label: l.mixPan,
                showLabel: false,
                valueText: (v) => panText(s, v * 2 - 1),
                onChanged: b.onChanged,
                onChangeEnd: b.onChangeEnd,
              ),
            ),
            const SizedBox(width: 2),
            AutoControl(
              target: insertTarget(index, 'width'),
              name: '$name · ${l.mixWidth}',
              value: ins.width / 2,
              onChanged: (v) => pn.setInsertWidth(index, v * 2),
              onChangeEnd: (_) => pn.seal(),
              builder: (context, b) => Mm6Knob(
                value: b.value,
                automated: b.automated,
                defaultValue: 0.5,
                bipolar: true,
                size: 24,
                label: l.mixWidth,
                showLabel: false,
                valueText: (v) => s.uiDigits('${(v * 200).round()}%'),
                onChanged: b.onChanged,
                onChangeEnd: b.onChangeEnd,
              ),
            ),
          ],
        ),
        const SizedBox(height: Sp.x1),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 600),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AutoControl(
                    target: insertTarget(index, 'vol'),
                    name: '$name · ${l.csVolume}',
                    value: ins.volume,
                    onChanged: (v) => pn.setInsertVolume(index, v),
                    onChangeEnd: (_) => pn.seal(),
                    builder: (context, b) => Mm6Fader(
                      value: b.value,
                      automated: b.automated,
                      defaultValue: unityVolume,
                      width: 24,
                      label: name,
                      hint: l.mixFaderHint,
                      valueText: (v) => '${faderDbText(s, v)} dB',
                      onChanged: b.onChanged,
                      onChangeEnd: b.onChangeEnd,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Sp.x1),
                    child: LiveLedMeter(repaint: meters.bus(index), read: () => meters.readings(index), width: 9),
                  ),
                ],
              ),
            ),
          ),
        ),
        _FaderText(index: index, color: dim ? c.text3 : c.text2),
        if (!isMaster) ...[_InputRow(index: index), const SizedBox(height: 2)],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SwitchButton(
              icon: Mm6Icons.mute,
              on: ins.mute,
              tone: Mm6ButtonTone.record,
              label: l.mixMute,
              hint: keys.hint(l, l.mixMute, const [AppCommand.muteInsert]),
              onTap: () => pn.toggleInsertMute(index),
            ),
            if (!isMaster) ...[
              const SizedBox(width: 2),
              _SwitchButton(
                icon: Mm6Icons.solo,
                on: ins.solo,
                tone: Mm6ButtonTone.accent,
                label: l.cmdSoloInsert,
                hint: keys.hint(l, l.mixSolo, const [AppCommand.soloInsert]),
                onTap: () => pn.toggleInsertSolo(index, additive: HardwareKeyboard.instance.isControlPressed),
              ),
            ],
            const SizedBox(width: 2),
            _SwitchButton(
              icon: Mm6Icons.polarity,
              on: ins.invert,
              hint: l.mixInvert,
              onTap: () => pn.toggleInsertInvert(index),
            ),
          ],
        ),
      ],
    );

    final strip = SpokenGroup(
      selected: selected,
      label: name,
      child: Container(
        width: isMaster ? masterWidth : width,
        decoration: BoxDecoration(
          color: selected ? c.surface2 : null,
          border: BorderDirectional(
            end: BorderSide(color: c.hairline),
            top: BorderSide(color: selected ? c.accent : const Color(0x00000000), width: 2),
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => ref.read(mixerSelectionProvider.notifier).select(index),
                child: Opacity(opacity: dim ? 0.6 : 1, child: upper),
              ),
            ),
            const SizedBox(height: Sp.x1),
            _RouteControl(target: index),
            const SizedBox(height: Sp.x1),
          ],
        ),
      ),
    );
    // Tab goes through the controls of one strip, not of all 33.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      descendantsAreTraversable: selected,
      child: strip,
    );
  }
}

class _StripHeader extends ConsumerWidget {
  const _StripHeader({
    required this.index,
    required this.name,
    required this.number,
    required this.color,
    required this.selected,
  });

  final int index;
  final String name;
  final String number;
  final Color? color;
  final bool selected;

  static const height = 36.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    return Hint(
      message: l.mixSelectHint,
      child: Mm6ContextMenu(
        entries: () => insertMenuEntries(context, ref, index),
        child: Spoken(
          label: name,
          hint: l.mixSelectHint,
          selected: selected,
          onTap: () => ref.read(mixerSelectionProvider.notifier).select(index),
          child: GestureDetector(
            excludeFromSemantics: true,
            onDoubleTap: () => renameInsertDialog(context, ref, index),
            child: ExcludeSemantics(
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.hairline)),
                ),
                child: Column(
                  children: [
                    Container(height: 3, color: color ?? const Color(0x00000000)),
                    const SizedBox(height: 2),
                    Text(
                      number,
                      style: context.type
                          .mono(10, weight: FontWeight.w600)
                          .copyWith(color: selected ? c.accentText : c.text3),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: context.type.xs.copyWith(color: selected ? c.text1 : c.text2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ten small marks: which slots hold an effect and whether it is on.
class _FxDots extends StatelessWidget {
  const _FxDots({required this.insert});
  final MixerInsert insert;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: SizedBox(
        height: 4,
        child: CustomPaint(
          size: const Size(52, 4),
          painter: _FxDotsPainter(
            states: [
              for (var k = 0; k < fxSlotCount; k++) insert.slot(k) == null ? 0 : (insert.slot(k)!.enabled ? 2 : 1),
            ],
            on: c.accent,
            bypassed: c.text3,
            empty: c.hairline,
            pixel: pixelOf(context),
          ),
        ),
      ),
    );
  }
}

class _FxDotsPainter extends CustomPainter {
  _FxDotsPainter({
    required this.states,
    required this.on,
    required this.bypassed,
    required this.empty,
    required this.pixel,
  });
  final List<int> states;
  final Color on, bypassed, empty;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final batch = ShapeBatch(canvas, shapes: states.length, pixel: pixel);
    // All marks are equally wide, so they stand on whole pixels.
    final pitch = (size.width / states.length / pixel + 1e-4).floorToDouble() * pixel;
    final gap = batch.lineWidth();
    final left = batch.snap((size.width - pitch * states.length + gap) / 2);
    for (var k = 0; k < states.length; k++) {
      final color = switch (states[k]) {
        2 => on,
        1 => bypassed,
        _ => empty,
      };
      batch.rect(left + k * pitch, 0, left + (k + 1) * pitch - gap, size.height, argb(color));
    }
    batch.flush();
  }

  @override
  bool shouldRepaint(_FxDotsPainter old) =>
      !_same(old.states, states) ||
      old.on != on ||
      old.bypassed != bypassed ||
      old.empty != empty ||
      old.pixel != pixel;

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A strip's audio input (menu), record arm, monitoring and input level.
class _InputRow extends ConsumerWidget {
  const _InputRow({required this.index});
  final int index;

  /// Channels the input menu offers at most.
  static const maxChannels = 16;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final ins = ref.watch(projectProvider.select((p) => p.mixer[index]));
    final input = ref.watch(audioInputProvider);
    final pn = ref.read(projectProvider.notifier);
    String ch(int c) => s.uiDigits('${c + 1}');
    final label = !ins.hasInput
        ? '—'
        : ins.stereoInput
        ? '${ch(ins.inputLeft)}–${ch(ins.inputRight)}'
        : ch(ins.inputLeft);
    final channels = (input.channels > 0 ? input.channels : 2).clamp(1, maxChannels);
    final hint = ins.hasInput && !input.open ? '${l.mixInputHint} ${l.recInputClosed}' : l.mixInputHint;
    return Column(
      children: [
        Mm6MenuButton(
          icon: Mm6Icons.mic,
          label: label,
          height: 18,
          minWidth: 58,
          hint: hint,
          semanticLabel: l.mixInput,
          entries: () => [
            Mm6MenuEntry(
              label: l.mixInputNone,
              checked: !ins.hasInput,
              onSelected: () => pn.setInsertInput(index, -1, -1),
            ),
            for (var c = 0; c < channels; c++)
              Mm6MenuEntry(
                label: l.mixInputMono(ch(c)),
                checked: ins.inputLeft == c && !ins.stereoInput,
                onSelected: () => pn.setInsertInput(index, c, -1),
              ),
            for (var c = 0; c + 1 < channels; c += 2)
              Mm6MenuEntry(
                label: l.mixInputStereo(ch(c), ch(c + 1)),
                checked: ins.inputLeft == c && ins.inputRight == c + 1,
                onSelected: () => pn.setInsertInput(index, c, c + 1),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SwitchButton(
              icon: Mm6Icons.record,
              on: ins.arm,
              tone: Mm6ButtonTone.record,
              hint: l.mixArmHint,
              label: l.mixArm,
              onTap: ins.hasInput ? () => pn.toggleInsertArm(index) : null,
            ),
            const SizedBox(width: 2),
            _SwitchButton(
              icon: Mm6Icons.headphones,
              on: ins.monitor,
              tone: Mm6ButtonTone.accent,
              hint: l.mixMonitorHint,
              label: l.mixMonitor,
              onTap: ins.hasInput ? () => pn.toggleInsertMonitor(index) : null,
            ),
            const SizedBox(width: 2),
            _InputLevel(left: ins.inputLeft, right: ins.inputRight),
          ],
        ),
      ],
    );
  }
}

/// Peak of a strip's input channel(s): an 18 px bar.
class _InputLevel extends ConsumerWidget {
  const _InputLevel({required this.left, required this.right});
  final int left;
  final int right;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    var peak = 0.0;
    if (left >= 0) {
      final peaks = ref.watch(inputPeaksProvider);
      for (final ch in [left, right]) {
        if (ch >= 0 && ch < peaks.length && peaks[ch] > peak) peak = peaks[ch];
      }
    }
    final level = peak <= 0 ? 0.0 : ((20 * _log10(peak) + 60) / 60).clamp(0.0, 1.0);
    final color = peak >= 0.99 ? c.meterHigh : (peak >= 0.5 ? c.meterMid : c.meterLow);
    return Container(
      width: 18,
      height: 18,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      alignment: Alignment.bottomCenter,
      child: FractionallySizedBox(
        heightFactor: level,
        widthFactor: 1,
        child: ColoredBox(color: left < 0 ? c.meterOff : color),
      ),
    );
  }

  static double _log10(double x) => x <= 0 ? -10 : (math.log(x) / math.ln10);
}

class _SwitchButton extends StatelessWidget {
  const _SwitchButton({
    required this.icon,
    required this.on,
    required this.hint,
    required this.onTap,
    this.tone = Mm6ButtonTone.normal,
    this.label,
  });

  final Mm6Icons icon;
  final bool on;
  final String hint;
  final VoidCallback? onTap;
  final Mm6ButtonTone tone;

  /// Accessible name (defaults to [hint]).
  final String? label;

  @override
  Widget build(BuildContext context) => Mm6Button(
    icon: icon,
    iconSize: 12,
    selected: on,
    tone: tone,
    hint: hint,
    semanticLabel: label ?? hint,
    height: 18,
    minWidth: 18,
    dense: true,
    onPressed: onTap,
  );
}

/// Route switch on a strip: does the selected insert feed this one?
/// Click toggles an audio route; right-click offers sidechain and "route
/// only"; a small knob sets the send level.
class _RouteControl extends ConsumerWidget {
  const _RouteControl({required this.target});
  final int target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final from = ref.watch(mixerSelectionProvider);
    final state = ref.watch(
      projectProvider.select((p) {
        final m = p.mixer;
        final r = from > masterInsert && from != target ? m[from].route(target) : null;
        return (r, r != null || m.canRoute(from, target));
      }),
    );
    if (from == masterInsert || from == target) return const SizedBox(height: 22);
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final c = context.colors;
    final pn = ref.read(projectProvider.notifier);
    final (route, allowed) = state;
    final names = ref.read(projectProvider).mixer;
    final source = insertName(l, s, names[from], from);
    final dest = insertName(l, s, names[target], target);
    final hint = allowed ? l.mixRouteHint(source, dest) : l.mixRouteBlocked(source, dest);
    return SizedBox(
      height: 22,
      child: Mm6ContextMenu(
        enabled: allowed,
        entries: () => routeMenuEntries(context, ref, from, target),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Mm6Button(
              icon: route?.sidechain ?? false ? Mm6Icons.sidechain : Mm6Icons.route,
              iconSize: 13,
              selected: route != null,
              tone: route?.sidechain ?? false ? Mm6ButtonTone.accent : Mm6ButtonTone.normal,
              hint: hint,
              semanticLabel: hint,
              height: 20,
              minWidth: 24,
              onPressed: allowed ? () => pn.toggleRoute(from, target) : null,
            ),
            if (route != null) ...[
              const SizedBox(width: 2),
              AutoControl(
                target: sendTarget(from, target),
                name: '$source → $dest',
                value: route.level / 2,
                onChanged: (v) => pn.setRouteLevel(from, target, v * 2),
                onChangeEnd: (_) => pn.seal(),
                builder: (context, b) => Mm6Knob(
                  value: b.value,
                  automated: b.automated,
                  defaultValue: 0.5,
                  size: 18,
                  color: route.sidechain ? c.accent : null,
                  label: l.mixSendLevel,
                  showLabel: false,
                  valueText: (v) => s.uiDigits('${(v * 200).round()}%'),
                  onChanged: b.onChanged,
                  onChangeEnd: b.onChangeEnd,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Right-click menu of a route switch.
List<Mm6MenuEntry> routeMenuEntries(BuildContext context, WidgetRef ref, int from, int to) {
  final l = L10n.of(context);
  final pn = ref.read(projectProvider.notifier);
  final route = ref.read(projectProvider).mixer[from].route(to);
  return [
    Mm6MenuEntry(
      label: l.mixAudioTo,
      checked: route != null && !route.sidechain,
      onSelected: () => pn.setRoute(from, to, on: !(route != null && !route.sidechain)),
    ),
    Mm6MenuEntry(
      label: l.mixSidechainTo,
      checked: route?.sidechain ?? false,
      onSelected: () => pn.setRoute(from, to, on: !(route?.sidechain ?? false), sidechain: true),
    ),
    Mm6MenuEntry(label: l.mixRouteOnly, onSelected: () => pn.routeOnly(from, to)),
    if (route != null) Mm6MenuEntry(label: l.mixRemoveRoute, onSelected: () => pn.setRoute(from, to, on: false)),
  ];
}

/// Right-click menu of a strip header.
List<Mm6MenuEntry> insertMenuEntries(BuildContext context, WidgetRef ref, int index) {
  final l = L10n.of(context);
  final c = context.colors;
  final pn = ref.read(projectProvider.notifier);
  final ins = ref.read(projectProvider).mixer[index];
  return [
    Mm6MenuEntry(
      label: l.mixRename,
      shortcut: ref.read(shortcutsProvider).label(AppCommand.renameInsert),
      onSelected: () => renameInsertDialog(context, ref, index),
    ),
    Mm6MenuEntry(
      label: l.mixColor,
      children: [
        Mm6MenuEntry(label: l.mixNoColor, checked: ins.color < 0, onSelected: () => pn.setInsertColor(index, -1)),
        for (var i = 0; i < c.palette.length; i++)
          Mm6MenuEntry(
            label: '${i + 1}',
            swatch: c.palette[i],
            checked: ins.color == i,
            onSelected: () => pn.setInsertColor(index, i),
          ),
      ],
    ),
  ];
}

Future<void> renameInsertDialog(BuildContext context, WidgetRef ref, int index) async {
  final l = L10n.of(context);
  final s = ref.read(settingsProvider);
  final ins = ref.read(projectProvider).mixer[index];
  final name = await showTextInputDialog(
    context,
    title: l.mixRenameTitle,
    initial: insertName(l, s, ins, index),
    okLabel: l.dialogOk,
    cancelLabel: l.dialogCancel,
  );
  if (name != null) ref.read(projectProvider.notifier).renameInsert(index, name);
}

// ---- slots ------------------------------------------------------------------

/// The ten effect slots of the selected insert.
class _SlotList extends ConsumerWidget {
  const _SlotList();

  static const width = 232.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final i = ref.watch(mixerSelectionProvider);
    final ins = ref.watch(projectProvider.select((p) => p.mixer[i]));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(text: '${insertNumber(s, i)} · ${insertName(l, s, ins, i)}', sub: l.mixEffects),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: Sp.x1),
            addRepaintBoundaries: false,
            children: [for (var k = 0; k < fxSlotCount; k++) EffectSlotRow(insert: i, slot: k)],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text, this.sub});
  final String text;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: Row(
        children: [
          if (sub != null) ...[
            Text(t.isPersian ? sub! : sub!.toUpperCase(), style: t.label.copyWith(color: c.text3, fontSize: 10)),
            const SizedBox(width: Sp.x2),
          ],
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.sm.copyWith(color: c.text1),
            ),
          ),
        ],
      ),
    );
  }
}

/// Effect picker grouped by category, with the plugins at the end.
List<Mm6MenuEntry> effectPickerEntries(
  BuildContext context,
  WidgetRef ref, {
  required void Function(int kind) pick,
  required void Function(PluginUse) pickPlugin,
}) {
  final l = L10n.of(context);
  final persian = context.type.isPersian;
  return [
    for (final cat in FxCategory.values)
      Mm6MenuEntry(
        label: fxCategoryName(l, cat),
        children: [
          for (final k in fxKindSpecs)
            if (k.category == cat)
              Mm6MenuEntry(
                label: fxTitle(k, persian: persian),
                onSelected: () => pick(k.code),
              ),
        ],
      ),
    ...pluginPickerEntries(context, ref, pick: (x) => pickPlugin(x.toUse())),
  ];
}

/// One effect slot: power, name (click opens the editor; empty opens the
/// picker), slot mix, and a menu. Effects drag between slots.
class EffectSlotRow extends ConsumerStatefulWidget {
  const EffectSlotRow({super.key, required this.insert, required this.slot});
  final int insert;
  final int slot;

  @override
  ConsumerState<EffectSlotRow> createState() => _EffectSlotRowState();
}

class _EffectSlotRowState extends ConsumerState<EffectSlotRow> {
  final _picker = MenuController();
  bool _keyboard = false;
  bool _hover = false;
  bool _dropTarget = false;

  void _togglePicker() {
    if (_picker.isOpen) return _picker.close();
    setState(() => _keyboard = pressedByKey);
    _picker.open();
  }

  void _add(int kind) {
    final id = ref.read(projectProvider.notifier).addEffect(widget.insert, widget.slot, kind);
    openEffectEditor(ref, id);
  }

  void _addPlugin(PluginUse plugin) {
    final id = ref.read(projectProvider.notifier).addPluginEffect(widget.insert, widget.slot, plugin);
    openEffectEditor(ref, id);
  }

  List<Mm6MenuEntry> _pickerEntries() => effectPickerEntries(context, ref, pick: _add, pickPlugin: _addPlugin);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final fx = ref.watch(projectProvider.select((p) => p.mixer[widget.insert].slot(widget.slot)));
    final pn = ref.read(projectProvider.notifier);
    final persian = context.type.isPersian;
    final number = s.uiDigits('${widget.slot + 1}');
    final hint = l.mixSlotHint(number);
    // A plugin that is missing or did not start.
    final key = fx?.plugin == null ? null : effectPluginKey(fx!.id);
    final broken = ref.watch(pluginViewsProvider.select((m) => m[key]?.broken ?? false));

    Widget name;
    if (fx == null) {
      name = MenuAnchor(
        controller: _picker,
        menuChildren: buildMenuEntries(context, _pickerEntries(), keyboard: _keyboard),
        child: _SlotName(text: l.mixSlotEmpty, empty: true, hover: _hover, hint: hint, onTap: _togglePicker),
      );
    } else {
      final label = _SlotName(
        text: fx.name,
        sub: persian ? fx.spec.fa : fx.spec.en,
        broken: broken,
        bypassed: !fx.enabled,
        hover: _hover,
        hint: hint,
        onTap: () => openEffectEditor(ref, fx.id),
      );
      name = Draggable<int>(
        data: fx.id,
        feedback: _DragChip(text: fx.name),
        childWhenDragging: Opacity(opacity: 0.4, child: label),
        child: label,
      );
    }

    final row = Row(
      children: [
        SizedBox(
          width: 18,
          child: ExcludeSemantics(
            child: Text(number, style: context.type.mono(10).copyWith(color: c.text3)),
          ),
        ),
        Mm6Button(
          icon: Mm6Icons.power,
          iconSize: 12,
          selected: fx?.enabled ?? false,
          hint: l.mixEffectPower,
          semanticLabel: l.mixEffectPower,
          height: 18,
          minWidth: 18,
          onPressed: fx == null ? null : () => pn.setEffectEnabled(fx.id, !fx.enabled),
        ),
        const SizedBox(width: Sp.x1),
        Expanded(child: name),
        const SizedBox(width: Sp.x1),
        SizedBox(
          width: 18,
          child: fx == null
              ? null
              : AutoControl(
                  target: fxMixTarget(fx.id),
                  name: '${fx.name} · ${l.mixSlotMix}',
                  value: fx.mix,
                  onChanged: (v) => pn.setEffectMix(fx.id, v),
                  onChangeEnd: (_) => pn.seal(),
                  builder: (context, b) => Mm6Knob(
                    value: b.value,
                    automated: b.automated,
                    defaultValue: 1,
                    size: 18,
                    label: l.mixSlotMix,
                    showLabel: false,
                    valueText: (v) => s.uiDigits('${(v * 100).round()}%'),
                    onChanged: b.onChanged,
                    onChangeEnd: b.onChangeEnd,
                  ),
                ),
        ),
        const SizedBox(width: 2),
        Mm6MenuButton(
          icon: Mm6Icons.chevronDown,
          height: 18,
          minWidth: 18,
          hint: hint,
          semanticLabel: l.mixSlotMenu(number),
          entries: () => _menu(context, fx),
        ),
      ],
    );

    return Hint(
      message: hint,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: DragTarget<int>(
          onWillAcceptWithDetails: (d) {
            final ok = d.data != fx?.id;
            if (ok != _dropTarget) setState(() => _dropTarget = ok);
            return ok;
          },
          onLeave: (_) => setState(() => _dropTarget = false),
          onAcceptWithDetails: (d) {
            setState(() => _dropTarget = false);
            pn.moveEffectTo(d.data, widget.insert, widget.slot);
          },
          builder: (context, _, _) => Container(
            height: 22,
            margin: const EdgeInsets.only(bottom: 1),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: _dropTarget ? c.accent : const Color(0x00000000), width: 2)),
            ),
            child: SpokenGroup(label: l.mixSlotName(number), child: row),
          ),
        ),
      ),
    );
  }

  List<Mm6MenuEntry> _menu(BuildContext context, EffectSlot? fx) {
    final l = L10n.of(context);
    final pn = ref.read(projectProvider.notifier);
    final i = widget.insert, k = widget.slot;
    if (fx == null) return [Mm6MenuEntry(label: l.mixAddEffect, children: _pickerEntries())];
    return [
      Mm6MenuEntry(label: l.mixOpenEditor, onSelected: () => openEffectEditor(ref, fx.id)),
      if (fx.plugin != null)
        Mm6MenuEntry(
          label: l.plugParameters,
          onSelected: () => ref.read(pluginLinkProvider).showPanel(effectPluginKey(fx.id)),
        ),
      Mm6MenuEntry(
        label: l.mixReplaceEffect,
        children: effectPickerEntries(
          context,
          ref,
          pick: (kind) {
            ref.read(windowsProvider.notifier).close(fx.id);
            _add(kind);
          },
          pickPlugin: (x) {
            ref.read(windowsProvider.notifier).close(fx.id);
            _addPlugin(x);
          },
        ),
      ),
      if (k > 0) Mm6MenuEntry(label: l.mixMoveUp, onSelected: () => pn.moveEffect(i, k, k - 1)),
      if (k < fxSlotCount - 1) Mm6MenuEntry(label: l.mixMoveDown, onSelected: () => pn.moveEffect(i, k, k + 1)),
      if (fx.plugin == null) Mm6MenuEntry(label: l.mixResetEffect, onSelected: () => pn.resetEffect(fx.id)),
      Mm6MenuEntry(label: l.mixRemoveEffect, onSelected: () => pn.removeEffect(i, k)),
    ];
  }
}

class _SlotName extends StatelessWidget {
  const _SlotName({
    required this.text,
    this.sub,
    this.empty = false,
    this.bypassed = false,
    this.broken = false,
    required this.hover,
    required this.hint,
    required this.onTap,
  });

  final String text;
  final String? sub;
  final bool empty;
  final bool bypassed;

  /// It does not run.
  final bool broken;
  final bool hover;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    return Pressable(
      label: sub == null ? text : '$text, $sub',
      hint: hint,
      onPressed: onTap,
      builder: (context, _, focused) => Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
        decoration: BoxDecoration(
          color: empty ? const Color(0x00000000) : (hover ? c.surface3 : c.surface2),
          borderRadius: Radii.controlBr,
          border: Border.all(
            color: focused
                ? c.accent
                : empty && !hover
                ? c.surface3
                : c.hairline,
          ),
        ),
        child: Row(
          children: [
            // A plugin can be called anything, at any length.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (empty ? t.xs : t.sm).copyWith(
                  color: empty || bypassed ? c.text3 : (broken ? c.recordText : c.text1),
                  fontWeight: empty ? FontWeight.w400 : FontWeight.w600,
                  decoration: bypassed ? TextDecoration.lineThrough : null,
                  decorationColor: c.text3,
                ),
              ),
            ),
            if (sub != null) ...[
              const SizedBox(width: Sp.x1),
              Expanded(
                child: Text(
                  sub!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.xs.copyWith(color: c.text3),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DragChip extends StatelessWidget {
  const _DragChip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: 2),
      decoration: BoxDecoration(
        color: c.surface3,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.accent),
      ),
      child: Text(
        text,
        style: context.type.sm.copyWith(color: c.text1, decoration: TextDecoration.none),
      ),
    );
  }
}

// ---- routing ----------------------------------------------------------------

/// Where the selected insert sends its signal and what feeds it.
class _RoutingList extends ConsumerWidget {
  const _RoutingList();

  static const width = 196.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final t = context.type;
    final i = ref.watch(mixerSelectionProvider);
    final mixer = ref.watch(projectProvider.select((p) => p.mixer));
    final ins = mixer[i];
    final pn = ref.read(projectProvider.notifier);

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: Sp.x2, bottom: 2),
      child: Text(t.isPersian ? text : text.toUpperCase(), style: t.label.copyWith(color: c.text3, fontSize: 10)),
    );

    final children = <Widget>[];
    if (i == masterInsert) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: Sp.x2),
          child: Text(l.mixMasterNoRoutes, style: t.xs.copyWith(color: c.text2)),
        ),
      );
    } else {
      children.add(label(l.mixSendsTo));
      for (final r in ins.routes) {
        children.add(
          SizedBox(
            height: 24,
            child: Row(
              children: [
                Mm6Icon(r.sidechain ? Mm6Icons.sidechain : Mm6Icons.route, size: 13, color: c.text2),
                const SizedBox(width: Sp.x1),
                Expanded(
                  child: Text(
                    insertName(l, s, mixer[r.to], r.to),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.xs.copyWith(color: c.text1),
                  ),
                ),
                // The icon says "audio" or "sidechain" to the eye only.
                if (r.sidechain)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: Sp.x1),
                    child: Text(l.mixSidechainTag, style: t.mono(9).copyWith(color: c.accentText)),
                  ),
                AutoControl(
                  target: sendTarget(i, r.to),
                  name: '${insertName(l, s, ins, i)} → ${insertName(l, s, mixer[r.to], r.to)}',
                  value: r.level / 2,
                  onChanged: (v) => pn.setRouteLevel(i, r.to, v * 2),
                  onChangeEnd: (_) => pn.seal(),
                  builder: (context, b) => Mm6Knob(
                    value: b.value,
                    automated: b.automated,
                    defaultValue: 0.5,
                    size: 18,
                    label: l.mixSendLevel,
                    showLabel: false,
                    valueText: (v) => s.uiDigits('${(v * 200).round()}%'),
                    onChanged: b.onChanged,
                    onChangeEnd: b.onChangeEnd,
                  ),
                ),
                const SizedBox(width: 2),
                Mm6Button(
                  icon: Mm6Icons.close,
                  iconSize: 11,
                  height: 18,
                  minWidth: 18,
                  hint: l.mixRemoveRoute,
                  semanticLabel: l.mixRemoveRoute,
                  onPressed: () => pn.setRoute(i, r.to, on: false),
                ),
              ],
            ),
          ),
        );
      }
      if (ins.audioRoutes.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(l.mixNotRouted, style: t.xs.copyWith(color: c.recordText)),
          ),
        );
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Mm6MenuButton(
              icon: Mm6Icons.plus,
              label: l.mixAddRoute,
              height: 22,
              entries: () => [
                for (var to = 0; to < mixerInsertCount; to++)
                  if (ins.route(to) == null && mixer.canRoute(i, to))
                    Mm6MenuEntry(
                      label: insertName(l, s, mixer[to], to),
                      children: [
                        Mm6MenuEntry(label: l.mixAudioTo, onSelected: () => pn.setRoute(i, to, on: true)),
                        Mm6MenuEntry(
                          label: l.mixSidechainTo,
                          onSelected: () => pn.setRoute(i, to, on: true, sidechain: true),
                        ),
                      ],
                    ),
              ],
            ),
          ),
        ),
      );
    }
    children.add(label(l.mixReceivesFrom));
    children.add(
      Text(
        sourcesText(l, s, mixer, i, persian: t.isPersian),
        style: t.xs.copyWith(color: c.text2),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(text: '', sub: l.mixRouting),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
            addRepaintBoundaries: false,
            children: children,
          ),
        ),
      ],
    );
  }
}
