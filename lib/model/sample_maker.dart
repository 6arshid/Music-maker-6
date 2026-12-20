import 'dart:math' as math;

import 'music_theory.dart';
import 'part_maker.dart';
import 'preset_library.dart';
import 'project.dart';

/// The sound a sample is made with.
sealed class SampleSound {
  const SampleSound();
  String get name;
}

/// One of the engine's drum sounds.
class DrumSound extends SampleSound {
  const DrumSound(this.lane);
  final String lane;
  @override
  String get name => lane;
}

/// A factory synth patch.
class SynthSound extends SampleSound {
  const SynthSound(this.preset, {required this.orbit, required this.category});
  final SynthPreset preset;
  final bool orbit;
  final PresetCategory category;
  @override
  String get name => preset.name;

  Instrument get instrument =>
      orbit ? Instrument.orbit(preset.values, preset.name) : Instrument.trio(preset.values, preset.name);
}

/// What a short description of a sample asks for.
class SampleIdea {
  const SampleIdea({required this.sound, required this.oneShot, required this.bars, this.style, this.energy = 0.5});
  final SampleSound sound;
  final bool oneShot;
  final int bars;

  /// How a loop plays (null for one-shots).
  final PartStyle? style;
  final double energy;
}

const _drumWords = <String, List<String>>{
  'kick': ['kick', 'کیک', 'bass drum', 'بیس درام'],
  'snare': ['snare', 'اسنیر', 'اسنر'],
  'clap': ['clap', 'کلپ', 'دست'],
  'rim': ['rim', 'ریم'],
  'hat_open': ['open hat', 'open hi-hat', 'هت باز', 'های‌هت باز'],
  'hat_closed': ['hat', 'hihat', 'hi-hat', 'هت', 'های‌هت', 'های هت'],
  'shaker': ['shaker', 'شیکر', 'شیکِر'],
  'tom_low': ['tom', 'تام'],
  'cowbell': ['cowbell', 'کاوبل'],
  'crash': ['crash', 'cymbal', 'کرش', 'سنج'],
};

const _categoryWords = <PresetCategory, List<String>>{
  PresetCategory.bass: ['bass', 'بیس', 'باس', '808', 'sub', 'ساب'],
  PresetCategory.lead: ['lead', 'لید', 'solo', 'سولو'],
  PresetCategory.pad: ['pad', 'پد', 'atmosphere', 'فضا', 'texture', 'بافت'],
  PresetCategory.keys: ['keys', 'piano', 'پیانو', 'کلاویه', 'rhodes', 'electric piano', 'پیانو الکتریک'],
  PresetCategory.pluck: ['pluck', 'زخمه', 'harp', 'چنگ', 'kalimba', 'کالیمبا'],
  PresetCategory.brass: ['brass', 'horn', 'برنجی', 'ترومپت', 'trumpet', 'هورن'],
  PresetCategory.strings: ['string', 'violin', 'زهی', 'ویولن', 'کمانچه', 'orchestra', 'ارکستر'],
  PresetCategory.bells: ['bell', 'زنگ', 'chime', 'glock', 'music box', 'جعبه موسیقی'],
  PresetCategory.organ: ['organ', 'ارگ'],
  PresetCategory.arp: ['arp', 'آرپ'],
  PresetCategory.percussion: ['perc', 'کوبه', 'metal hit', 'فلزی'],
  PresetCategory.fx: ['fx', 'riser', 'rise', 'sweep', 'wind', 'laser', 'افکت', 'باد', 'لیزر', 'سوییپ'],
};

const _loopWords = [
  'loop',
  'لوپ',
  'حلقه',
  'groove',
  'گروو',
  'pattern',
  'الگو',
  'beat',
  'بیت',
  'riff',
  'ریف',
  'line',
  'خط',
];
const _oneShotWords = ['one shot', 'one-shot', 'oneshot', 'hit', 'تک', 'ضربه', 'stab', 'single', 'یک ضرب', 'تک‌ضرب'];

String _norm(String s) => ' ${s.toLowerCase().replaceAll('‌', ' ').replaceAll('-', ' ')} ';

/// Reads [text] (English or Persian). [oneShot] and [bars] win when given.
SampleIdea parseSampleIdea(String text, {bool? oneShot, int? bars, int seed = 0}) {
  final t = _norm(text);
  bool has(String w) => t.contains(_norm(w).trim());
  final prompt = PartPrompt.parse(text);

  // A drum sound named outright.
  String? drum;
  for (final e in _drumWords.entries) {
    if (e.value.any(has)) {
      drum = e.key;
      break;
    }
  }
  final wantsLoop = _loopWords.any(has) || prompt.bars != null;
  final wantsOne = _oneShotWords.any(has);
  final one = oneShot ?? (wantsOne || (!wantsLoop && drum != null));
  final n = (bars ?? prompt.bars ?? (one ? 1 : 2)).clamp(1, 8);

  if (drum != null && one) return SampleIdea(sound: DrumSound(drum), oneShot: true, bars: 1);
  if (prompt.role == PartRole.drums || (drum != null && !one)) {
    final style = prompt.style?.role == PartRole.drums ? prompt.style! : stylesOf(PartRole.drums)[seed % 4];
    return SampleIdea(sound: const DrumSound(''), oneShot: false, bars: n, style: style, energy: prompt.energy ?? 0.5);
  }

  // A synth patch: by name first, then by family and descriptive words.
  final words = t.split(RegExp(r'\s+')).where((w) => w.length > 2).toSet();
  LibraryPreset? best;
  var bestScore = 0.0;
  var bestOrbit = false;
  PresetCategory? family;
  for (final e in _categoryWords.entries) {
    if (e.value.any(has)) {
      family = e.key;
      break;
    }
  }
  family ??= switch (prompt.role) {
    PartRole.bass => PresetCategory.bass,
    PartRole.chords => PresetCategory.keys,
    PartRole.melody => PresetCategory.lead,
    PartRole.pad => PresetCategory.pad,
    _ => null,
  };
  for (final (lib, orbit) in [(trioLibrary, false), (orbitLibrary, true)]) {
    for (final p in lib) {
      final name = _norm(p.name);
      var score = 0.0;
      if (t.contains(name)) score += 10;
      for (final w in name.trim().split(' ')) {
        if (words.contains(w)) score += 1.5;
      }
      if (family != null && p.category == family) score += 3;
      // A stable but seed-dependent tie-break.
      score += ((p.name.hashCode ^ seed) & 0xff) / 2560;
      if (score > bestScore) {
        bestScore = score;
        best = p;
        bestOrbit = orbit;
      }
    }
  }
  best ??= trioLibrary.firstWhere((p) => p.category == PresetCategory.pluck);
  final role = switch (best.category) {
    PresetCategory.bass => PartRole.bass,
    PresetCategory.pad || PresetCategory.strings || PresetCategory.organ => PartRole.pad,
    PresetCategory.keys || PresetCategory.brass || PresetCategory.arp => PartRole.chords,
    _ => PartRole.melody,
  };
  final style = prompt.style?.role == role ? prompt.style! : stylesOf(role)[seed % stylesOf(role).length];
  return SampleIdea(
    sound: SynthSound(best.preset, orbit: bestOrbit, category: best.category),
    oneShot: one,
    bars: n,
    style: one ? null : style,
    energy: prompt.energy ?? 0.5,
  );
}

/// The notes of a one-shot of [sound] in [key]: one hit, one note or one
/// chord, lasting about a beat (sustained families a bar).
List<Note> oneShotNotes(SampleSound sound, MusicKey key, {required int barTicks}) {
  switch (sound) {
    case DrumSound():
      return const [Note(start: 0, length: stepTicks, key: defaultStepKey, velocity: 0.9)];
    case SynthSound(:final category):
      final chordy = switch (category) {
        PresetCategory.pad ||
        PresetCategory.strings ||
        PresetCategory.organ ||
        PresetCategory.keys ||
        PresetCategory.brass => true,
        _ => false,
      };
      final long = chordy || category == PresetCategory.fx || category == PresetCategory.bells;
      final len = long ? barTicks : ppq;
      final low = category == PresetCategory.bass ? 36 : 60;
      final root = keyAtOrAbove(key.tonic, low);
      if (!chordy) return [Note(start: 0, length: len, key: root, velocity: 0.85)];
      final third = key.minor ? 3 : 4;
      return [
        for (final i in [0, third, 7]) Note(start: 0, length: len, key: root + i, velocity: 0.8),
      ];
  }
}

/// A file name for a sample: the sound, the key, the tempo for loops.
String sampleFileName(SampleIdea idea, MusicKey key, double bpm) {
  final sound = switch (idea.sound) {
    DrumSound(:final lane) when lane.isNotEmpty => lane,
    DrumSound() => 'drums ${idea.style?.name ?? ''}'.trim(),
    SynthSound(:final name) => name,
  };
  final keyed = idea.sound is SynthSound ? ' ${musicKeyName(key)}' : '';
  final tempo = idea.oneShot ? '' : ' ${bpm.round()} bpm ${idea.bars} bar${idea.bars == 1 ? '' : 's'}';
  final base = '$sound$keyed$tempo'.replaceAll(RegExp(r'[\\/:*?"<>|#]'), ' ').trim();
  return base.substring(0, math.min(base.length, 80));
}
