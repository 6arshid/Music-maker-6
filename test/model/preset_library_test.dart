import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/instrument.dart';
import 'package:edner_records_6/model/preset_library.dart';

void main() {
  test('the factory library holds more than 200 distinct, valid patches', () {
    final all = [...trioLibrary, ...orbitLibrary];
    expect(all.length, greaterThan(200));
    for (final (lib, specs) in [(trioLibrary, trioSpecs), (orbitLibrary, orbitSpecs)]) {
      final names = lib.map((p) => p.name).toSet();
      expect(names.length, lib.length, reason: 'names are unique');
      final sounds = lib
          .map((p) => p.values.entries.map((e) => '${e.key}=${e.value}').toList()..sort())
          .map((x) => x.join(','));
      expect(sounds.toSet().length, lib.length, reason: 'every patch sounds different');
      for (final p in lib) {
        for (final e in p.values.entries) {
          final spec = specs[e.key];
          expect(spec, isNotNull, reason: '${p.name}: ${e.key}');
          expect(e.value, inInclusiveRange(spec!.min, spec.max), reason: '${p.name}: ${e.key}');
          expect(e.value.isFinite, isTrue);
        }
      }
    }
  });

  test('classic patches keep their names and every family has patches', () {
    expect(
      findLibraryPreset('sub bass', orbit: false)?.values,
      trioPresets.firstWhere((p) => p.name == 'Sub Bass').values,
    );
    expect(findLibraryPreset('Bell', orbit: true), isNotNull);
    final cats = {...byCategory(trioLibrary).keys, ...byCategory(orbitLibrary).keys};
    expect(cats, containsAll(PresetCategory.values));
  });
}
