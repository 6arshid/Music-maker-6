import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';

import '../helpers/plugins.dart';

void main() {
  final state = Uint8List.fromList([1, 2, 255]);
  final full = roomUse
      .copyWith(state: state)
      .withParam(7, const PluginParamRange('Size', -12, 12))
      .withParam(4000000000, const PluginParamRange('Mode', 0, 3, stepped: true));

  /// Through the text of a file and back.
  Map<String, Object?> written(Map<String, Object?> j) => (jsonDecode(jsonEncode(j)) as Map).cast();

  test('a plugin survives a file, apart from what it was copied from', () {
    expect(PluginUse.fromJson(written(full.toJson())), full);
    expect(PluginUse.fromJson(written(full.copyWith(copyOf: 'ch:1').toJson())), full);
    expect(PluginUse.fromJson(written(roomUse.toJson())), roomUse);
  });

  test('what is broken in a file is left out', () {
    expect(PluginUse.fromJson(null), isNull);
    expect(PluginUse.fromJson(const {'format': 'clap', 'path': 'x'}), isNull);
    final use = PluginUse.fromJson({
      ...room.toJson(),
      'state': '***',
      'params': {
        'a': {'min': 0, 'max': 1},
        '1': {'min': 1, 'max': 1},
        '2': {'name': 'Ok', 'min': 0, 'max': 2},
        '3': 5,
      },
    })!;
    expect(use.name, room.id, reason: 'a plugin without a name is called by its id');
    expect(use.state, isNull);
    expect(use.params, {2: const PluginParamRange('Ok', 0, 2)});
  });

  test('a slot with a plugin survives a file and goes to the engine', () {
    final slot = EffectSlot.plugin(9, full).copyWith(enabled: false, mix: 0.25);
    expect(EffectSlot.fromJson(written(slot.toJson())), slot);
    expect(slot.name, 'Room');
    expect(slot.spec.params, isEmpty);
    final dto = slot.toDto(3);
    expect((dto.kind, dto.plugin), (pluginFxKind, room.toDto()));
    expect(slot.sameDevice(slot.copyWith(mix: 1)), isTrue);
    expect(slot.sameDevice(const EffectSlot.plugin(9, keysUse)), isFalse, reason: 'another plugin in the same slot');
    expect(slot.sameDevice(EffectSlot.create(9, 0)), isFalse);
  });

  test('an instrument that is a plugin survives a file', () {
    final i = Instrument.plugin(full);
    expect(Instrument.fromJson(written(i.toJson())), i);
    expect(Instrument.fromJson(const {'kind': 'plugin'}).kind, InstrumentKind.sampler, reason: 'nothing to play it');
  });

  test('targets name a plugin and a parameter', () {
    for (final key in [effectPluginKey(12), channelPluginKey(3)]) {
      expect(pluginOfTarget(pluginTarget(key, 4000000000)), (key: key, param: 4000000000));
    }
    expect(pluginOfTarget(fxTarget(12, 3)), isNull);
    expect(pluginOfTarget(channelTarget(1, 'vol')), isNull);
    expect(pluginTarget('fx:12', 3), isNot(fxTarget(12, 3)));
  });

  group('project', () {
    final p = Project.initial();
    final withFx = p.copyWith(
      mixer: p.mixer.update(1, (x) => x.withSlot(0, EffectSlot.plugin(500, full))),
      nextId: 501,
    );

    test('finds its plugins by the names the engine has for them', () {
      expect(p.plugins, isEmpty);
      expect(withFx.plugins, {'fx:500': full});
      expect(withFx.pluginUse('fx:500'), full);
      for (final key in ['fx:1', 'ch:500', 'fx:', 'x']) {
        expect(withFx.pluginUse(key), isNull, reason: key);
      }
    });

    test('takes the settings of those that run and keeps the rest', () {
      final now = Uint8List.fromList([9]);
      expect(withFx.withPluginStates({'fx:500': now}).pluginUse('fx:500')!.state, now);
      expect(identical(withFx.withPluginStates(const {}), withFx), isTrue);
    });

    test('automation knows the range of a parameter without the plugin', () {
      final target = AutoTarget.resolve(pluginTarget('fx:500', 7), withFx)!;
      expect(target.map.value(0.5), 0);
      expect(target.map.value(1), 12);
      expect(AutoTarget.resolve(pluginTarget('fx:500', 8), withFx), isNull, reason: 'never automated');
    });
  });
}
