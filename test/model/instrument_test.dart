import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/model/project.dart';

void main() {
  test('param specs map knob positions both ways', () {
    for (final spec in [...trioSpecs.values, ...orbitSpecs.values]) {
      for (final n in [0.0, 0.25, 0.5, 1.0]) {
        final v = spec.fromNorm(n);
        expect(v, inInclusiveRange(spec.min, spec.max), reason: spec.id);
        expect(
          spec.fromNorm(spec.toNorm(v)),
          closeTo(v, (spec.max - spec.min) * 1e-6 + (spec.step ?? 0)),
          reason: spec.id,
        );
      }
      expect(spec.clamp(spec.def), spec.def, reason: '${spec.id} default is a valid value');
    }
    // Cutoff is exponential: the middle of the knob is ~630 Hz, not 10 kHz.
    expect(trioSpecs['cutoff']!.fromNorm(0.5), closeTo(632, 5));
  });

  test('withValue clamps, quantizes and marks the patch as edited', () {
    final inst = Instrument.trio(trioPresets[1].values, trioPresets[1].name);
    expect(inst.patchName, 'Saw Lead');
    final edited = inst.withValue('unison', 5.4).withValue('cutoff', 99999);
    expect(edited.v('unison'), 5);
    expect(edited.v('cutoff'), 20000);
    expect(edited.patchName, '');
    expect(identical(edited.withValue('unison', 5), edited), isTrue, reason: 'no-op edits keep the object');
  });

  test('Trio and Orbit build engine descriptions', () {
    final t = Instrument.trio({'o1.wave': 2, 'l2.wave': 4, 'l2.target': 2}).trioDto();
    expect(t.osc.length, 3);
    expect(t.osc[0].wave, 2);
    expect(t.osc[2].level, 0, reason: 'default third oscillator is silent');
    expect(t.lfo[1].wave, 5, reason: 'S&H is engine wave 5');
    expect(t.lfo[1].target, 2);
    final o = Instrument.orbit({'op2.ratio': 6, 'alg': 4}).orbitDto();
    expect(o.ops.length, 4);
    expect(o.ops[1].ratio, 3.5);
    expect(o.algorithm, 4);
    final sync = Instrument.kit().toSync();
    expect(sync.kind, 3);
    expect(sync.kit!.length, kitPadCount);
    expect(sync.kit![4].choke, 1, reason: 'hats share a choke group');
  });

  test('every factory preset only uses known parameters', () {
    for (final p in trioPresets) {
      for (final k in p.values.keys) {
        expect(trioSpecs.containsKey(k), isTrue, reason: '${p.name}: $k');
      }
    }
    for (final p in orbitPresets) {
      for (final k in p.values.keys) {
        expect(orbitSpecs.containsKey(k), isTrue, reason: '${p.name}: $k');
      }
    }
  });

  test('instruments and slide notes survive JSON', () {
    final channels = [
      Channel(id: 1, name: 'Lead', instrument: Instrument.trio({'cutoff': 900}, 'Mine')),
      Channel(id: 2, name: 'Keys', instrument: Instrument.orbit({'alg': 3})),
      Channel(id: 3, name: 'Drums', instrument: Instrument.kit()),
      Channel(
        id: 4,
        name: 'Piano',
        instrument: Instrument.soundFont('C:/sf/gm.sf2', bank: 0, preset: 4, presetName: 'EP'),
      ),
      const Channel(id: 5, name: 'Kick', sampleId: 'builtin:kick'),
    ];
    final p = Project(
      channels: channels,
      patterns: [
        const Pattern(id: 9, name: 'A').withNotes(1, const [Note(start: 0, key: 64, slide: true)]),
      ],
    );
    final back = Project.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>);
    for (var i = 0; i < channels.length; i++) {
      expect(back.channels[i].instrument, channels[i].instrument);
    }
    expect(back.patterns.first.notesOf(1).single.slide, isTrue);
    final sync = back.toSync();
    expect(sync.channels[3].instrument.sf2!.fontId, 'sf2:C:/sf/gm.sf2');
    expect(sync.channels[0].sampleId, isNull);
    expect(sync.channels[4].sampleId, 'builtin:kick');
    expect(sync.patterns.first.channelNotes.single.notes.single.slide, isTrue);
  });

  test('structure vs knob changes', () {
    final kit = Instrument.kit();
    expect(kit.sameStructure(kit.withPad(0, kit.pads[0].copyWith(tune: 3))), isTrue);
    expect(kit.sameStructure(kit.withPad(0, kit.pads[0].copyWith(sampleId: 'builtin:rim'))), isFalse);
    expect(Instrument.trio().sameStructure(Instrument.orbit()), isFalse);
    final sf = Instrument.soundFont('a.sf2');
    expect(sf.sameStructure(sf.copyWith(preset: 3)), isTrue);
    expect(sf.sameStructure(Instrument.soundFont('b.sf2')), isFalse);
  });
}
