import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';

Clip auto(
  int id,
  int start,
  int length,
  List<AutoPoint> points, {
  String target = 'swing',
  int track = 1,
  int offset = 0,
}) => Clip(
  id: id,
  trackId: track,
  kind: ClipKind.automation,
  start: start,
  length: length,
  offset: offset,
  target: target,
  points: points,
);

List<AutoPoint> flat(double v) => [AutoPoint(0, v)];

Project withClips(List<Clip> clips, {List<Track>? tracks, Project? base}) {
  final p = base ?? Project.initial();
  return p.copyWith(
    arrangement: p.arrangement
        .copyWith(
          tracks: tracks ?? const [Track(id: 1, name: 'A'), Track(id: 2, name: 'B')],
        )
        .withClips(clips),
  );
}

void main() {
  group('ValueMap', () {
    test('curves map knob positions like the knobs do', () {
      expect(const ValueMap(0, 5, curve: MapCurve.cube).value(0.5), closeTo(0.625, 1e-12));
      expect(const ValueMap(20, 20000, curve: MapCurve.log).value(0.5), closeTo(632.455532, 1e-5));
      expect(const ValueMap(0, 100, curve: MapCurve.square).value(0.5), 25);
      expect(const ValueMap(-1, 1).value(0.75), 0.5);
      expect(const ValueMap(0, 1).value(double.nan), 0);
      expect(const ValueMap(0, 1).value(3), 1);
    });

    test('norm inverts value', () {
      for (final m in const [
        ValueMap(0, 5, curve: MapCurve.cube),
        ValueMap(20, 20000, curve: MapCurve.log),
        ValueMap(0, 100, curve: MapCurve.square),
        ValueMap(-24, 24),
      ]) {
        for (final n in [0.0, 0.1, 0.37, 0.5, 0.9, 1.0]) {
          expect(m.norm(m.value(n)), closeTo(n, 1e-9), reason: '$m at $n');
        }
      }
    });

    test('steps round like the knobs, tables give engine values', () {
      // Pitch: 0.01 semitone steps, exactly as the channel knob rounds.
      final pitch = const ValueMap(-24, 24, step: 0.01).value(0.5371);
      expect(pitch, ((0.5371 * 48 - 24) * 100).round() / 100);
      expect(tempoMap.value(tempoMap.norm(128.5)), 128.5);
      final ratio = ValueMap(0, orbitRatios.length - 1.0, step: 1, table: orbitRatios);
      expect(ratio.value(1), orbitRatios.length - 1);
      expect(ratio.engineValue(1), 16);
      expect(ratio.engineValue(0), 0.5);
      expect(synthMap(InstrumentKind.trio, 'l1.wave', trioSpecs['l1.wave']!).engineValue(1), 5);
    });

    test('the DTO carries the curve code and table', () {
      final dto = const ValueMap(0, 19, step: 1, table: orbitRatios).toDto();
      expect(dto.curve, 0);
      expect(dto.step, 1);
      expect(dto.table.length, orbitRatios.length);
      expect(const ValueMap(20, 20000, curve: MapCurve.log).toDto().curve, 1);
      expect(const ValueMap(0, 5, curve: MapCurve.cube).toDto().curve, 3);
    });
  });

  group('AutoTarget', () {
    final base = Project.initial().copyWith(
      channels: [
        ...Project.initial().channels,
        Channel(id: 20, name: 'Lead', instrument: Instrument.trio()),
        Channel(id: 21, name: 'Bell', instrument: Instrument.orbit()),
        Channel(id: 22, name: 'Kit', instrument: Instrument.kit()),
      ],
      mixer: const Mixer()
          .update(3, (x) => x.withSlot(0, EffectSlot.create(90, 0)))
          .update(3, (x) => x.copyWith(routes: const [MixerRoute(to: 5, level: 0.5), MixerRoute(to: 0)])),
    );

    test('channel fields read and write project values', () {
      final t = AutoTarget.resolve('ch:1:vol', base)!;
      expect(t.norm(base), base.channelById(1)!.params.volume);
      final p = t.write(base, 0.5);
      expect(p.channelById(1)!.params.volume, 0.5);
      expect(identical(t.write(p, 0.5), p), isTrue, reason: 'unchanged writes keep the project');
      final cutoff = AutoTarget.resolve('ch:1:cutoff', base)!;
      expect(cutoff.write(base, 0.5).channelById(1)!.params.cutoff, closeTo(632.455532, 1e-5));
      final attack = AutoTarget.resolve('ch:1:attack', base)!;
      expect(attack.write(base, 0.5).channelById(1)!.params.attack, closeTo(0.625, 1e-12));
    });

    test('synth parameters follow the instrument kind', () {
      final cutoff = AutoTarget.resolve('syn:20:cutoff', base)!;
      expect(cutoff.map.curve, MapCurve.log);
      expect(cutoff.write(base, 1).channelById(20)!.instrument.v('cutoff'), 20000);
      final ratio = AutoTarget.resolve('syn:21:op2.ratio', base)!;
      final p = ratio.write(base, 1);
      expect(p.channelById(21)!.instrument.v('op2.ratio'), orbitRatios.length - 1, reason: 'stores the index');
      expect(ratio.map.engineValue(1), 16, reason: 'the engine gets the ratio');
      expect(AutoTarget.resolve('syn:20:op2.ratio', base), isNull, reason: 'not a Trio parameter');
      expect(AutoTarget.resolve('syn:1:cutoff', base), isNull, reason: 'a sampler has no synth');
    });

    test('pads, inserts, sends, effects, swing and tempo', () {
      final tune = AutoTarget.resolve('pad:22:3:tune', base)!;
      expect(tune.write(base, 1).channelById(22)!.instrument.pads[3].tune, 24);
      final decay = AutoTarget.resolve('pad:22:0:decay', base)!;
      expect(decay.write(base, 0).channelById(22)!.instrument.pads[0].decay, 0.02);
      expect(AutoTarget.resolve('pad:22:16:tune', base), isNull);
      expect(AutoTarget.resolve('pad:20:0:tune', base), isNull, reason: 'not a kit');

      expect(AutoTarget.resolve('ins:3:pan', base)!.write(base, 0).mixer[3].pan, -1);
      expect(AutoTarget.resolve('ins:3:width', base)!.write(base, 1).mixer[3].width, 2);
      final send = AutoTarget.resolve('send:3:5', base)!;
      expect(send.norm(base), 0.25);
      expect(send.write(base, 1).mixer[3].route(5)!.level, 2);
      expect(AutoTarget.resolve('send:3:7', base), isNull, reason: 'no such route');

      final fx = AutoTarget.resolve('fx:90:0', base)!;
      final spec = fxKindSpecs[0].params[0];
      expect(fx.map, fxMap(spec));
      expect(fx.write(base, 1).mixer.effect(90)!.v(0), spec.max);
      expect(AutoTarget.resolve('fxmix:90', base)!.write(base, 0.25).mixer.effect(90)!.mix, 0.25);
      expect(AutoTarget.resolve('fx:91:0', base), isNull);

      expect(AutoTarget.resolve('swing', base)!.write(base, 0.4).swing, 0.4);
      final tempo = AutoTarget.resolve('tempo', base)!;
      expect(tempo.isTempo, isTrue);
      expect(identical(tempo.write(base, 0.3), base), isTrue, reason: 'the tempo is the transport\'s');
      expect(tempo.norm(base, tempo: 210), 0.5);
    });

    test('malformed keys resolve to nothing', () {
      for (final k in ['', 'ch', 'ch:x:vol', 'ch:1:nope', 'ins:99:vol', 'fx:a:b', 'send:1', 'syn:20:', 'pitch']) {
        expect(AutoTarget.resolve(k, base), isNull, reason: k);
      }
    });
  });

  group('AutoLane', () {
    AutoLane lane(List<Clip> clips) => AutoLane.of('swing', clips)!;

    test('curves interpolate by shape', () {
      final l = lane([
        auto(1, 0, 400, const [
          AutoPoint(0, 0, AutoCurve.linear),
          AutoPoint(100, 1, AutoCurve.step),
          AutoPoint(200, 0, AutoCurve.smooth),
          AutoPoint(300, 1),
        ]),
      ]);
      expect(l.valueAt(50), closeTo(0.5, 1e-12));
      expect(l.valueAt(150), 1);
      expect(l.valueAt(250), closeTo(0.5, 1e-12));
      expect(l.valueAt(225), closeTo((1 - 0.7071067811865476) / 2, 1e-9));
      expect(l.valueAt(350), 1);
    });

    test('equal ticks jump: the later point holds from its tick', () {
      final l = lane([
        auto(1, 0, 200, const [AutoPoint(0, 0.2), AutoPoint(100, 0.2), AutoPoint(100, 0.9), AutoPoint(200, 0.9)]),
      ]);
      expect(l.valueAt(99.999), closeTo(0.2, 1e-12));
      expect(l.valueAt(100), 0.9);
      final first = lane([
        auto(1, 0, 200, const [AutoPoint(50, 0.1), AutoPoint(50, 0.7), AutoPoint(150, 0.7)]),
      ]);
      expect(first.valueAt(49), 0.1);
      expect(first.valueAt(50), 0.7);
    });

    test('the later start wins inside clips, gaps hold the last end', () {
      // A [0, 1000) = 0.1, B [400, 600) = 0.5, C [2000, 3000) = 0.9.
      final l = lane([auto(3, 2000, 1000, flat(0.9)), auto(1, 0, 1000, flat(0.1)), auto(2, 400, 200, flat(0.5))]);
      expect(l.valueAt(-50), 0.1, reason: 'before the first clip: its start');
      expect(l.valueAt(300), 0.1);
      expect(l.valueAt(500), 0.5, reason: 'the later start wins');
      expect(l.valueAt(700), 0.1, reason: 'back to the longer clip');
      expect(l.valueAt(1500), 0.1, reason: 'gap: the clip that ended last');
      expect(l.valueAt(2500), 0.9);
      expect(l.valueAt(9000), 0.9);
    });

    test('equal starts: the later one in playlist order wins', () {
      final l = lane([auto(1, 0, 500, flat(0.2)), auto(2, 0, 500, flat(0.8))]);
      expect(l.valueAt(100), 0.8);
      expect(l.valueAt(-10), 0.8);
    });

    test('a gap holds the value at the end of the clip that ended last', () {
      final l = lane([
        auto(1, 0, 1000, const [AutoPoint(0, 0), AutoPoint(2000, 1)]),
        auto(2, 1200, 100, flat(0.3)),
      ]);
      expect(l.valueAt(1100), closeTo(0.5, 1e-12), reason: 'the curve at the clip end, not its last point');
    });

    test('a trimmed clip keeps its curve where it was', () {
      // Curve origin at 0 (start 500, offset 500): value at 750 = 0.75.
      final l = lane([
        auto(1, 500, 500, const [AutoPoint(0, 0), AutoPoint(1000, 1)], offset: 500),
      ]);
      expect(l.valueAt(750), closeTo(0.75, 1e-12));
      expect(l.valueAt(100), closeTo(0.5, 1e-12), reason: 'before the clip: its start value');
    });
  });

  group('lanes in the project', () {
    test('muted clips and muted tracks do not play; solo does not matter', () {
      final p = withClips(
        [
          auto(10, 0, 960, flat(0.2)),
          auto(11, 960, 960, flat(0.4)).copyWith(muted: true),
          auto(12, 0, 960, flat(0.6), target: 'ch:1:vol', track: 2),
          auto(13, 0, 960, flat(0.8), target: 'ch:99:vol'),
        ],
        tracks: const [
          Track(id: 1, name: 'A', solo: true),
          Track(id: 2, name: 'B', mute: true),
        ],
      );
      final lanes = buildLanes(p.arrangement);
      expect(lanes.keys, ['swing', 'ch:99:vol']);
      final sync = automationSync(p);
      expect(sync.map((l) => l.target), ['swing'], reason: 'unknown channels are dropped');
      expect(sync.single.clips.single.start, 0);
    });

    test('points are sent in absolute ticks', () {
      final p = withClips([
        auto(10, 960, 960, const [AutoPoint(0, 0.1), AutoPoint(480, 0.9)], offset: 240),
      ]);
      final pts = automationSync(p).single.clips.single.points;
      expect([for (final x in pts) x.tick], [720.0, 1200.0]);
      expect(pts.last.value, closeTo(0.9, 1e-6));
    });

    test('the arrangement sync carries the lanes', () {
      final p = withClips([auto(10, 0, 960, flat(0.5))]);
      expect(p.toSync().arrangement.automation.single.target, 'swing');
      expect(p.toSync().arrangement.audioClips, isEmpty);
    });

    test('applyLanes writes every lane but the tempo', () {
      final p = withClips([
        auto(10, 0, 960, flat(0.3)),
        auto(11, 0, 960, flat(0.5), target: 'ch:2:pan'),
        auto(12, 0, 960, flat(1), target: 'tempo'),
      ]);
      final out = applyLanes(p, buildLanes(p.arrangement), 100);
      expect(out.swing, 0.3);
      expect(out.channelById(2)!.params.pan, 0);
      expect(identical(applyLanes(out, buildLanes(out.arrangement), 100), out), isTrue);
    });
  });

  group('recording helpers', () {
    test('thinCurve keeps corners and drops points on lines', () {
      final pts = [for (var i = 0; i <= 10; i++) (i * 10.0, i / 10)] + [(110.0, 0.0)];
      final thin = thinCurve(pts);
      expect(thin, [(0.0, 0.0), (100.0, 1.0), (110.0, 0.0)]);
      expect(thinCurve([(0.0, 0.5)]), [(0.0, 0.5)]);
    });

    test('a pass becomes a clip starting at its first tick', () {
      final c = clipFromPass([(1000.4, 0.2), (1100.0, 0.4), (1200.0, 0.6), (1700.0, 0.6)], 'swing', 'Swing')!;
      expect(c.start, 1000);
      expect(c.length, 700);
      expect(c.points.first, const AutoPoint(0, 0.2));
      expect(c.points.last.tick, 700);
      expect(c.points.length, 3, reason: 'the ramp is a line');
      final short = clipFromPass([(500.0, 0.3)], 'swing', 'Swing')!;
      expect(short.length, ppq ~/ 4);
      expect(clipFromPass([], 'swing', 'Swing'), isNull);
    });

    test('punching cuts the range out of the target\'s clips', () {
      final clips = [
        auto(1, 0, 1000, const [AutoPoint(0, 0), AutoPoint(1000, 1)]), // across the start
        auto(2, 1200, 300, flat(0.5)), // inside
        auto(3, 1800, 600, flat(0.7)), // across the end
        auto(4, 1000, 400, flat(0.1), target: 'ch:1:vol'), // another target
        auto(5, 3000, 3000, flat(0.9)), // contains the second range
      ];
      final r = punchAutomation(clips, 'swing', 500, 2000, nextId: 50);
      final byId = {for (final c in r.clips) c.id: c};
      expect(byId[1]!.end, 500);
      expect(byId.containsKey(2), isFalse);
      expect(byId[3]!.start, 2000);
      expect(byId[3]!.offset, 200);
      expect(byId[4]!.start, 1000);
      expect(r.nextId, 50);

      final split = punchAutomation(clips, 'swing', 4000, 5000, nextId: 50);
      final parts = split.clips.where((c) => c.start >= 3000 && c.target == 'swing').toList();
      expect(parts.map((c) => (c.id, c.start, c.end, c.offset)), [(5, 3000, 4000, 0), (50, 5000, 6000, 2000)]);
      expect(split.nextId, 51);

      final crumbs = punchAutomation([auto(1, 0, 1000, flat(0.5))], 'swing', 10, 990, nextId: 9);
      expect(crumbs.clips, isEmpty, reason: 'pieces shorter than the minimum go');
    });

    test('automation goes to a free track, preferring one with the target', () {
      final a = withClips([
        auto(1, 0, 960, flat(0.5), target: 'ch:1:vol', track: 1),
        auto(2, 0, 960, flat(0.5), track: 2),
      ]).arrangement;
      expect(automationRow(a, 'swing', 1000, 2000), 1, reason: 'the swing track is free there');
      expect(automationRow(a, 'swing', 0, 500), 2, reason: 'no track is free: a new row');
      expect(automationRow(a, 'ch:2:pan', 1000, 2000), 0);
    });
  });

  group('JSON', () {
    test('automation clips round-trip', () {
      final c = auto(7, 480, 1920, const [
        AutoPoint(0, 0.25),
        AutoPoint(960, 0.75, AutoCurve.smooth),
      ]).copyWith(name: 'Kick · Volume');
      final back = Clip.fromJson(c.toJson());
      expect(back, c);
      expect(back.isAutomation, isTrue);
      expect(c.toJson()['points'], [
        [0, 0.25],
        [960, 0.75, 2],
      ]);
    });

    test('bad points are dropped and values clamped', () {
      final j = auto(7, 0, 100, const []).toJson()
        ..['points'] = [
          [10, 2],
          'x',
          [5],
          [0, 0.5, 9],
        ];
      final back = Clip.fromJson(j);
      expect(back.points, const [AutoPoint(0, 0.5, AutoCurve.smooth), AutoPoint(10, 1)]);
    });

    test('MIDI links round-trip with the project', () {
      final p = Project.initial().copyWith(
        midiLinks: const [
          MidiLink(source: 21, target: 'ch:1:vol', name: 'Kick · Volume'),
          MidiLink(source: 128, target: 'tempo'),
        ],
      );
      final back = Project.fromJson(p.toJson());
      expect(back.midiLinks, p.midiLinks);
      expect(MidiLink.fromJson({'source': 200, 'target': 'x'}), isNull);
      expect(MidiLink.fromJson({'source': 1}), isNull);
      expect(MidiLink.reserved(64), isTrue);
      expect(MidiLink.reserved(123), isTrue);
      expect(MidiLink.reserved(21), isFalse);
    });
  });
}
