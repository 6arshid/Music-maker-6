import 'dart:math' as math;

import 'package:edner_records_6/model/project.dart';

/// A project far larger than songs are: 120 tracks with 3000 clips (pattern,
/// audio and automation), 100 channels and a pattern with more than 10 000
/// notes. The measuring app (tool/perf/main.dart) and a test work on it.
///
/// The channel with the most notes is the first synth: [stressLead].
Project stressProject({int channels = 100, int patterns = 40, int tracks = 120, int clips = 3000}) {
  final rnd = math.Random(6);
  const sounds = ['kick', 'snare', 'clap', 'hat_closed', 'hat_open', 'rim', 'shaker', 'cowbell'];
  const steps = maxPatternSteps;
  const bar = 16 * stepTicks;
  var id = 1;

  final chans = [
    for (var i = 0; i < channels; i++)
      Channel(
        id: id++,
        name: 'Channel ${i + 1}',
        color: i % 8,
        sampleId: i % 4 == stressLead ? null : 'builtin:${sounds[i % sounds.length]}',
        instrument: i % 4 == stressLead
            ? Instrument.trio(trioPresets[i ~/ 4 % trioPresets.length].values)
            : const Instrument.sampler(),
        params: ChannelParams(insert: i % (mixerInsertCount - 1) + 1, volume: 0.4),
      ),
  ];

  // The big pattern: a dense lead and steps on every other channel.
  final big = <int, List<Note>>{
    for (final (i, c) in chans.indexed)
      c.id: i == stressLead
          ? [
              for (var s = 0; s < steps; s++)
                for (var k = 0; k < 16; k++)
                  Note(
                    start: s * stepTicks + (k.isOdd ? stepTicks ~/ 2 : 0),
                    length: stepTicks ~/ 2,
                    key: 36 + k * 3 + rnd.nextInt(3),
                    velocity: 0.3 + 0.7 * rnd.nextDouble(),
                  ),
            ]
          : [
              for (var s = i % 4; s < steps; s += 8 + i % 5)
                Note(start: s * stepTicks, velocity: 0.4 + 0.6 * rnd.nextDouble()),
            ],
  };
  final pats = [
    Pattern(id: id++, name: 'Pattern 1', steps: steps, notes: big),
    for (var p = 1; p < patterns; p++)
      Pattern(
        id: id++,
        name: 'Pattern ${p + 1}',
        steps: 16 * (1 + p % 4),
        notes: {
          for (var k = 0; k < 3; k++)
            chans[(p * 7 + k * 13) % channels].id: [
              for (var s = k; s < 16 * (1 + p % 4); s += 2 + (p + k) % 5)
                Note(start: s * stepTicks, key: 48 + rnd.nextInt(24)),
            ],
        },
      ),
  ];

  final lanes = [
    for (var i = 0; i < tracks; i++)
      Track(id: id++, name: 'Track ${i + 1}', color: i % 8, insert: i % mixerInsertCount),
  ];
  final perTrack = (clips / tracks).ceil();
  final placed = <Clip>[];
  for (var n = 0; n < clips; n++) {
    final row = n % tracks;
    final at = (n ~/ tracks) * 4 * bar;
    placed.add(switch (row % 10) {
      9 => Clip(
        id: id++,
        trackId: lanes[row].id,
        kind: ClipKind.automation,
        start: at,
        length: 4 * bar,
        name: 'Automation ${row + 1}',
        target: channelTarget(chans[row % channels].id, row % 20 == 9 ? 'vol' : 'pan'),
        points: [for (var k = 0; k <= 16; k++) AutoPoint(k * bar ~/ 4, rnd.nextDouble() * 0.5)],
      ),
      7 || 8 => Clip(
        id: id++,
        trackId: lanes[row].id,
        kind: ClipKind.audio,
        start: at,
        length: 3 * bar,
        sampleId: 'builtin:${row % 10 == 7 ? 'crash' : 'sub_bass'}',
        name: 'Audio ${row + 1}',
        fadeIn: bar ~/ 4,
        fadeOut: bar ~/ 2,
      ),
      _ => Clip(
        id: id++,
        trackId: lanes[row].id,
        kind: ClipKind.pattern,
        start: at,
        length: 4 * bar - bar * (row % 3),
        patternId: pats[1 + (row + n ~/ tracks) % (patterns - 1)].id,
      ),
    });
  }
  placed.sort((a, b) => a.start.compareTo(b.start));
  assert(placed.length == clips && perTrack * tracks >= clips);

  return Project(
    channels: List.unmodifiable(chans),
    patterns: List.unmodifiable(pats),
    arrangement: Arrangement(tracks: List.unmodifiable(lanes), clips: List.unmodifiable(placed)),
    nextId: id,
  );
}

/// Index of the channel with the most notes.
const int stressLead = 3;
