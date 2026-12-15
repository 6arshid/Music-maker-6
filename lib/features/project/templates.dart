import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/digits.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart' show builtinSoundName;
import '../../model/song_settings.dart';
import '../../services/project_file.dart' show projectExtension;

/// Projects that ship with the app. [basic] is what File › New gives.
enum BuiltinTemplate { basic, empty, beat, synths, vocal }

String templateTitle(L10n l, BuiltinTemplate t) => switch (t) {
  BuiltinTemplate.basic => l.tplBasic,
  BuiltinTemplate.empty => l.tplEmpty,
  BuiltinTemplate.beat => l.tplBeat,
  BuiltinTemplate.synths => l.tplSynths,
  BuiltinTemplate.vocal => l.tplVocal,
};

/// A project to start from, with its song settings.
typedef ProjectStart = ({Project project, SongSettings song});

/// Builds a built-in template with names in the language of [l].
ProjectStart builtinTemplate(BuiltinTemplate t, L10n l) {
  final b = _Builder(l);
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
        (Instrument.trio(_preset(trioPresets, 'Sub Bass'), 'Sub Bass'), l.tplBass),
        (Instrument.orbit(_preset(orbitPresets, 'Electric Piano'), 'Electric Piano'), l.tplKeys),
        (Instrument.trio(_preset(trioPresets, 'Soft Pad'), 'Soft Pad'), l.tplPad),
        (Instrument.trio(_preset(trioPresets, 'Saw Lead'), 'Saw Lead'), l.tplLead),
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
  }
  return (project: b.build(), song: const SongSettings());
}

Map<String, double> _preset(List<SynthPreset> list, String name) =>
    list.firstWhere((p) => p.name == name, orElse: () => list.first).values;

/// Assembles a template project with consecutive ids.
class _Builder {
  _Builder(this.l);

  final L10n l;
  int _id = 1;
  final _channels = <Channel>[];
  final _notes = <int, List<Note>>{};
  var _mixer = const Mixer();
  String? _trackName;
  int _trackInsert = 0;

  String _digits(String s) => Digits.localize(s, l.localeName);

  String channelName(int id) => _channels.firstWhere((c) => c.id == id).name;

  /// Kick, clap, closed hat and snare samplers (their ids).
  List<int> drums({bool withSnare = true}) => [
    for (final s in ['kick', 'clap', 'hat_closed', if (withSnare) 'snare'])
      _add(
        Channel(
          id: _id,
          name: builtinSoundName(l, 'builtin:$s') ?? s,
          sampleId: 'builtin:$s',
          color: _channels.length % 8,
        ),
      ),
  ];

  int synth(Instrument instrument, String name) =>
      _add(Channel(id: _id, name: name, color: _channels.length % 8, instrument: instrument));

  int _add(Channel c) {
    _channels.add(c);
    return _id++;
  }

  void steps(int channel, List<int> steps, {double velocity = defaultVelocity}) =>
      _notes[channel] = List.unmodifiable([for (final s in steps) Note(start: s * stepTicks, velocity: velocity)]);

  void route(int channel, int insert) {
    final i = _channels.indexWhere((c) => c.id == channel);
    _channels[i] = _channels[i].copyWith(params: _channels[i].params.copyWith(insert: insert));
  }

  /// Names insert [index] and fills its slots; returns [index].
  int insert(int index, String name, {List<EffectSlot> effects = const [], (int, double)? sendTo, bool input = false}) {
    _mixer = _mixer.update(index, (x) {
      var out = x.copyWith(
        name: name,
        routes: [
          const MixerRoute(to: masterInsert),
          if (sendTo != null) MixerRoute(to: sendTo.$1, level: sendTo.$2),
        ],
        inputLeft: input ? 0 : null,
        arm: input ? true : null,
      );
      for (final (slot, fx) in effects.indexed) {
        out = out.withSlot(slot, fx);
      }
      return out;
    });
    return index;
  }

  EffectSlot effect(String name, [Map<String, double> values = const {}]) {
    final kind = fxKindSpecs.indexWhere((s) => s.name == name);
    var fx = EffectSlot.create(_id++, kind);
    final keys = [for (final p in fx.spec.params) p.key];
    final params = [...fx.params];
    for (final e in values.entries) {
      params[keys.indexOf(e.key)] = e.value;
    }
    fx = EffectSlot(id: fx.id, kind: kind, params: List.unmodifiable(params));
    return fx;
  }

  /// The parametric EQ with only its low cut on.
  EffectSlot lowCut(double hz) => effect('Contour', {'b1On': 1, 'b1Freq': hz});

  /// A reverb for a send insert: fully wet.
  EffectSlot reverbSend() => effect('Nave', {'mix': 1});

  void firstTrack(String name, int insert) {
    _trackName = name;
    _trackInsert = insert;
  }

  Project build() {
    final patternId = _id++;
    final tracks = [
      for (var i = 0; i < Project.initialTracks; i++)
        Track(
          id: _id++,
          name: i == 0 && _trackName != null ? _trackName! : _digits(l.trackName(i + 1)),
          color: i % 8,
          insert: i == 0 ? _trackInsert : 0,
        ),
    ];
    return Project(
      channels: List.unmodifiable(_channels),
      patterns: List.unmodifiable([
        Pattern(id: patternId, name: _digits(l.patternName(1)), notes: Map.unmodifiable(_notes)),
      ]),
      arrangement: Arrangement(tracks: List.unmodifiable(tracks)),
      mixer: _mixer,
      nextId: _id,
    );
  }
}

/// User templates: `.mm6` files in [dir], by name.
List<String> userTemplates(String dir) {
  final d = Directory(dir);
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
