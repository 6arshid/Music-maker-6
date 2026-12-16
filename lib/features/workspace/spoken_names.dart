import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../piano_roll/note_tools.dart' show noteNames;
import '../transport/transport_state.dart';

/// What screen readers call a note, a clip and a place in time.
class SpokenNames {
  const SpokenNames(this.l, this.settings, this.time);

  SpokenNames.of(WidgetRef ref, this.l) : settings = ref.read(settingsProvider), time = ref.read(transportProvider);

  final L10n l;
  final AppSettings settings;
  final TransportState time;

  /// How many notes or clips of an editor get a name: those first in view.
  static const most = 120;

  String _n(num n) {
    final text = n.toStringAsFixed(2);
    return settings.uiDigits(text.replaceFirst(RegExp(r'\.?0+$'), ''));
  }

  /// "bar 3", "bar 3, beat 2" or "bar 3, beat 2, step 4".
  String at(int tick) {
    final bar = _n(tick ~/ time.ticksPerBar + 1);
    final inBar = tick % time.ticksPerBar;
    final beat = _n(inBar ~/ time.ticksPerBeat + 1);
    final step = inBar % time.ticksPerBeat ~/ stepTicks;
    if (step > 0) return l.spokenStep(bar, beat, _n(step + 1));
    return inBar < time.ticksPerBeat ? l.spokenBar(bar) : l.spokenBeat(bar, beat);
  }

  String length(int ticks) => ticks > 0 && ticks % time.ticksPerBar == 0
      ? l.spokenLengthBars(_n(ticks ~/ time.ticksPerBar))
      : l.spokenLengthSteps(_n(ticks / stepTicks));

  String note(Note n) => [
    settings.uiDigits('${noteNames[n.key % 12]}${n.key ~/ 12 - 1}'),
    at(n.start),
    length(n.length),
    if (n.slide) l.spokenSlide,
  ].join(', ');

  /// The name of the only one, or how many there are and where they begin.
  String notes(List<Note> notes) =>
      notes.length == 1 ? note(notes.single) : _many(l.spokenNotes(_n(notes.length)), [for (final n in notes) n.start]);

  String clip(Clip c, Project p) => [
    c.isPattern ? p.patternById(c.patternId)?.name ?? c.name : settings.uiDigits(c.name),
    ?p.arrangement.trackById(c.trackId)?.name,
    at(c.start),
    length(c.length),
  ].join(', ');

  /// [clip], with whether it is muted.
  String clipState(Clip c, Project p) => c.muted ? l.spokenMuted(clip(c, p)) : clip(c, p);

  String clips(List<Clip> clips, Project p) => clips.length == 1
      ? clipState(clips.single, p)
      : _many(l.spokenClipCount(_n(clips.length)), [for (final c in clips) c.start]);

  String _many(String what, List<int> starts) =>
      starts.isEmpty ? what : l.spokenFrom(what, at(starts.reduce((a, b) => a < b ? a : b)));
}

/// Says [text] from an editor's command.
void say(WidgetRef ref, String text) {
  if (ref.context.mounted) announce(ref.context, text);
}
