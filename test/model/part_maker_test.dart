import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/music_theory.dart';
import 'package:edner_records_6/model/part_maker.dart';
import 'package:edner_records_6/model/part_place.dart';
import 'package:edner_records_6/model/project.dart';

const bar = ppq * 4;
const aMinor = (tonic: 9, minor: true);

PartRequest req(PartStyle s, {int bars = 8, int seed = 1, double energy = 0.5, List<ChordEvent>? chords}) =>
    PartRequest(
      style: s,
      key: aMinor,
      start: 0,
      end: bars * bar,
      barTicks: bar,
      chords: chords ?? progression(aMinor, 0, bars * bar, bar),
      seed: seed,
      energy: energy,
    );

void main() {
  test('about 55 styles over the five roles, each playing something', () {
    expect(partStyles.length, greaterThanOrEqualTo(55));
    expect({for (final s in partStyles) s.id}.length, partStyles.length);
    for (final r in PartRole.values) {
      expect(stylesOf(r).length, greaterThanOrEqualTo(11), reason: '$r');
    }
    for (final s in partStyles) {
      final n = generatePart(req(s));
      expect(n.count, greaterThan(0), reason: s.id);
      for (final l in n.lanes.values) {
        for (final x in l) {
          expect(x.start, inInclusiveRange(0, 8 * bar - 1), reason: s.id);
          expect(x.start + x.length, lessThanOrEqualTo(8 * bar), reason: s.id);
          expect(x.length, greaterThan(0), reason: s.id);
          expect(x.key, inInclusiveRange(0, 127), reason: s.id);
          expect(x.velocity, inInclusiveRange(0.05, 1.0), reason: s.id);
        }
      }
    }
  });

  test('the same request gives the same part; another seed a different one', () {
    final s = styleById('melody.hook')!;
    final a = generatePart(req(s)), b = generatePart(req(s)), c = generatePart(req(s, seed: 2));
    String keys(PartNotes n) => n.lanes['']!.map((x) => '${x.start}:${x.key}').join(',');
    expect(keys(a), keys(b));
    expect(keys(a), isNot(keys(c)));
  });

  test('pitched parts stay in the key and on the chords', () {
    final scale = scaleOf(aMinor);
    for (final id in ['melody.stepwise', 'melody.hook', 'bass.pop', 'chords.block', 'pad.sustain']) {
      final notes = generatePart(req(styleById(id)!)).lanes['']!;
      final inKey = notes.where((n) => scale.contains(n.key % 12)).length;
      expect(inKey / notes.length, greaterThan(0.9), reason: id);
    }
    // Held chords play exactly the chord of their bar.
    final chords = progression(aMinor, 0, 4 * bar, bar);
    final block = generatePart(req(styleById('chords.block')!, bars: 4, chords: chords)).lanes['']!;
    for (final n in block) {
      final c = chords.lastWhere((c) => c.tick <= n.start);
      expect(c.pitchClasses, contains(n.key % 12));
    }
  });

  test('drums use the engine drum sounds and calm parts are lighter', () {
    final s = styleById('drums.funk')!;
    final busy = generatePart(req(s, energy: 0.9)), calm = generatePart(req(s, energy: 0.1));
    expect(busy.lanes.keys, containsAll(['kick', 'snare', 'hat_closed']));
    expect(calm.count, lessThan(busy.count));
  });

  test('prompts in English and Persian pick role, style, energy and length', () {
    final en = PartPrompt.parse('a busy funky bass line, 8 bars');
    expect(en.role, PartRole.bass);
    expect(en.style?.id, 'bass.funk');
    expect(en.energy, greaterThan(0.7));
    expect(en.bars, 8);
    final fa = PartPrompt.parse('یک ریتم هیپ‌هاپ آرام ۴ میزان');
    expect(fa.role, PartRole.drums);
    expect(fa.style?.id, 'drums.boombap');
    expect(fa.energy, lessThan(0.4));
    expect(fa.bars, 4);
    expect(PartPrompt.parse('پد بم و تاریک').octave, -1);
  });

  test('auto-match fills the missing role with a style for the tempo', () {
    const pic = SongPicture(key: aMinor, keySure: 0.8, drumHitsPerBar: 20, roles: {PartRole.drums});
    final (style, energy) = autoMatch(pic, 140);
    expect(style.role, PartRole.bass);
    expect(style.suits(140), isTrue);
    expect(energy, closeTo(20 / 32, 0.01));
  });

  test('the key of a project comes from its chord track or its notes', () {
    var p = Project.initial();
    final melody = Channel(
      id: 50,
      name: 'm',
      instrument: Instrument.trio(const {}, ''),
      params: const ChannelParams(oneShot: false),
    );
    p = p.copyWith(channels: [...p.channels, melody]);
    // G major scale notes, leaning on G.
    final notes = [
      for (final (i, k) in [67, 71, 74, 67, 72, 76, 74, 67, 66, 69, 67].indexed)
        Note(start: i * 480, length: 480, key: k),
    ];
    p = p.updatePattern((x) => x.withNotes(50, notes));
    expect(keyOfProject(p)!.$1, (tonic: 7, minor: false));
    p = p.copyWith(arrangement: p.arrangement.withChords(progression((tonic: 2, minor: true), 0, 8 * bar, bar)));
    expect(keyOfProject(p)!.$1, (tonic: 2, minor: true));
  });

  test('placing a part adds channels, a pattern and a clip; regenerating cuts a section', () {
    final p0 = Project.initial();
    final drums = generatePart(req(styleById('drums.rock')!, bars: 8));
    Channel make(String lane, int id, int color) => Channel(
      id: id,
      name: lane,
      sampleId: 'builtin:$lane',
      color: color,
      params: const ChannelParams(rootKey: defaultStepKey),
    );
    final placed = placePart(
      p0,
      drums,
      start: 4 * bar,
      barTicks: bar,
      tempo: 120,
      patternName: 'Drums',
      trackName: 'Drums',
      newChannel: make,
      chords: progression(aMinor, 0, 8 * bar, bar),
    );
    final p1 = placed.project;
    expect(p1.channels.length, p0.channels.length + drums.lanes.length);
    final clip = p1.arrangement.clips.single;
    expect((clip.start, clip.length, clip.trackId), (4 * bar, 8 * bar, placed.trackId));
    expect(p1.patternById(clip.patternId)!.steps, 8 * 16);
    expect(p1.arrangement.chords.length, 8);
    expect(
      {
        for (final c in [...p1.channels.map((c) => c.id), ...p1.patterns.map((x) => x.id), clip.id]) c,
      }.length,
      p1.channels.length + p1.patterns.length + 1,
      reason: 'ids are unique',
    );

    // Regenerate bars 2..4 of the part (song bars 6..8).
    final again = generatePart(
      PartRequest(
        style: styleById('drums.rock')!,
        key: aMinor,
        start: 6 * bar,
        end: 8 * bar,
        barTicks: bar,
        chords: const [],
        seed: 9,
      ),
    );
    final p2 = placePart(
      p1,
      again,
      start: 6 * bar,
      barTicks: bar,
      tempo: 120,
      patternName: 'Drums',
      trackName: 'Drums',
      newChannel: make,
      channels: placed.channels,
      trackId: placed.trackId,
    ).project;
    final clips = [...p2.arrangement.clips]..sort((a, b) => a.start.compareTo(b.start));
    expect(clips.map((c) => (c.start, c.end)), [(4 * bar, 6 * bar), (6 * bar, 8 * bar), (8 * bar, 12 * bar)]);
    expect(clips[2].offset, 4 * bar, reason: 'the tail keeps playing from where it was');
    expect(p2.channels.length, p1.channels.length, reason: 'the same channels are reused');
  });

  test('a part longer than a pattern can hold is split into patterns', () {
    final n = generatePart(req(styleById('pad.sustain')!, bars: 40));
    final placed = placePart(
      Project.initial(),
      n,
      start: 0,
      barTicks: bar,
      tempo: 120,
      patternName: 'Pad',
      trackName: 'Pad',
      newChannel: (l, id, c) => Channel(id: id, name: 'pad', color: c, instrument: Instrument.trio(const {}, '')),
    );
    expect(placed.patternIds.length, 2);
    final clips = placed.project.arrangement.clips;
    expect(clips.map((c) => c.length).fold(0, (a, b) => a + b), 40 * bar);
  });
}
