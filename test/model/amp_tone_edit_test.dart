import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/amp_tone.dart';
import 'package:edner_records_6/model/amp_tone_edit.dart';
import 'package:edner_records_6/model/project.dart';

int k(EffectSlot fx, String key) => fx.spec.params.indexWhere((x) => x.key == key);

void main() {
  (Project, int) withAmp({int slot = 0}) {
    final base = Project.initial();
    final amp = EffectSlot.create(base.nextId, FxKind.kiln);
    return (
      base.copyWith(mixer: base.mixer.update(1, (x) => x.withSlot(slot, amp)), nextId: base.nextId + 1),
      amp.id,
    );
  }

  test('words set the amp and a new EQ right after it', () {
    final (p, id) = withAmp();
    final (q, r) = withAmpTone(p, id, ampToneFromWords('tight metal'));
    expect(r, AmpToneResult.done);
    final amp = q.mixer.effect(id)!;
    expect(amp.v(KilnP.drive), greaterThan(0.85));
    expect(amp.v(KilnP.mid), lessThan(0));
    final eq = q.mixer[1].slot(1)!;
    expect(eq.kind, FxKind.contour);
    expect(eq.on(k(eq, 'b2On')), isTrue);
    expect(eq.v(k(eq, 'b2Gain')), lessThan(0));
    expect(q.nextId, p.nextId + 1);
    // Again: the same EQ is used, and words replace its gains.
    final (q2, _) = withAmpTone(q, id, ampToneFromWords('tight metal'));
    expect(q2.mixer[1].slots.where((s) => s?.kind == FxKind.contour), hasLength(1));
    expect(q2.mixer[1].slot(1)!.v(k(eq, 'b2Gain')), eq.v(k(eq, 'b2Gain')));
  });

  test('a match adds to what the EQ has', () {
    final (p, id) = withAmp();
    final (q, _) = withAmpTone(p, id, const AmpTone(eq: {7: 3}));
    final (q2, _) = withAmpTone(q, id, const AmpTone(eq: {7: 2}), addEq: true);
    expect(q2.mixer[1].slot(1)!.v(k(q2.mixer[1].slot(1)!, 'b7Gain')), 5);
  });

  test('without a free slot after the amp only the amp is set', () {
    final (p, id) = withAmp(slot: fxSlotCount - 1);
    final (q, r) = withAmpTone(p, id, ampToneFromWords('bright crunch'));
    expect(r, AmpToneResult.noRoomForEq);
    expect(q.mixer.effect(id)!.v(KilnP.drive), closeTo(0.4, 1e-9));
    expect(withAmpTone(p, id, const AmpTone()).$2, AmpToneResult.nothing);
  });

  test('the model file is kept in JSON and through a reset copy', () {
    final fx = EffectSlot.create(9, FxKind.kiln).withFile('C:/amps/a.nam');
    final back = EffectSlot.fromJson(fx.toJson())!;
    expect(back.file, 'C:/amps/a.nam');
    expect(back, fx);
    expect(fx.withFile(null).file, isNull);
    expect(fx.copyWith(enabled: false).file, 'C:/amps/a.nam');
    expect(EffectSlot.fromJson(EffectSlot.create(9, FxKind.kiln).toJson())!.file, isNull);
  });
}
