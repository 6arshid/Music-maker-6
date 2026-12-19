import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/fs.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/song_settings.dart';
import '../../services/project_file.dart' show projectExtension;
import 'project_builder.dart';
import 'sample_song.dart';

export 'project_builder.dart' show ProjectStart;

/// Projects that ship with the app. [basic] is what File › New gives; the
/// sample [song] has menu items of its own.
enum BuiltinTemplate {
  basic,
  empty,
  beat,
  synths,
  vocal,
  song;

  /// What “New from template” offers.
  static const List<BuiltinTemplate> forNew = [basic, empty, beat, synths, vocal];
}

String templateTitle(L10n l, BuiltinTemplate t) => switch (t) {
  BuiltinTemplate.basic => l.tplBasic,
  BuiltinTemplate.empty => l.tplEmpty,
  BuiltinTemplate.beat => l.tplBeat,
  BuiltinTemplate.synths => l.tplSynths,
  BuiltinTemplate.vocal => l.tplVocal,
  BuiltinTemplate.song => l.tplSong,
};

/// Builds a built-in template with names in the language of [l].
ProjectStart builtinTemplate(BuiltinTemplate t, L10n l) {
  final b = ProjectBuilder(l);
  switch (t) {
    case BuiltinTemplate.basic:
      b.drums();
    case BuiltinTemplate.empty:
      break;
    case BuiltinTemplate.beat:
      final d = b.drums();
      b.steps(d[0], const [0, 4, 8, 12]);
      b.steps(d[1], const [4, 12]);
      b.steps(d[2], const [2, 6, 10, 14]);
      b.steps(d[3], const [7, 15], velocity: 0.42);
      return (project: b.build(), song: const SongSettings(tempo: 124));
    case BuiltinTemplate.synths:
      final reverb = b.insert(8, l.tplReverb, effects: [b.reverbSend()]);
      final d = b.drums(withSnare: false);
      for (var i = 0; i < d.length; i++) {
        b.route(d[i], b.insert(i + 1, b.channelName(d[i])));
      }
      for (final (k, (instrument, name)) in [
        (Instrument.trio(presetValues(trioPresets, 'Sub Bass'), 'Sub Bass'), l.tplBass),
        (Instrument.orbit(presetValues(orbitPresets, 'Electric Piano'), 'Electric Piano'), l.tplKeys),
        (Instrument.trio(presetValues(trioPresets, 'Soft Pad'), 'Soft Pad'), l.tplPad),
        (Instrument.trio(presetValues(trioPresets, 'Saw Lead'), 'Saw Lead'), l.tplLead),
      ].indexed) {
        final insert = b.insert(d.length + k + 1, name, sendTo: k == 0 ? null : (reverb, 0.25));
        b.route(b.synth(instrument, name), insert);
      }
    case BuiltinTemplate.vocal:
      b.drums();
      final reverb = b.insert(2, l.tplReverb, effects: [b.reverbSend()]);
      final vocal = b.insert(
        1,
        l.tplVocalName,
        effects: [b.lowCut(80), b.effect('Press')],
        sendTo: (reverb, 0.2),
        input: true,
      );
      b.firstTrack(l.tplVocalName, vocal);
      return (project: b.build(), song: const SongSettings(songMode: true));
    case BuiltinTemplate.song:
      return sampleSong(l);
  }
  return (project: b.build(), song: const SongSettings());
}

/// User templates: `.mm6` files in [dir], by name.
List<String> userTemplates(String dir) {
  final d = fs.directory(dir);
  if (!d.existsSync()) return const [];
  try {
    return [
      for (final e in d.listSync())
        if (e is File && p.extension(e.path).toLowerCase() == '.$projectExtension') e.path,
    ]..sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()));
  } on FileSystemException {
    return const [];
  }
}

/// The user's templates (paths), read once and after each save.
final userTemplatesProvider = NotifierProvider<UserTemplates, List<String>>(UserTemplates.new);

class UserTemplates extends Notifier<List<String>> {
  @override
  List<String> build() => userTemplates(ref.read(appDirsProvider).templates);

  void refresh() => state = userTemplates(ref.read(appDirsProvider).templates);
}
