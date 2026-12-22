import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/eq_response.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

/// Round-trips through real JSON text, as a saved project does.
Object? viaText(Object? j) => jsonDecode(jsonEncode(j));

Mixer withRoutes(Map<int, List<MixerRoute>> routes) {
  var m = const Mixer();
  for (final e in routes.entries) {
    m = m.update(e.key, (x) => x.copyWith(routes: e.value));
  }
  return m;
}

void main() {
  group('mixer model', () {
    test('a new mixer: master plus 32 inserts, all feeding the master', () {
      const m = Mixer();
      expect(m.inserts, hasLength(mixerInsertCount));
      expect(m[masterInsert].routes, isEmpty);
      for (var i = 1; i < mixerInsertCount; i++) {
        expect(m[i].routes, [const MixerRoute(to: masterInsert)]);
        expect(m[i].volume, unityVolume);
        expect(m[i].slots, hasLength(fxSlotCount));
      }
      expect(m.sourcesOf(masterInsert), [for (var i = 1; i < mixerInsertCount; i++) i]);
      expect(m.anySolo, isFalse);
    });

    test('JSON keeps every setting, route and effect', () {
      final press = EffectSlot.create(7, FxKind.press).withParam(PressP.ratio, 8).copyWith(mix: 0.5);
      final nave = EffectSlot.create(9, FxKind.nave).copyWith(enabled: false);
      var m = const Mixer();
      m = m.update(
        3,
        (x) => x.copyWith(
          name: 'Drums',
          color: 2,
          volume: 0.65,
          pan: -0.25,
          width: 1.5,
          invert: true,
          mute: true,
          solo: true,
          routes: const [MixerRoute(to: 5, level: 0.75), MixerRoute(to: 6, sidechain: true)],
        ),
      );
      m = m.update(3, (x) => x.withSlot(0, press).withSlot(4, nave));
      m = m.update(5, (x) => x.copyWith(routes: const []));
      final back = Mixer.fromJson(viaText(m.toJson()));
      expect(back, m);
      expect(back[3].slot(0)!.v(PressP.ratio), 8);
      expect(back[3].slot(4)!.enabled, isFalse);
      expect(back[5].routes, isEmpty, reason: 'an unrouted insert stays unrouted');
    });

    test('inputs, arm and monitor are saved; bad ones are dropped', () {
      var m = const Mixer();
      m = m.update(3, (x) => x.copyWith(inputLeft: 0, inputRight: 1, arm: true, monitor: true));
      m = m.update(4, (x) => x.copyWith(inputLeft: 5));
      final j = viaText(m.toJson());
      expect((j as List)[3], containsPair('input', [0, 1]));
      final back = Mixer.fromJson(j);
      expect(back, m);
      expect((back[3].stereoInput, back[3].arm, back[3].monitor), (true, true, true));
      expect((back[4].inputLeft, back[4].stereoInput, back[4].arm), (5, false, false));
      MixerInsert load(Map<String, Object?> x, {bool master = false}) => MixerInsert.fromJson(x, isMaster: master);
      expect(
        load({
          'input': [999, 2],
        }).inputLeft,
        MixerInsert.maxInputChannel,
        reason: 'clamped',
      );
      expect(
        load({
          'input': ['x', 1],
          'arm': true,
        }).hasInput,
        isFalse,
      );
      expect(
        load({
          'input': ['x', 1],
          'arm': true,
        }).arm,
        isFalse,
        reason: 'no arm without an input',
      );
      expect(
        load({
          'input': [0, 1],
          'arm': true,
        }, master: true).hasInput,
        isFalse,
        reason: 'the master has no input',
      );
      expect(
        load({
          'input': [-1, 3],
        }).inputRight,
        -1,
      );
    });

    test('default values are left out of the file', () {
      final j = const Mixer().toJson();
      expect(j.first, {'routes': <Object?>[]});
      expect(j[1], {
        'routes': [
          {'to': 0},
        ],
      });
    });

    test('a missing or empty mixer loads as the default one', () {
      expect(Mixer.fromJson(null), const Mixer());
      expect(Mixer.fromJson(const <Object?>[]), const Mixer());
      final short = Mixer.fromJson(viaText([MixerInsert.master.toJson(), const MixerInsert(name: 'A').toJson()]));
      expect(short.inserts, hasLength(mixerInsertCount));
      expect(short[1].name, 'A');
      expect(short[2], const MixerInsert());
    });

    test('loading drops loops, duplicates, self-routes and master routes', () {
      final raw = viaText(const Mixer().toJson()) as List<Object?>;
      Map<String, Object?> at(int i) => raw[i]! as Map<String, Object?>;
      at(0)['routes'] = [
        {'to': 1},
      ];
      at(1)['routes'] = [
        {'to': 2},
        {'to': 2, 'sc': true},
        {'to': 1},
        {'to': 99},
      ];
      at(2)['routes'] = [
        {'to': 3},
      ];
      at(3)['routes'] = [
        {'to': 1},
        {'to': 0},
      ];
      final m = Mixer.fromJson(raw);
      expect(m[0].routes, isEmpty);
      expect(m[1].routes, [const MixerRoute(to: 2)]);
      expect(m[2].routes, [const MixerRoute(to: 3)]);
      expect(m[3].routes, [const MixerRoute(to: 0)], reason: '3 → 1 would close a loop');
    });

    test('unknown effects load as empty slots, settings are clamped', () {
      final raw = viaText(const Mixer().toJson()) as List<Object?>;
      (raw[1]! as Map<String, Object?>)['slots'] = {
        '0': {'id': 4, 'kind': 'Hyperdrive', 'params': <String, Object?>{}},
        '1': {
          'id': 5,
          'kind': 'Press',
          'mix': 3,
          'params': {'ratio': 500, 'threshold': -6},
        },
      };
      final m = Mixer.fromJson(raw);
      expect(m[1].slot(0), isNull);
      final fx = m[1].slot(1)!;
      expect(fx.kind, FxKind.press);
      expect(fx.mix, 1);
      expect(fx.v(PressP.ratio), 20);
      expect(fx.v(PressP.threshold), -6);
      expect(fx.v(PressP.attack), fx.spec.params[PressP.attack].def, reason: 'missing keys take defaults');
    });

    test('routes may not loop through audio or sidechain feeds', () {
      final m = withRoutes({
        1: const [MixerRoute(to: 2)],
        2: const [MixerRoute(to: 3, sidechain: true)],
      });
      expect(m.feeds(1, 3), isTrue);
      expect(m.canRoute(3, 1), isFalse);
      expect(m.canRoute(3, 2), isFalse);
      expect(m.canRoute(1, 3), isTrue);
      expect(m.canRoute(1, 1), isFalse);
      expect(m.canRoute(masterInsert, 4), isFalse, reason: 'the master only feeds the output');
      expect(m.canRoute(4, masterInsert), isTrue);
      expect(m.canRoute(4, mixerInsertCount), isFalse);
    });

    test('update returns the same mixer when nothing changes', () {
      const m = Mixer();
      expect(identical(m.update(4, (x) => x.copyWith(volume: unityVolume)), m), isTrue);
      expect(identical(m.update(40, (x) => x.copyWith(volume: 0)), m), isTrue);
    });

    test('effects are found by id', () {
      final m = const Mixer().update(6, (x) => x.withSlot(3, EffectSlot.create(42, FxKind.relay)));
      expect(m.locate(42), (6, 3));
      expect(m.effect(42)!.kind, FxKind.relay);
      expect(m.locate(43), isNull);
    });

    test('the engine sync carries parameters, routes and filled slots', () {
      final m = const Mixer()
          .update(2, (x) => x.copyWith(volume: 0.4, invert: true, routes: const [MixerRoute(to: 4, level: 1.5)]))
          .update(2, (x) => x.withSlot(5, EffectSlot.create(11, FxKind.ember)));
      final s = m.toSync();
      expect(s.inserts, hasLength(mixerInsertCount));
      final two = s.inserts[2];
      expect(two.params.volume, 0.4);
      expect(two.params.invert, isTrue);
      expect([for (final r in two.routes) (r.to, r.level, r.sidechain)], [(4, 1.5, false)]);
      expect(two.slots, hasLength(1));
      expect((two.slots.single.slot, two.slots.single.id, two.slots.single.kind), (5, 11, FxKind.ember));
      expect(two.slots.single.params, hasLength(fxKindSpecs[FxKind.ember].params.length));
    });

    test('structure ignores levels and settings but not route types or effects', () {
      final a = const MixerInsert().withSlot(0, EffectSlot.create(1, FxKind.press));
      expect(a.sameStructure(a.copyWith(volume: 0.1, routes: const [MixerRoute(to: 0, level: 0.3)])), isTrue);
      expect(a.sameStructure(a.withSlot(0, a.slot(0)!.withParam(PressP.ratio, 2))), isTrue);
      expect(a.sameStructure(a.copyWith(routes: const [MixerRoute(to: 0, sidechain: true)])), isFalse);
      expect(a.sameStructure(a.withSlot(0, EffectSlot.create(1, FxKind.ceiling))), isFalse);
      expect(a.sameStructure(a.withSlot(1, EffectSlot.create(2, FxKind.ceiling))), isFalse);
      expect(a.sameParams(a.copyWith(pan: 0.5)), isFalse);
    });
  });

  group('effect parameters', () {
    FxParamSpec param(int kind, int index) => fxKindSpecs[kind].params[index];

    test('every kind has a unique name and table-ordered code', () {
      expect(fxKindSpecs, hasLength(19));
      for (var k = 0; k < fxKindSpecs.length; k++) {
        expect(fxKindSpecs[k].code, k);
        expect(fxKindByName(fxKindSpecs[k].name), same(fxKindSpecs[k]));
        for (final p in fxKindSpecs[k].params) {
          expect(p.def, p.clamp(p.def), reason: '${fxKindSpecs[k].name}.${p.key} default is in range');
        }
      }
      expect(fxKindSpecs.map((k) => k.name).toSet(), hasLength(19));
    });

    test('clamping snaps stepped values and rejects NaN', () {
      final ratio = param(FxKind.press, PressP.ratio);
      expect(ratio.clamp(100), 20);
      expect(ratio.clamp(double.nan), ratio.def);
      final type = param(FxKind.contour, ContourP.band(2, ContourP.type));
      expect(type.clamp(2.4), 2);
      expect(type.clamp(99), type.max);
    });

    test('knob positions map back to the same values on every curve', () {
      for (final kind in fxKindSpecs) {
        for (final p in kind.params.where((p) => !p.stepped)) {
          for (final n in [0.0, 0.25, 0.5, 0.9, 1.0]) {
            final v = p.fromNorm(n);
            expect(p.toNorm(v), closeTo(n, 1e-9), reason: '${kind.name}.${p.key} at $n');
          }
        }
      }
      final freq = param(FxKind.contour, ContourP.band(3, ContourP.freq));
      expect(freq.fromNorm(0.5), closeTo(632.46, 0.01), reason: 'log: the geometric middle of 20 Hz–20 kHz');
    });

    test('values read in their units', () {
      String text(int kind, int index, double v) => param(kind, index).valueText(v, persian: false);
      expect(text(FxKind.press, PressP.threshold, -18), '-18 dB');
      expect(text(FxKind.press, PressP.makeup, 3), '+3.0 dB');
      expect(text(FxKind.press, PressP.ratio, 4), '4.0:1');
      expect(text(FxKind.press, PressP.ratio, 20), '∞:1');
      expect(text(FxKind.press, PressP.attack, 0.5), '0.50 ms');
      expect(text(FxKind.press, PressP.release, 1500), '1.50 s');
      expect(text(FxKind.contour, ContourP.band(3, ContourP.freq), 1000), '1.00 kHz');
      expect(text(FxKind.contour, ContourP.band(3, ContourP.freq), 80), '80.0 Hz');
      expect(text(FxKind.contour, ContourP.band(3, ContourP.type), 5), 'Notch');
      expect(param(FxKind.contour, ContourP.band(3, ContourP.type)).valueText(5, persian: true), 'ناچ');
    });

    test('round-off never changes the unit or the decimals', () {
      String text(int kind, int index, double v) => param(kind, index).valueText(v, persian: false);
      final freq = param(FxKind.contour, ContourP.band(3, ContourP.freq));
      final attack = param(FxKind.press, PressP.attack);
      // A knob or an automation lane hands back the value through 0..1.
      expect(text(FxKind.contour, ContourP.band(3, ContourP.freq), freq.fromNorm(freq.toNorm(1000))), '1.00 kHz');
      expect(text(FxKind.press, PressP.attack, attack.fromNorm(attack.toNorm(10))), '10.0 ms');
      expect(text(FxKind.contour, ContourP.band(3, ContourP.freq), 999.9999), '1.00 kHz');
      expect(text(FxKind.contour, ContourP.band(3, ContourP.freq), 9999.7), '10.0 kHz');
      expect(text(FxKind.contour, ContourP.band(3, ContourP.freq), 99.97), '100 Hz');
      expect(text(FxKind.press, PressP.attack, 9.99999), '10.0 ms');
      expect(text(FxKind.press, PressP.release, 999.97), '1.00 s');
      expect(text(FxKind.press, PressP.makeup, -0.04), '0.0 dB');
      expect(text(FxKind.press, PressP.makeup, 9.98), '+10 dB');
    });

    test('an effect slot keeps its settings by key in JSON', () {
      final fx = EffectSlot.create(3, FxKind.relay).withParams({RelayP.feedback: 0.7, RelayP.sync: 0});
      final j = viaText(fx.toJson())! as Map<String, Object?>;
      expect(j['kind'], 'Relay');
      expect((j['params']! as Map)['feedback'], closeTo(0.7, 1e-9));
      expect(EffectSlot.fromJson(j.cast()), fx);
      expect(identical(fx.withParam(RelayP.feedback, 0.7), fx), isTrue, reason: 'no change, same object');
      expect(identical(fx.withParam(999, 1), fx), isTrue);
    });
  });

  group('EQ curve', () {
    EffectSlot eq(Map<int, double> values) => EffectSlot.create(1, FxKind.contour).withParams(values);
    final b = ContourP.band;

    test('the default bands are flat', () {
      final r = ContourResponse(eq(const {}), 48000);
      for (final f in [20.0, 100.0, 1000.0, 9000.0, 20000.0]) {
        expect(r.totalDb(f), closeTo(0, 0.01), reason: '$f Hz');
      }
    });

    test('a bell boosts by its gain at its centre and leaves far bands alone', () {
      final r = ContourResponse(eq({b(3, ContourP.gain): 6, b(3, ContourP.q): 2}), 48000);
      expect(r.bandDb(3, 1000), closeTo(6, 0.01));
      expect(r.totalDb(1000), closeTo(6, 0.05));
      expect(r.totalDb(40), closeTo(0, 0.1));
      expect(r.bandDb(3, 500), inExclusiveRange(0.1, 6));
    });

    test('a 24 dB/oct low cut is 3 dB down at its frequency, 24 dB an octave below', () {
      final r = ContourResponse(eq({b(0, ContourP.on): 1, b(0, ContourP.freq): 200}), 48000);
      expect(r.bands[0], hasLength(2), reason: 'two cascaded sections');
      expect(r.bandDb(0, 200), closeTo(-3, 0.1));
      expect(r.bandDb(0, 100), closeTo(-24, 0.5));
      expect(r.bandDb(0, 2000), closeTo(0, 0.01));
    });

    test('shelves reach their gain, notches cut deep, output gain adds', () {
      final r = ContourResponse(
        eq({
          b(1, ContourP.gain): -9,
          b(5, ContourP.type): 5,
          b(5, ContourP.freq): 3000,
          b(5, ContourP.q): 4,
          ContourP.output: 2,
        }),
        48000,
      );
      expect(r.bandDb(1, 20), closeTo(-9, 0.1));
      expect(r.bandDb(1, 2000), closeTo(0, 0.1));
      expect(r.bandDb(5, 3000), lessThan(-40));
      expect(r.totalDb(12000) - r.bandDb(6, 12000), closeTo(2, 0.05));
    });

    test('a band that is off adds nothing', () {
      final r = ContourResponse(eq({b(3, ContourP.gain): 12, b(3, ContourP.on): 0}), 48000);
      expect(r.bands[3], isEmpty);
      expect(r.totalDb(1000), closeTo(0, 0.01));
    });
  });

  group('routing text', () {
    final l = lookupL10n(const Locale('en'));
    const s = AppSettings();

    test('runs of unnamed inserts fold into ranges', () {
      expect(sourcesText(l, s, const Mixer(), masterInsert, persian: false), 'Inserts 1–32');
      final m = const Mixer()
          .update(5, (x) => x.copyWith(name: 'Bass'))
          .update(1, (x) => x.copyWith(routes: const []))
          .update(7, (x) => x.copyWith(routes: const [MixerRoute(to: 0, sidechain: true)]));
      expect(
        sourcesText(l, s, m, masterInsert, persian: false),
        'Inserts 2–4, Bass, Insert 6, Insert 7 (sidechain), Inserts 8–32',
      );
      expect(sourcesText(l, s, m, 9, persian: false), 'Nothing');
    });

    test('Persian uses Persian digits and separators', () {
      final fa = lookupL10n(const Locale('fa'));
      const sf = AppSettings(languageCode: 'fa');
      final m = const Mixer().update(3, (x) => x.copyWith(routes: const []));
      expect(sourcesText(fa, sf, m, masterInsert, persian: true), 'اینسرت ۱، اینسرت ۲، اینسرت‌های ۴ تا ۳۲');
    });
  });

  group('project edits', () {
    late ProviderContainer c;
    late ProjectNotifier pn;
    Mixer mixer() => c.read(projectProvider).mixer;

    setUp(() async {
      final prefs = await testPrefs();
      c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          engineApiProvider.overrideWithValue(FakeEngineApi()),
        ],
      );
      pn = c.read(projectProvider.notifier);
    });
    tearDown(() => c.dispose());

    test('a fader drag is one undo step', () {
      for (final v in [0.7, 0.6, 0.5, 1.4]) {
        pn.setInsertVolume(2, v);
      }
      expect(mixer()[2].volume, 1, reason: 'clamped');
      pn.seal();
      pn.setInsertPan(2, -3);
      expect(mixer()[2].pan, -1);
      pn.undo();
      expect(mixer()[2].pan, 0);
      pn.undo();
      expect(mixer()[2].volume, unityVolume);
    });

    test('solo is exclusive unless additive; the master has none', () {
      pn.toggleInsertSolo(2);
      pn.toggleInsertSolo(3);
      expect([for (var i = 1; i < 5; i++) mixer()[i].solo], [false, false, true, false]);
      pn.toggleInsertSolo(4, additive: true);
      expect([for (var i = 1; i < 5; i++) mixer()[i].solo], [false, false, true, true]);
      pn.toggleInsertSolo(3, additive: true);
      expect(mixer()[3].solo, isFalse);
      expect(mixer()[4].solo, isTrue);
      pn.toggleInsertSolo(masterInsert);
      expect(mixer()[masterInsert].solo, isFalse);
      pn.toggleInsertMute(5);
      pn.toggleInsertInvert(5);
      expect((mixer()[5].mute, mixer()[5].invert), (true, true));
    });

    test('routes are added, converted, levelled and refused when they would loop', () {
      pn.setRoute(1, 2, on: true);
      pn.setRouteLevel(1, 2, 1.5);
      pn.setRoute(1, 2, on: true, sidechain: true);
      expect(mixer()[1].route(2), const MixerRoute(to: 2, level: 1.5, sidechain: true));
      expect(mixer()[1].routes, hasLength(2), reason: 'still feeds the master');
      pn.setRoute(2, 1, on: true);
      expect(mixer()[2].route(1), isNull);
      pn.toggleRoute(1, 2);
      expect(mixer()[1].route(2), isNull);
      pn.undo();
      expect(mixer()[1].route(2)!.sidechain, isTrue);
    });

    test('route-only keeps sidechain feeds and the send level', () {
      pn.setRoute(4, 6, on: true, sidechain: true);
      pn.setRoute(4, 5, on: true);
      pn.setRouteLevel(4, 5, 0.5);
      pn.routeOnly(4, 5);
      expect(
        mixer()[4].routes,
        unorderedEquals(const [MixerRoute(to: 6, sidechain: true), MixerRoute(to: 5, level: 0.5)]),
      );
      pn.routeOnly(masterInsert, 3);
      expect(mixer()[masterInsert].routes, isEmpty);
    });

    test('effects are added, edited, moved, reset and undone', () {
      final first = c.read(projectProvider).nextId;
      final id = pn.addEffect(3, 0, FxKind.press);
      expect(id, first);
      expect(c.read(projectProvider).nextId, first + 1);
      final other = pn.addEffect(3, 2, FxKind.ceiling);
      expect(other, first + 1);

      for (final v in [6.0, 8.0, 50.0]) {
        pn.setEffectParam(id, PressP.ratio, v);
      }
      expect(mixer().effect(id)!.v(PressP.ratio), 20);
      pn.seal();
      pn.setEffectMix(id, 0.4);
      pn.setEffectEnabled(id, false);

      pn.moveEffect(3, 0, 2);
      expect(mixer()[3].slot(2)!.id, id);
      expect(mixer()[3].slot(0)!.id, other);
      pn.moveEffectTo(id, 7, 9);
      expect(mixer().locate(id), (7, 9));
      expect(mixer()[3].slot(2), isNull);

      pn.resetEffect(id);
      final reset = mixer().effect(id)!;
      expect(reset.v(PressP.ratio), reset.spec.params[PressP.ratio].def);
      expect((reset.enabled, reset.mix), (false, 0.4), reason: 'reset keeps bypass and slot mix');

      pn.removeEffect(7, 9);
      expect(mixer().effect(id), isNull);
      pn.undo();
      pn.undo();
      pn.undo();
      expect(mixer().locate(id), (3, 2));
      expect(mixer().effect(id)!.v(PressP.ratio), 20);
    });

    test('the mixer is saved with the project', () {
      pn.renameInsert(2, '  Vox  ');
      pn.setInsertColor(2, 4);
      pn.addEffect(2, 1, FxKind.tame);
      pn.setRoute(2, 3, on: true, sidechain: true);
      final p = c.read(projectProvider);
      expect(p.mixer[2].name, 'Vox');
      final back = Project.fromJson(viaText(p.toJson())! as Map<String, Object?>);
      expect(back.mixer, p.mixer);
    });
  });
}
