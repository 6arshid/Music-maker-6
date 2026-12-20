import 'automix.dart' show fxSlot;
import 'project.dart';

/// How a master sounds.
class MasterStyle {
  const MasterStyle(this.id, this.name, {this.low = 0, this.high = 0, this.width = 1, this.glue = 1, this.release = 120});
  final String id;
  final String name;

  /// Low / high shelf, dB.
  final double low;
  final double high;
  final double width;

  /// Bus compression amount.
  final double glue;

  /// Limiter release, ms.
  final double release;
}

const List<MasterStyle> masterStyles = [
  MasterStyle('balanced', 'Balanced'),
  MasterStyle('warm', 'Warm', low: 1.5, high: -1.5, glue: 1.2, release: 200),
  MasterStyle('bright', 'Bright', low: -0.5, high: 2, width: 1.1),
  MasterStyle('punchy', 'Punchy', low: 1, high: 0.5, glue: 1.5, release: 60),
  MasterStyle('wide', 'Wide', high: 1, width: 1.3),
  MasterStyle('gentle', 'Gentle', glue: 0.5, release: 300),
];

/// A loudness target: integrated LUFS and the highest true peak.
class MasterTarget {
  const MasterTarget(this.id, this.lufs, this.ceiling);
  final String id;
  final double lufs;
  final double ceiling;
}

const List<MasterTarget> masterTargets = [
  MasterTarget('streaming', -14, -1),
  MasterTarget('loud', -10, -1),
  MasterTarget('club', -8, -0.3),
  MasterTarget('podcast', -16, -1),
  MasterTarget('dynamic', -18, -1),
];

const _chain = ['Contour', 'Press', 'Span', 'Ceiling'];

/// Slots of the master the mastering chain uses: where an earlier
/// mastering left it, else four free slots in a row from the end; null when
/// there is no room.
int? chainSlot(MixerInsert master) {
  bool ours(int s) => List.generate(4, (i) => master.slot(s + i)?.spec.name).join(',') == _chain.join(',');
  bool free(int s) => List.generate(4, (i) => master.slot(s + i)).every((x) => x == null);
  for (var s = fxSlotCount - 4; s >= 0; s--) {
    if (ours(s)) return s;
  }
  for (var s = fxSlotCount - 4; s >= 0; s--) {
    if (free(s)) return s;
  }
  return null;
}

/// [p] with the mastering chain on its master at [slot]: tone, glue
/// compression, width, and a limiter driven by [gainDb] (negative gain
/// turns the tone stage down instead).
Project withMasterChain(Project p, MasterStyle style, MasterTarget target, {required int slot, required double gainDb}) {
  final master = p.mixer[masterInsert];
  var next = p.nextId;
  int id(int i) => master.slot(slot + i)?.id ?? next++;
  final up = gainDb.clamp(0.0, 24.0);
  final down = gainDb.clamp(-24.0, 0.0);
  final fx = [
    fxSlot(id(0), 'Contour', {
      'b1On': 1,
      'b1Type': 3,
      'b1Freq': 25,
      'b1Slope': 2,
      'b2On': style.low != 0 ? 1 : 0,
      'b2Type': 1,
      'b2Freq': 110,
      'b2Gain': style.low,
      'b7On': style.high != 0 ? 1 : 0,
      'b7Type': 2,
      'b7Freq': 9000,
      'b7Gain': style.high,
      'output': down,
    }),
    fxSlot(id(1), 'Press', {
      'threshold': -10 - 6 * style.glue,
      'ratio': 1.5 + 0.5 * style.glue,
      'attack': 30,
      'release': 150,
      'knee': 8,
      'makeup': 1.5 * style.glue,
    }),
    fxSlot(id(2), 'Span', {'width': style.width, 'monoBass': 120}),
    fxSlot(id(3), 'Ceiling', {'gain': up, 'ceiling': target.ceiling, 'release': style.release}),
  ];
  var m = master;
  for (final (i, x) in fx.indexed) {
    m = m.withSlot(slot + i, x);
  }
  return p.copyWith(mixer: p.mixer.update(masterInsert, (_) => m), nextId: next);
}

/// The gain the limiter needs: from [current] measured with [gainDb] to
/// [target] (limiting gives back less than it is driven, so the step is a
/// little larger going up).
double nextGain(double gainDb, double current, double target) {
  final step = target - current;
  return (gainDb + (step > 0 ? step * 1.15 : step)).clamp(-24.0, 24.0);
}
