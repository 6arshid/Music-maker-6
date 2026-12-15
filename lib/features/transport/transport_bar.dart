import 'dart:ui' show AppExitType;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show MenuBar, MenuItemButton, SubmenuButton, Theme;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/logo.dart';
import '../../design/meter.dart';
import '../../design/seven_segment.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/automation.dart' show tempoMap, tempoTarget;
import '../../model/project_notifier.dart';
import '../about/about_dialog.dart';
import '../automation/auto_control.dart';
import '../design_board/design_board.dart';
import '../narration/narration_state.dart' show narrationPrefsProvider;
import '../project/document.dart';
import '../project/history_dialog.dart';
import '../project/project_actions.dart';
import '../project/templates.dart';
import '../settings/settings_dialog.dart';
import '../workspace/workspace_state.dart';
import '../workspace/workspace_view.dart' show panelTitle;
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
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: c.surface1,
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: Sp.x3),
      child: LayoutBuilder(builder: (context, box) => _bar(context, ref, (part) => box.maxWidth >= part.from)),
    );
  }

  Widget _bar(BuildContext context, WidgetRef ref, bool Function(_BarPart) has) {
    final l = L10n.of(context);
    final tr = ref.watch(transportProvider);
    final tn = ref.read(transportProvider.notifier);
    return Row(
      children: [
        const Logo6(size: 28),
        const SizedBox(width: Sp.x2),
        _AppMenu(compact: !has(_BarPart.wholeMenu)),
        const _Divider(),
        Mm6Segmented<bool>(
          options: [(false, l.transportPattern), (true, l.transportSong)],
          value: tr.songMode,
          onChanged: tn.setSongMode,
          height: 30,
          hint: l.transportModeHint,
        ),
        const SizedBox(width: Sp.x2),
        Mm6Button(
          icon: tr.playing ? Mm6Icons.pause : Mm6Icons.play,
          selected: tr.playing,
          tone: Mm6ButtonTone.accent,
          onPressed: tn.togglePlay,
          hint: l.transportPlayHint,
          semanticLabel: l.transportPlay,
          height: 30,
          minWidth: 34,
        ),
        const SizedBox(width: Sp.x1),
        Mm6Button(
          icon: Mm6Icons.stop,
          onPressed: tn.stop,
          hint: l.transportStopHint,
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
          hint: l.transportRecordHint,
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
            hint: l.transportTapHint,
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
          hint: l.transportMetronomeHint,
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
            hint: l.transportCountInHint,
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
          hint: l.transportLoopHint,
          semanticLabel: l.transportLoop,
          height: 30,
          minWidth: 32,
        ),
        const Spacer(),
        if (has(_BarPart.masterMeterAndTheme)) const _MasterMeter(),
        if (has(_BarPart.stats)) ...[const SizedBox(width: Sp.x3), const _StatsReadout()],
        if (has(_BarPart.masterMeterAndTheme)) ...[
          const _Divider(),
          const _ThemeToggle(),
          const SizedBox(width: Sp.x1),
        ],
        Mm6Button(
          icon: Mm6Icons.settings,
          onPressed: () => openSettings(context),
          hint: l.transportSettingsHint,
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
  const DisplayWindow({super.key, required this.caption, required this.child, this.minWidth = 0, this.marked = false});

  final String caption;
  final Widget child;
  final double minWidth;

  /// An accent mark after the caption (the value is automated).
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      constraints: BoxConstraints(minWidth: minWidth, minHeight: 40),
      padding: const EdgeInsets.fromLTRB(Sp.x2, 3, Sp.x2, Sp.x1),
      decoration: BoxDecoration(
        color: c.displayBg,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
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
    final ticks = ref.watch(playheadProvider).floor();
    return Hint(
      message: l.transportTimeHint,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: ref.read(transportProvider.notifier).toggleTimeFormat,
          child: DisplayWindow(
            caption: caption,
            minWidth: 132,
            child: RepaintBoundary(child: SegmentDisplay(s.displayDigits(state.positionText(ticks)), digitHeight: 18)),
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
      builder: (context, b) {
        final tempo = tempoMap.value(b.value);
        void set(double bpm) => b.onChanged(tempoMap.norm(bpm.clamp(TransportState.minTempo, TransportState.maxTempo)));
        return Hint(
          message: l.transportTempoHint,
          child: Semantics(
            slider: true,
            label: l.transportTempo,
            value: tempo.toStringAsFixed(3),
            increasedValue: (tempo + 1).clamp(20.0, 400.0).toStringAsFixed(3),
            decreasedValue: (tempo - 1).clamp(20.0, 400.0).toStringAsFixed(3),
            onIncrease: () => set(tempo + 1),
            onDecrease: () => set(tempo - 1),
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) {
                    final step = isShiftHeld ? 0.01 : 1.0;
                    set(tempo + (e.scrollDelta.dy < 0 ? step : -step));
                  }
                },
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
                    minWidth: 96,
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

class _SignatureReadout extends ConsumerWidget {
  const _SignatureReadout({required this.state});
  final TransportState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final l = L10n.of(context);
    final tn = ref.read(transportProvider.notifier);
    Widget num(int v, VoidCallback onTap) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: SegmentDisplay(s.displayDigits(v.toString().padLeft(2, ' ')), digitHeight: 18),
      ),
    );
    return Hint(
      message: l.transportSignatureHint,
      child: Semantics(
        label: '${l.transportSignature} ${state.beatsPerBar}/${state.beatUnit}',
        child: DisplayWindow(
          caption: 'SIG',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              num(state.beatsPerBar, tn.cycleBeatsPerBar),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text('/', style: context.type.mono(16).copyWith(color: context.colors.segmentOn, height: 1)),
              ),
              num(state.beatUnit, tn.cycleBeatUnit),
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
    final readings = ref.watch(masterMeterProvider);
    return Hint(
      message: l.transportMasterMeterHint,
      child: RepaintBoundary(child: LedMeter(channels: readings, segments: 14, width: 10, height: 36)),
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

/// File / Edit / View / Options / Help.
class _AppMenu extends ConsumerWidget {
  const _AppMenu({required this.compact});

  /// One button that holds the five menus.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final ws = ref.watch(workspaceProvider);
    final wn = ref.read(workspaceProvider.notifier);
    final pn = ref.read(projectProvider.notifier);
    // Rebuild when the project changes so undo/redo labels stay current.
    ref.watch(projectProvider);
    final recent = ref.watch(recentProjectsProvider);
    final templates = ref.watch(userTemplatesProvider);
    final busy = ref.watch(documentProvider.select((d) => d.busy));
    final narration = ref.watch(narrationPrefsProvider.select((p) => p.enabled));
    final (metronome, countIn, loop) = ref.watch(transportProvider.select((t) => (t.metronome, t.countIn, t.loop)));
    final tn = ref.read(transportProvider.notifier);
    ProjectActions actions() => ProjectActions(context, ref);
    final c = context.colors;
    Widget check(bool on) =>
        SizedBox(width: 16, child: on ? Mm6Icon(Mm6Icons.check, size: 14, color: c.accentText) : null);
    final menus = [
      SubmenuButton(
        menuChildren: [
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyN, control: true),
            onPressed: () => actions().newProject(),
            child: Text(l.menuNewProject),
          ),
          SubmenuButton(
            menuChildren: [
              for (final t in BuiltinTemplate.values)
                MenuItemButton(onPressed: () => actions().newFromTemplate(t), child: Text(templateTitle(l, t))),
              if (templates.isNotEmpty) ...[
                const _MenuDivider(),
                for (final path in templates)
                  MenuItemButton(
                    onPressed: () => actions().newFromTemplateFile(path),
                    child: Text(p.basenameWithoutExtension(path)),
                  ),
              ],
            ],
            child: Text(l.menuNewFromTemplate),
          ),
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyO, control: true),
            onPressed: () => actions().open(),
            child: Text(l.menuOpen),
          ),
          SubmenuButton(
            menuChildren: [
              if (recent.isEmpty) MenuItemButton(child: Text(l.menuRecentEmpty)),
              for (final path in recent)
                MenuItemButton(
                  onPressed: () => actions().open(path),
                  trailingIcon: Text(p.basename(p.dirname(path)), style: context.type.xs.copyWith(color: c.text3)),
                  child: Text(p.basenameWithoutExtension(path)),
                ),
              if (recent.isNotEmpty) ...[
                const _MenuDivider(),
                MenuItemButton(
                  onPressed: ref.read(recentProjectsProvider.notifier).clear,
                  child: Text(l.menuRecentClear),
                ),
              ],
            ],
            child: Text(l.menuOpenRecent),
          ),
          const _MenuDivider(),
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyS, control: true),
            onPressed: busy ? null : () => actions().save(),
            child: Text(l.menuSave),
          ),
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true),
            onPressed: busy ? null : () => actions().saveAs(),
            child: Text(l.menuSaveAs),
          ),
          MenuItemButton(onPressed: busy ? null : () => actions().saveAsTemplate(), child: Text(l.menuSaveAsTemplate)),
          const _MenuDivider(),
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyR, control: true),
            onPressed: () => actions().exportAudio(),
            child: Text(l.menuExportAudio),
          ),
          MenuItemButton(onPressed: () => actions().importMidi(), child: Text(l.menuImportMidi)),
          MenuItemButton(onPressed: () => actions().exportMidi(), child: Text(l.menuExportMidi)),
          const _MenuDivider(),
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.f4, alt: true),
            onPressed: () => ServicesBinding.instance.exitApplication(AppExitType.cancelable),
            child: Text(l.menuExit),
          ),
        ],
        child: Text(l.menuFile),
      ),
      SubmenuButton(
        menuChildren: [
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyZ, control: true),
            onPressed: pn.history.canUndo ? pn.undo : null,
            child: Text(pn.history.undoLabel == null ? l.menuUndo : l.menuUndoWhat(pn.history.undoLabel!)),
          ),
          MenuItemButton(
            shortcut: const SingleActivator(LogicalKeyboardKey.keyY, control: true),
            onPressed: pn.history.canRedo ? pn.redo : null,
            child: Text(pn.history.redoLabel == null ? l.menuRedo : l.menuRedoWhat(pn.history.redoLabel!)),
          ),
          const _MenuDivider(),
          MenuItemButton(onPressed: () => showHistoryDialog(context), child: Text(l.menuHistory)),
        ],
        child: Text(l.menuEdit),
      ),
      SubmenuButton(
        menuChildren: [
          for (final p in PanelId.values)
            if (p != PanelId.narration || narration)
              MenuItemButton(
                leadingIcon: check(ws.isOpen(p)),
                shortcut: p.key == null ? null : SingleActivator(p.key!),
                onPressed: () => wn.toggle(p),
                child: Text(panelTitle(l, p)),
              ),
          MenuItemButton(leadingIcon: check(false), onPressed: wn.reset, child: Text(l.menuResetLayout)),
          if (kDebugMode)
            MenuItemButton(
              leadingIcon: check(false),
              onPressed: () => Navigator.of(context).push(DesignBoardRoute()),
              child: Text(l.menuDesignBoard),
            ),
        ],
        child: Text(l.menuView),
      ),
      SubmenuButton(
        menuChildren: [
          MenuItemButton(
            leadingIcon: check(metronome),
            onPressed: tn.toggleMetronome,
            child: Text(l.transportMetronome),
          ),
          MenuItemButton(leadingIcon: check(countIn), onPressed: tn.toggleCountIn, child: Text(l.transportCountIn)),
          MenuItemButton(leadingIcon: check(loop), onPressed: tn.toggleLoop, child: Text(l.transportLoop)),
          const _MenuDivider(),
          MenuItemButton(
            leadingIcon: check(false),
            shortcut: const SingleActivator(LogicalKeyboardKey.comma, control: true),
            onPressed: () => openSettings(context),
            child: Text(l.menuSettings),
          ),
        ],
        child: Text(l.menuOptions),
      ),
      SubmenuButton(
        menuChildren: [MenuItemButton(onPressed: () => showMm6AboutDialog(context), child: Text(l.menuAbout))],
        child: Text(l.menuHelp),
      ),
    ];
    return MenuBar(
      children: compact ? [SubmenuButton(menuChildren: menus, child: Text(l.menuAll))] : menus,
    );
  }
}

/// A hairline between groups of menu items.
class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) => Container(
    height: 1,
    margin: const EdgeInsets.symmetric(vertical: Sp.x1),
    color: context.colors.hairline,
  );
}
