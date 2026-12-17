import 'package:flutter/material.dart' show Theme;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../core/typed_value.dart';
import '../../design/adjustable.dart';
import '../../design/buttons.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/logo.dart';
import '../../design/meter.dart';
import '../../design/pressable.dart';
import '../../design/seven_segment.dart';
import '../../design/spoken.dart';
import '../../design/still.dart';
import '../../design/value_entry.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/automation.dart' show tempoMap, tempoTarget;
import '../../model/mixer.dart' show masterInsert;
import '../automation/auto_control.dart';
import '../settings/settings_dialog.dart';
import '../help/tour_spot.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import 'app_menu.dart';
import 'play_clock.dart';
import 'system_stats.dart';
import 'transport_state.dart';

/// What the top bar shows besides the essentials. In a narrow window the
/// parts that can also be reached elsewhere (or only inform) go first:
/// each needs the bar to be at least this wide (the Persian texts are the
/// wider ones; a test sweeps all widths).
enum _BarPart {
  /// CPU and memory.
  stats(1326),

  /// Also in the mixer; the theme is in the settings.
  masterMeterAndTheme(1212),

  /// The count-in is also in the Options menu.
  tapAndCountIn(1140),

  /// The menu bar, instead of one button with the same menus.
  wholeMenu(1056);

  const _BarPart(this.from);
  final double from;
}

/// Top bar: identity + menus, transport, readouts, quick toggles.
class TransportBar extends ConsumerWidget {
  const TransportBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    // What moves in the bar (an automated tempo) has the LayoutBuilder laid
    // out again: the boundaries around it leave it nothing to draw.
    return SpokenGroup(
      label: L10n.of(context).spokenTransport,
      child: RepaintBoundary(
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            color: c.surface1,
            border: Border(bottom: BorderSide(color: c.hairline)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: Sp.x3),
          child: LayoutBuilder(
            builder: (context, box) => Still(child: _bar(context, ref, (part) => box.maxWidth >= part.from)),
          ),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, WidgetRef ref, bool Function(_BarPart) has) {
    final l = L10n.of(context);
    final tr = ref.watch(transportProvider);
    final tn = ref.read(transportProvider.notifier);
    final keys = ref.watch(shortcutsProvider);
    String hint(String text, List<AppCommand> commands) => keys.hint(l, text, commands);
    return Row(
      children: [
        const Logo6(size: 28),
        const SizedBox(width: Sp.x2),
        TourSpot(
          spot: TourPlace.menu,
          child: AppMenu(compact: !has(_BarPart.wholeMenu)),
        ),
        const _Divider(),
        Mm6Segmented<bool>(
          options: [(false, l.transportPattern), (true, l.transportSong)],
          value: tr.songMode,
          onChanged: tn.setSongMode,
          height: 30,
          hint: hint(l.transportModeHint, [AppCommand.songMode]),
        ),
        const SizedBox(width: Sp.x2),
        Mm6Button(
          icon: tr.playing ? Mm6Icons.pause : Mm6Icons.play,
          selected: tr.playing,
          tone: Mm6ButtonTone.accent,
          onPressed: tn.togglePlay,
          hint: hint(l.transportPlayHint, [AppCommand.playStop, AppCommand.playPause]),
          semanticLabel: l.transportPlay,
          height: 30,
          minWidth: 34,
        ),
        const SizedBox(width: Sp.x1),
        Mm6Button(
          icon: Mm6Icons.stop,
          onPressed: tn.stop,
          hint: hint(l.transportStopHint, [AppCommand.playStop]),
          semanticLabel: l.transportStop,
          height: 30,
          minWidth: 34,
        ),
        const SizedBox(width: Sp.x1),
        Mm6Button(
          icon: Mm6Icons.record,
          selected: tr.recording,
          tone: Mm6ButtonTone.record,
          onPressed: tn.toggleRecord,
          hint: hint(l.transportRecordHint, [AppCommand.record]),
          semanticLabel: l.transportRecord,
          height: 30,
          minWidth: 34,
        ),
        Mm6MenuButton(
          icon: Mm6Icons.chevronDown,
          height: 30,
          minWidth: 16,
          hint: l.recFilterHint,
          semanticLabel: l.recFilterHint,
          entries: () {
            final t = ref.read(transportProvider);
            return [
              Mm6MenuEntry(label: l.recNotes, checked: t.recordNotes, onSelected: tn.toggleRecordNotes),
              Mm6MenuEntry(label: l.recAutomation, checked: t.recordAutomation, onSelected: tn.toggleRecordAutomation),
              Mm6MenuEntry(label: l.recAudio, checked: t.recordAudio, onSelected: tn.toggleRecordAudio),
              Mm6MenuEntry(label: l.recPunch, checked: t.punch, onSelected: tn.togglePunch),
            ];
          },
        ),
        const _Divider(),
        _TimeReadout(state: tr),
        const SizedBox(width: Sp.x2),
        _TempoReadout(state: tr),
        if (has(_BarPart.tapAndCountIn)) ...[
          const SizedBox(width: Sp.x1),
          Mm6Button(
            label: l.transportTap,
            onPressed: () => tn.tap(),
            hint: hint(l.transportTapHint, [AppCommand.tapTempo]),
            height: 30,
            dense: true,
          ),
        ],
        const SizedBox(width: Sp.x2),
        _SignatureReadout(state: tr),
        const _Divider(),
        Mm6Button(
          icon: Mm6Icons.metronome,
          selected: tr.metronome,
          onPressed: tn.toggleMetronome,
          hint: hint(l.transportMetronomeHint, [AppCommand.metronome]),
          semanticLabel: l.transportMetronome,
          height: 30,
          minWidth: 32,
        ),
        const SizedBox(width: Sp.x1),
        if (has(_BarPart.tapAndCountIn)) ...[
          Mm6Button(
            icon: Mm6Icons.countIn,
            selected: tr.countIn,
            onPressed: tn.toggleCountIn,
            hint: hint(l.transportCountInHint, [AppCommand.countIn]),
            semanticLabel: l.transportCountIn,
            height: 30,
            minWidth: 32,
          ),
          const SizedBox(width: Sp.x1),
        ],
        Mm6Button(
          icon: Mm6Icons.loop,
          selected: tr.loop,
          onPressed: tn.toggleLoop,
          hint: hint(l.transportLoopHint, [AppCommand.loop]),
          semanticLabel: l.transportLoop,
          height: 30,
          minWidth: 32,
        ),
        const Spacer(),
        if (has(_BarPart.masterMeterAndTheme)) const _MasterMeter(),
        if (has(_BarPart.stats)) ...const [SizedBox(width: Sp.x3), Still(child: _StatsReadout())],
        if (has(_BarPart.masterMeterAndTheme)) ...[
          const _Divider(),
          const _ThemeToggle(),
          const SizedBox(width: Sp.x1),
        ],
        Mm6Button(
          icon: Mm6Icons.settings,
          onPressed: () => openSettings(context),
          hint: hint(l.transportSettingsHint, [AppCommand.settings]),
          semanticLabel: l.settingsTitle,
          height: 30,
          minWidth: 32,
        ),
      ],
    );
  }
}

void openSettings(BuildContext context) => showMm6SettingsDialog(context);

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 32,
    margin: const EdgeInsets.symmetric(horizontal: Sp.x3),
    color: context.colors.hairline,
  );
}

/// Dark display window with a tiny caption, like a lit readout set into
/// the console. Always LTR: numbers read left-to-right.
class DisplayWindow extends StatelessWidget {
  const DisplayWindow({
    super.key,
    required this.caption,
    required this.child,
    this.minWidth = 0,
    this.marked = false,
    this.focused = false,
  });

  final String caption;
  final Widget child;
  final double minWidth;

  /// An accent mark after the caption (the value is automated).
  final bool marked;

  /// The keyboard is on it.
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      constraints: BoxConstraints(minWidth: minWidth, minHeight: 40),
      padding: const EdgeInsets.fromLTRB(Sp.x2, 3, Sp.x2, Sp.x1),
      decoration: BoxDecoration(
        color: c.displayBg,
        borderRadius: Radii.controlBr,
        border: Border.all(color: focused ? c.accent : c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                caption,
                style: context.type
                    .mono(9, weight: FontWeight.w600)
                    .copyWith(
                      // Readouts are always dark, in both themes.
                      color: Mm6Colors.dark.text2,
                      letterSpacing: 0.8,
                      height: 1.1,
                    ),
              ),
              if (marked) ...[const SizedBox(width: Sp.x1), Container(width: 5, height: 5, color: c.accent)],
            ],
          ),
          const SizedBox(height: 2),
          Directionality(textDirection: TextDirection.ltr, child: child),
        ],
      ),
    );
  }
}

class _TimeReadout extends ConsumerWidget {
  const _TimeReadout({required this.state});
  final TransportState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final l = L10n.of(context);
    final caption = state.timeFormat == TimeFormat.barsBeats ? 'BAR:BEAT:TICK' : 'MIN:SEC';
    final clock = ref.watch(playClockProvider);
    // A screen reader gets the position as long as it stands still.
    final still = ref.watch(playheadProvider.select((ticks) => state.playing ? null : ticks.floor()));
    return Hint(
      message: l.transportTimeHint,
      child: Pressable(
        label: l.transportPosition,
        value: still == null ? null : s.displayDigits(state.positionText(still)),
        hint: l.transportTimeHint,
        onPressed: ref.read(transportProvider.notifier).toggleTimeFormat,
        builder: (context, _, focused) => DisplayWindow(
          caption: caption,
          minWidth: 132,
          focused: focused,
          child: LiveSegmentDisplay(
            listenable: clock,
            read: () => s.displayDigits(state.positionText(clock.value.floor())),
            digitHeight: 18,
          ),
        ),
      ),
    );
  }
}

class _TempoReadout extends ConsumerStatefulWidget {
  const _TempoReadout({required this.state});
  final TransportState state;

  @override
  ConsumerState<_TempoReadout> createState() => _TempoReadoutState();
}

class _TempoReadoutState extends ConsumerState<_TempoReadout> {
  double _dragTempo = 0;

  static double _clamp(double bpm) => bpm.clamp(TransportState.minTempo, TransportState.maxTempo).toDouble();

  Future<void> _type(double tempo, ValueChanged<double> set) async {
    final bpm = await askForValue<double>(
      context,
      name: L10n.of(context).transportTempo,
      now: '${fixedTempo(tempo)} BPM',
      accept: (typed) => readNumber(typed)?.value,
    );
    if (bpm != null && mounted) set(bpm);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final l = L10n.of(context);
    final tn = ref.read(transportProvider.notifier);
    // Automatable: the readout follows a tempo lane while the song plays,
    // and moves go through the automation binding (touch, recording).
    return AutoControl(
      target: tempoTarget,
      name: l.transportTempo,
      value: tempoMap.norm(widget.state.tempo),
      onChanged: (n) => tn.setTempo(tempoMap.value(n)),
      onType: () => _type(widget.state.tempo, tn.setTempo),
      builder: (context, b) {
        final tempo = tempoMap.value(b.value);
        void set(double bpm) => b.onChanged(tempoMap.norm(_clamp(bpm)));
        String text(double bpm) => s.uiDigits('${fixedTempo(_clamp(bpm))} BPM');
        return Hint(
          message: l.transportTempoHint,
          child: Adjustable(
            label: l.transportTempo,
            value: text(tempo),
            hint: l.transportTempoHint,
            more: text(tempo + 1),
            less: text(tempo - 1),
            onStep: (dir, fine) => set(tempo + dir * (fine ? 0.01 : 1)),
            onReset: () => set(TransportState.defaultTempo),
            onEnter: () => _type(tempo, set),
            builder: (context, focused) => MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                onVerticalDragStart: (_) => _dragTempo = tempo,
                onVerticalDragUpdate: (d) {
                  _dragTempo -= d.delta.dy * (isShiftHeld ? 0.01 : 0.25);
                  set(_dragTempo);
                },
                onVerticalDragEnd: (_) => b.onChangeEnd(b.value),
                onDoubleTap: () => set(TransportState.defaultTempo),
                child: DisplayWindow(
                  caption: 'BPM',
                  marked: b.automated,
                  focused: focused,
                  minWidth: 96,
                  child: RepaintBoundary(
                    child: SegmentDisplay(s.displayDigits(tempo.toStringAsFixed(3).padLeft(7, ' ')), digitHeight: 18),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "128", "127.5": as short as it can be.
String fixedTempo(double bpm) => bpm.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

class _SignatureReadout extends ConsumerWidget {
  const _SignatureReadout({required this.state});
  final TransportState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final l = L10n.of(context);
    final tn = ref.read(transportProvider.notifier);
    final c = context.colors;
    // A click goes on to the next number and round, keys go up and down.
    Widget number(String label, int v, int Function(int dir) beside, ValueChanged<int> step, VoidCallback next) =>
        Adjustable(
          label: label,
          value: s.uiDigits('$v'),
          hint: l.transportSignatureHint,
          more: s.uiDigits('${beside(1)}'),
          less: s.uiDigits('${beside(-1)}'),
          onStep: (dir, _) => step(dir),
          onEnter: next,
          builder: (context, focused) => MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: next,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: focused ? c.segmentOn : const Color(0x00000000), width: 2)),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: SegmentDisplay(s.displayDigits(v.toString().padLeft(2, ' ')), digitHeight: 18),
                ),
              ),
            ),
          ),
        );
    return Hint(
      message: l.transportSignatureHint,
      child: SpokenGroup(
        label: l.transportSignature,
        child: DisplayWindow(
          caption: 'SIG',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              number(
                l.transportBeatsPerBar,
                state.beatsPerBar,
                state.beatsPerBarBeside,
                tn.stepBeatsPerBar,
                tn.cycleBeatsPerBar,
              ),
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text('/', style: context.type.mono(16).copyWith(color: c.segmentOn, height: 1)),
                ),
              ),
              number(l.transportBeatUnit, state.beatUnit, state.beatUnitBeside, tn.stepBeatUnit, tn.cycleBeatUnit),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsReadout extends ConsumerWidget {
  const _StatsReadout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final mem = ref.watch(memoryUsageProvider).value;
    final load = ref.watch(engineLoadProvider);
    final memText = mem == null ? '—' : '${(mem / (1024 * 1024)).round()} MB';
    final cpuText = load == null ? '—' : '${(load * 100).round()}%';
    Widget row(String k, String v, String hint) => Hint(
      message: hint,
      child: MergeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 56,
              child: Text(k, style: t.label.copyWith(color: c.text3, fontSize: 10)),
            ),
            Text(s.uiDigits(v), style: t.mono(11).copyWith(color: c.text2)),
          ],
        ),
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(l.transportCpu, cpuText, l.transportCpuHint),
        row(l.transportMemory, memText, l.transportMemoryHint),
      ],
    );
  }
}

/// Compact stereo master meter fed by engine telemetry.
class _MasterMeter extends ConsumerWidget {
  const _MasterMeter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final meters = ref.watch(mixerMetersProvider);
    return Hint(
      message: l.transportMasterMeterHint,
      child: LiveLedMeter(
        repaint: meters.bus(masterInsert),
        read: () => meters.readings(masterInsert),
        segments: 14,
        width: 10,
        height: 36,
      ),
    );
  }
}

class _ThemeToggle extends ConsumerWidget {
  const _ThemeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final b = Theme.of(context).brightness;
    return Mm6Button(
      icon: b == Brightness.dark ? Mm6Icons.sun : Mm6Icons.moon,
      onPressed: () => ref.read(settingsProvider.notifier).toggleDarkLight(b),
      hint: l.transportThemeHint,
      semanticLabel: l.transportThemeHint,
      height: 30,
      minWidth: 32,
    );
  }
}
