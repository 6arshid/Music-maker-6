import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../design/dropdown.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../transport/transport_state.dart';
import 'automation_editor.dart';
import 'automation_state.dart';

/// What an [AutoControl] hands the control it wraps.
@immutable
class AutoBinding {
  const AutoBinding({required this.value, required this.onChanged, required this.onChangeEnd, required this.automated});

  /// Knob position to show: the lane's while the song plays it.
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  /// An automation lane drives the parameter.
  final bool automated;
}

/// "CC 21" / "Pitch bend", for menus.
String midiSourceText(L10n l, AppSettings s, int source) =>
    source == MidiLink.pitchBend ? l.autoMidiPitchBend : l.autoMidiCc(s.uiDigits('$source'));

/// Wraps the control of an automatable parameter ([target], see
/// automation.dart): shows the lane's value while the song plays, lets a
/// hand on the control win over the lane (touch), records moves while
/// automation recording is on, and adds the parameter's right-click
/// menu: create an automation clip, MIDI learn, forget the MIDI link.
class AutoControl extends ConsumerStatefulWidget {
  const AutoControl({
    super.key,
    required this.target,
    required this.name,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    required this.builder,
  });

  final String target;

  /// "Kick · Volume": names new automation clips and MIDI links.
  final String name;

  /// The parameter's knob position in the project.
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Widget Function(BuildContext context, AutoBinding binding) builder;

  @override
  ConsumerState<AutoControl> createState() => _AutoControlState();
}

class _AutoControlState extends ConsumerState<AutoControl> {
  late final AutomationController _auto = ref.read(automationProvider);

  /// A pointer is down on the control (a drag holds the lane until up).
  bool _down = false;

  void _changed(double v) {
    _auto.moved(widget.target, widget.name, v, held: _down);
    widget.onChanged(v);
  }

  void _ended(double v) {
    if (_down) {
      _down = false;
      _auto.release(widget.target);
    }
    widget.onChangeEnd?.call(v);
  }

  void _up() {
    if (!_down) return;
    _down = false;
    _auto.release(widget.target);
  }

  @override
  void dispose() {
    if (_down) _auto.release(widget.target);
    super.dispose();
  }

  /// A new clip at the loop range, else four bars at the song position.
  void _createClip() {
    final p = ref.read(projectProvider);
    final a = p.arrangement;
    final t = ref.read(transportProvider);
    final bar = t.ticksPerBeat * t.beatsPerBar;
    final int start, length;
    if (a.hasLoopRange) {
      start = a.loopStart;
      length = a.loopEnd - a.loopStart;
    } else {
      final pos = t.songMode ? ref.read(playheadProvider).floor() : 0;
      start = pos ~/ bar * bar;
      length = 4 * bar;
    }
    final id = ref
        .read(projectProvider.notifier)
        .addAutomationClip(widget.target, widget.name, widget.value, start, length);
    if (id >= 0) ref.read(automationEditorProvider.notifier).open(id);
  }

  List<Mm6MenuEntry> _menu() {
    final l = L10n.of(context);
    final s = ref.read(settingsProvider);
    final links = ref.read(projectProvider).midiLinks.where((m) => m.target == widget.target);
    final pn = ref.read(projectProvider.notifier);
    return [
      Mm6MenuEntry(label: l.autoCreateClip, onSelected: _createClip),
      Mm6MenuEntry(
        label: l.autoMidiLearn,
        onSelected: () => ref.read(midiLearnProvider.notifier).start(widget.target, widget.name),
      ),
      for (final m in links)
        Mm6MenuEntry(
          label: l.autoMidiForget(midiSourceText(l, s, m.source)),
          onSelected: () => pn.removeMidiLinks(widget.target),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final automated = ref.watch(automationLanesProvider.select((m) => m.containsKey(target)));
    final live = ref.watch(liveAutomationProvider(target));
    final touched = ref.watch(touchedTargetsProvider.select((s) => s.contains(target)));
    final value = !touched && live != null ? live : widget.value;
    final child = widget.builder(
      context,
      AutoBinding(value: value, onChanged: _changed, onChangeEnd: _ended, automated: automated),
    );
    return Mm6ContextMenu(
      entries: _menu,
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons & kPrimaryButton != 0) _down = true;
        },
        onPointerUp: (_) => _up(),
        onPointerCancel: (_) => _up(),
        child: child,
      ),
    );
  }
}
