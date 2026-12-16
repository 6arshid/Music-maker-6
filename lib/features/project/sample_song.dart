import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/song_settings.dart';
import 'project_builder.dart';

/// The song that ships with the app, written for it and played by its own
/// synths and drums only. It is an ordinary project, so it shows how one is
/// put together: patterns per part, an arrangement with markers, effects,
/// reverb and echo as sends, a bass and a pad that make room for the kick
/// (sidechain), and a filter that opens by automation.
///
/// D minor, 104 BPM, 36 bars of 4/4.
ProjectStart sampleSong(L10n l) {
  final b = ProjectBuilder(l)..swing = 0.12;
  String part(String part, String section) => l.songPart(part, section);

  // ---- Channels -------------------------------------------------------------
  final kick = b.drum('kick', volume: 0.8, color: 0);
  final clap = b.drum('clap', volume: 0.62, color: 0);
  final hat = b.drum('hat_closed', volume: 0.64, pan: 0.15, color: 0);
  final open = b.drum('hat_open', volume: 0.54, pan: 0.15, color: 0);
  final shaker = b.drum('shaker', volume: 0.62, pan: -0.3, color: 0);
  final tomHigh = b.drum('tom_high', volume: 0.66, pan: 0.25, color: 0);
  final tomLow = b.drum('tom_low', volume: 0.7, pan: -0.25, color: 0);
  final crash = b.drum('crash', volume: 0.5, color: 0);
  final bass = b.synth(Instrument.trio(presetValues(trioPresets, 'Sub Bass'), 'Sub Bass'), l.tplBass, color: 1);
  final keys = b.synth(
    Instrument.orbit(presetValues(orbitPresets, 'Electric Piano'), 'Electric Piano'),
    l.tplKeys,
    volume: 0.6,
    color: 2,
  );
  final pad = b.synth(
    Instrument.trio(presetValues(trioPresets, 'Soft Pad'), 'Soft Pad'),
    l.tplPad,
    volume: 0.5,
    color: 3,
  );
  final arp = b.synth(Instrument.trio(presetValues(trioPresets, 'Pluck'), 'Pluck'), l.tplArp, volume: 0.6, color: 4);
  final lead = b.synth(
    Instrument.trio({
      ...presetValues(trioPresets, 'Square Lead'),
      'cutoff': 2600,
      // A slow vibrato, and a little glide from note to note.
      'l1.rate': 4.8,
      'glide': 0.03,
    }),
    l.tplMelody,
    volume: 0.45,
    color: 5,
  );
  final bell = b.synth(Instrument.orbit(presetValues(orbitPresets, 'Bell'), 'Bell'), l.tplBell, volume: 0.5, color: 6);

  // ---- Mixer ------------------------------------------------------------------
  final reverb = b.insert(
    9,
    l.tplReverb,
    effects: [
      b.reverbSend({'size': 0.7, 'decay': 2.6, 'lowCut': 220}),
    ],
  );
  final echo = b.insert(
    10,
    l.tplEcho,
    effects: [
      b.effect('Relay', {'mix': 1, 'divL': 6, 'divR': 5, 'feedback': 0.38, 'lowCut': 300, 'highCut': 5200}),
    ],
  );
  EffectSlot duck(double depth, double release) =>
      b.effect('Tide', {'threshold': -30, 'depth': depth, 'attack': 3, 'hold': 20, 'release': release});

  b
    ..route(kick, b.insert(1, b.channelName(kick), volume: 0.68))
    ..route(clap, b.insert(2, l.tplDrums, volume: 0.9, effects: [b.lowCut(110)], sendTo: (reverb, 0.16)));
  for (final c in [hat, open, shaker, tomHigh, tomLow, crash]) {
    b.route(c, 2);
  }
  b
    ..route(
      bass,
      b.insert(
        3,
        l.tplBass,
        volume: 0.8,
        effects: [
          b.effect('Press', {'threshold': -20, 'ratio': 3}),
          duck(9, 140),
        ],
      ),
    )
    ..route(
      keys,
      b.insert(
        4,
        l.tplKeys,
        volume: 0.59,
        effects: [
          b.lowCut(130),
          b.effect('Tandem', {'mix': 0.35}),
        ],
        sendTo: (reverb, 0.22),
      ),
    )
    ..route(pad, b.insert(5, l.tplPad, volume: 0.56, effects: [b.lowCut(180), duck(7, 260)], sendTo: (reverb, 0.3)))
    ..route(
      arp,
      b.insert(6, l.tplArp, volume: 0.66, effects: [b.lowCut(260)], sendTo: (reverb, 0.18), alsoTo: (echo, 0.3)),
    )
    ..route(
      lead,
      b.insert(7, l.tplMelody, volume: 0.6, effects: [b.lowCut(200)], sendTo: (reverb, 0.24), alsoTo: (echo, 0.22)),
    )
    ..route(
      bell,
      b.insert(8, l.tplBell, volume: 0.51, effects: [b.lowCut(300)], sendTo: (reverb, 0.35), alsoTo: (echo, 0.2)),
    )
    ..sidechain(1, 3)
    ..sidechain(1, 5)
    ..master([
      b.effect('Press', {'threshold': -14, 'ratio': 2, 'attack': 25, 'release': 180, 'makeup': 1.5}),
      b.effect('Ceiling', {'gain': 0, 'ceiling': -1}),
    ]);

  // ---- Patterns ---------------------------------------------------------------
  final groove = {
    kick: _hits(const {0: .86, 6: .6, 10: .8, 16: .86, 22: .6, 26: .8, 31: .5}),
    clap: _hits(const {4: .8, 12: .82, 20: .8, 28: .84}),
    hat: _hits({
      for (var s = 0; s < 32; s += 2)
        if (s != 30) s: s % 4 == 2 ? .78 : .5,
    }),
    open: _hits(const {30: .66}),
    shaker: _hits({for (var s = 1; s < 32; s += 2) s: s % 4 == 3 ? .5 : .34}),
  };
  final beat = b.pattern(l.songBeat, 32, groove);
  // The first bars of a new part start with a crash.
  final beatCrash = b.pattern(part(l.songBeat, b.channelName(crash)), 32, {
    ...groove,
    crash: const [Note(start: 0, length: ppq * 4, velocity: .7)],
  });
  final fill = b.pattern(l.songFill, 16, {
    kick: _hits(const {0: .86, 6: .7}),
    clap: _hits(const {4: .8, 13: .55, 14: .7, 15: .86}),
    hat: _hits(const {0: .5, 2: .78, 4: .5, 6: .78}),
    tomHigh: _hits(const {8: .7, 9: .5, 10: .76}),
    tomLow: _hits(const {11: .7, 12: .84}),
  });

  // The chords of the verse (4 bars) and of the theme (8 bars).
  final bassVerse = b.pattern(part(l.tplBass, l.songVerse), 64, {bass: _bass(_verse)});
  final keysVerse = b.pattern(part(l.tplKeys, l.songVerse), 64, {keys: _keys(_verse)});
  final padVerse = b.pattern(part(l.tplPad, l.songVerse), 64, {pad: _pad(_verse)});
  final arpVerse = b.pattern(part(l.tplArp, l.songVerse), 64, {arp: _arp(_verse)});
  final bassTheme = b.pattern(part(l.tplBass, l.songTheme), 128, {bass: _bass(_theme)});
  final keysTheme = b.pattern(part(l.tplKeys, l.songTheme), 128, {keys: _keys(_theme)});
  final padTheme = b.pattern(part(l.tplPad, l.songTheme), 128, {pad: _pad(_theme)});
  final arpTheme = b.pattern(part(l.tplArp, l.songTheme), 128, {arp: _arp(_theme)});
  final melody = b.pattern(part(l.tplMelody, l.songTheme), 128, {
    lead: [for (final (bar, step, length, key, velocity) in _melody) _note(bar, step, length, key, velocity)],
  });
  final answer = b.pattern(part(l.tplBell, l.songFinale), 128, {
    bell: [for (final (bar, step, length, key, velocity) in _answer) _note(bar, step, length, key, velocity)],
  });
  final ending = b.pattern(l.songEnding, 64, {
    bass: [_note(0, 0, 14, 46, .42), _note(1, 0, 14, 43, .4), _note(2, 0, 26, 50, .32)],
    keys: [
      ..._chord(0, 0, 14, const [53, 57, 62, 65], .58),
      ..._chord(1, 0, 14, const [55, 58, 62, 65], .52),
      ..._chord(2, 0, 28, const [50, 57, 60, 64, 65], .5),
    ],
    pad: [
      for (final k in const [62, 65, 69, 74]) _note(0, 0, 16, k, .6),
      for (final k in const [62, 65, 70, 74]) _note(1, 0, 16, k, .56),
      for (final k in const [62, 65, 69, 76]) _note(2, 0, 24, k, .5),
    ],
    bell: [
      for (final (i, k) in const [86, 81, 77, 76, 74].indexed) _note(2, i * 3, 8, k, .6 - i * .07),
    ],
  });

  // ---- Playlist ---------------------------------------------------------------
  final drumTrack = b.track(l.tplDrums);
  final bassTrack = b.track(l.tplBass);
  final keysTrack = b.track(l.tplKeys);
  final padTrack = b.track(l.tplPad);
  final arpTrack = b.track(l.tplArp);
  final leadTrack = b.track(l.tplMelody);
  final bellTrack = b.track(l.tplBell);
  final autoTrack = b.track(l.songAutomation);

  b
    ..marker(0, l.songIntro)
    ..place(keysTrack, keysVerse, bar: 0, bars: 4)
    ..place(padTrack, padVerse, bar: 0, bars: 4)
    ..automate(
      autoTrack,
      synthTarget(pad, 'cutoff'),
      l.songFilterOpens,
      bar: 0,
      bars: 4,
      points: const [(0, 260, AutoCurve.linear), (4, 1800, AutoCurve.linear)],
    )
    // Verse.
    ..marker(4, l.songVerse)
    ..place(drumTrack, beat, bar: 4, bars: 7)
    ..place(drumTrack, fill, bar: 11, bars: 1)
    ..place(bassTrack, bassVerse, bar: 4, bars: 8)
    ..place(keysTrack, keysVerse, bar: 4, bars: 8)
    ..place(padTrack, padVerse, bar: 4, bars: 8)
    ..place(arpTrack, arpVerse, bar: 8, bars: 4)
    // Theme.
    ..marker(12, l.songTheme)
    ..place(drumTrack, beatCrash, bar: 12, bars: 2)
    ..place(drumTrack, beat, bar: 14, bars: 5)
    ..place(drumTrack, fill, bar: 19, bars: 1)
    ..place(bassTrack, bassTheme, bar: 12, bars: 8)
    ..place(keysTrack, keysTheme, bar: 12, bars: 8)
    ..place(padTrack, padTheme, bar: 12, bars: 8)
    ..place(leadTrack, melody, bar: 12, bars: 8)
    // Break: the drums rest and the pad opens once more, further.
    ..marker(20, l.songBreak)
    ..place(padTrack, padVerse, bar: 20, bars: 4)
    ..place(arpTrack, arpVerse, bar: 20, bars: 4)
    ..place(drumTrack, fill, bar: 23, bars: 1)
    ..automate(
      autoTrack,
      synthTarget(pad, 'cutoff'),
      l.songFilterOpens,
      bar: 20,
      bars: 4,
      points: const [(0, 420, AutoCurve.smooth), (3.75, 5200, AutoCurve.linear), (4, 2200, AutoCurve.linear)],
    )
    // Finale: everything.
    ..marker(24, l.songFinale)
    ..place(drumTrack, beatCrash, bar: 24, bars: 2)
    ..place(drumTrack, beat, bar: 26, bars: 5)
    ..place(drumTrack, fill, bar: 31, bars: 1)
    ..place(bassTrack, bassTheme, bar: 24, bars: 8)
    ..place(keysTrack, keysTheme, bar: 24, bars: 8)
    ..place(padTrack, padTheme, bar: 24, bars: 8)
    ..place(arpTrack, arpTheme, bar: 24, bars: 8)
    ..place(leadTrack, melody, bar: 24, bars: 8)
    ..place(bellTrack, answer, bar: 24, bars: 8)
    ..marker(32, l.songEnding)
    ..place(keysTrack, ending, bar: 32, bars: 4);
  return (project: b.build(), song: const SongSettings(tempo: 104, songMode: true));
}

/// One bar of harmony: the bass note, the keys' voicing, the pad's, and the
/// notes the arpeggio runs through. [turn] replaces the voicings from the
/// middle of the bar.
typedef _Bar = ({int bass, List<int> keys, List<int> pad, List<int> arp, ({List<int> keys, List<int> pad})? turn});

_Bar _bar(int bass, List<int> keys, List<int> pad, List<int> arp, [({List<int> keys, List<int> pad})? turn]) =>
    (bass: bass, keys: keys, pad: pad, arp: arp, turn: turn);

/// Dm9, Gm7, B♭maj7, A7sus4 → A7.
final _verse = <_Bar>[
  _bar(50, const [53, 57, 60, 64], const [62, 65, 69, 72], const [74, 77, 81, 84]),
  _bar(43, const [55, 58, 62, 65], const [62, 65, 70, 74], const [74, 79, 82, 86]),
  _bar(46, const [53, 57, 62, 65], const [62, 65, 69, 74], const [74, 77, 81, 86]),
  _bar(
    45,
    const [52, 57, 62, 67],
    const [62, 64, 69, 76],
    const [74, 76, 81, 85],
    (keys: const [52, 57, 61, 67], pad: const [61, 64, 69, 76]),
  ),
];

/// B♭maj7, C, Am7, Dm9, B♭maj7, C, A7, Dm.
final _theme = <_Bar>[
  _bar(46, const [53, 57, 62, 65], const [62, 65, 69, 74], const [74, 77, 81, 86]),
  _bar(48, const [52, 55, 60, 62], const [60, 64, 67, 74], const [74, 76, 79, 84]),
  _bar(45, const [52, 55, 57, 60], const [60, 64, 67, 72], const [72, 76, 79, 84]),
  _bar(50, const [53, 57, 60, 64], const [62, 65, 69, 72], const [74, 77, 81, 84]),
  _bar(46, const [53, 57, 62, 65], const [62, 65, 69, 74], const [74, 77, 81, 86]),
  _bar(48, const [52, 55, 60, 62], const [60, 64, 67, 74], const [74, 76, 79, 84]),
  _bar(45, const [52, 55, 61, 67], const [61, 64, 67, 73], const [73, 76, 79, 85]),
  _bar(50, const [53, 57, 62, 64], const [62, 65, 69, 74], const [74, 77, 81, 86]),
];

/// The melody: bar, step, length in steps, key, velocity.
const _melody = <(int, int, int, int, double)>[
  (0, 0, 6, 74, .8), (0, 6, 2, 72, .66), (0, 8, 5, 69, .76), (0, 14, 2, 70, .62), //
  (1, 0, 4, 72, .78), (1, 4, 2, 70, .66), (1, 6, 5, 67, .74), (1, 12, 2, 67, .6), (1, 14, 2, 69, .66), //
  (2, 0, 7, 69, .78), (2, 8, 4, 72, .74), (2, 12, 4, 76, .8), //
  (3, 0, 10, 74, .82), (3, 12, 2, 69, .6), (3, 14, 2, 72, .68), //
  (4, 0, 6, 74, .82), (4, 6, 2, 77, .78), (4, 8, 4, 76, .8), (4, 12, 4, 74, .74), //
  (5, 0, 6, 76, .82), (5, 6, 2, 74, .7), (5, 8, 4, 72, .74), (5, 12, 3, 67, .64), //
  (6, 0, 4, 69, .76), (6, 4, 2, 70, .72), (6, 6, 2, 69, .66), (6, 8, 7, 73, .84), //
  (7, 0, 13, 74, .84),
];

/// What the bell says in the gaps of the melody, in the finale.
const _answer = <(int, int, int, int, double)>[
  (0, 12, 4, 81, .5), (1, 10, 4, 79, .48), (2, 6, 4, 84, .5), (3, 8, 2, 81, .5), (3, 10, 2, 84, .52), //
  (3, 12, 4, 86, .56), (4, 12, 4, 81, .5), (5, 14, 2, 79, .46), (6, 8, 4, 85, .52), (7, 4, 2, 81, .5), //
  (7, 6, 2, 84, .5), (7, 8, 8, 86, .56),
];

Note _note(int bar, num step, num length, int key, double velocity) => Note(
  start: ((bar * 16 + step) * stepTicks).round(),
  length: (length * stepTicks).round(),
  key: key,
  velocity: velocity,
);

List<Note> _hits(Map<int, double> hits) => [
  for (final MapEntry(key: step, value: velocity) in hits.entries) Note(start: step * stepTicks, velocity: velocity),
];

/// A chord that is rolled a little, from the lowest key up.
List<Note> _chord(int bar, num step, num length, List<int> notes, double velocity) => [
  for (final (i, key) in notes.indexed) _note(bar, step + i * .06, length - i * .06, key, velocity),
];

List<Note> _bass(List<_Bar> bars) => [
  for (final (i, h) in bars.indexed) ...[
    _note(i, 0, 4, h.bass, .84),
    _note(i, 6, 3, h.bass, .7),
    _note(i, 10, 2.5, h.bass, .78),
    _note(i, 13, 1, h.bass + 12, .6),
    // On the way to the next bar: the note below or above its root.
    _note(i, 14, 2, _approach(h.bass, bars[(i + 1) % bars.length].bass), .68),
  ],
];

/// A step of D minor below [to], or above it when the line comes from there.
int _approach(int from, int to) {
  const scale = {0, 2, 4, 5, 7, 9, 10};
  final way = from > to ? 1 : -1;
  var key = to + way;
  while (!scale.contains(key % 12)) {
    key += way;
  }
  return key;
}

List<Note> _keys(List<_Bar> bars) => [
  for (final (i, h) in bars.indexed) ...[
    ..._chord(i, 0, 6, h.keys, .64),
    ..._chord(i, 10, 5, h.turn?.keys ?? h.keys, .5),
  ],
];

List<Note> _pad(List<_Bar> bars) => [
  for (final (i, h) in bars.indexed)
    if (h.turn case final turn?) ...[
      for (final k in h.pad) _note(i, 0, 8, k, .62),
      for (final k in turn.pad) _note(i, 8, 8, k, .62),
    ] else
      for (final k in h.pad) _note(i, 0, 16, k, .62),
];

List<Note> _arp(List<_Bar> bars) {
  const run = [(0, 0), (2, 1), (3, 2), (5, 3), (6, 2), (8, 1), (10, 3), (11, 2), (13, 1), (14, 2)];
  return [
    for (final (i, h) in bars.indexed)
      for (final (k, (step, tone)) in run.indexed) _note(i, step, 1, h.arp[tone], k == 0 || k == 5 ? .66 : .48),
  ];
}
