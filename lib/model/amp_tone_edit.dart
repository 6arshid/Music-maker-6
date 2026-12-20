import 'amp_tone.dart';
import 'project.dart';

/// What [withAmpTone] did.
enum AmpToneResult {
  /// The amp and the EQ after it were set.
  done,

  /// The amp was set; the EQ part had no free slot on the insert.
  noRoomForEq,

  /// Nothing to set.
  nothing,
}

/// Sets amp modeler [effectId] to [tone]. The EQ moves go to the first
/// Contour after the amp on its insert, or to a new one in the next free
/// slot after it. Bands that are moved are switched on. With [addEq] the
/// moves are added to the gains the EQ has (a match of what is heard after
/// it); otherwise they replace them.
(Project, AmpToneResult) withAmpTone(Project p, int effectId, AmpTone tone, {bool addEq = false}) {
  final at = p.mixer.locate(effectId);
  final amp = p.mixer.effect(effectId);
  if (at == null || amp == null || tone.isEmpty) return (p, AmpToneResult.nothing);
  final (insert, slot) = at;
  final keys = [for (final x in amp.spec.params) x.key];
  final next = amp.withParams({
    for (final e in tone.kiln.entries)
      if (keys.contains(e.key)) keys.indexOf(e.key): e.value,
  });
  var q = p.copyWith(mixer: p.mixer.update(insert, (x) => x.withSlot(slot, next)));
  if (tone.eq.isEmpty) return (q, AmpToneResult.done);

  final strip = q.mixer[insert];
  var eqSlot = -1;
  for (var s = slot + 1; s < fxSlotCount; s++) {
    if (strip.slot(s)?.kind == FxKind.contour) {
      eqSlot = s;
      break;
    }
  }
  var eq = eqSlot >= 0 ? strip.slot(eqSlot)! : null;
  if (eq == null) {
    for (var s = slot + 1; s < fxSlotCount; s++) {
      if (strip.slot(s) == null) {
        eqSlot = s;
        break;
      }
    }
    if (eqSlot < 0) return (q, AmpToneResult.noRoomForEq);
    eq = EffectSlot.create(q.nextId, FxKind.contour);
    q = q.copyWith(nextId: q.nextId + 1);
  }
  final eqKeys = [for (final x in eq.spec.params) x.key];
  final had = eq;
  eq = eq.withParams({
    for (final e in tone.eq.entries) ...{
      eqKeys.indexOf('b${e.key}On'): 1,
      eqKeys.indexOf('b${e.key}Gain'):
          e.value + (addEq && had.on(eqKeys.indexOf('b${e.key}On')) ? had.v(eqKeys.indexOf('b${e.key}Gain')) : 0),
    },
  });
  final placed = eq;
  q = q.copyWith(mixer: q.mixer.update(insert, (x) => x.withSlot(eqSlot, placed)));
  return (q, AmpToneResult.done);
}
