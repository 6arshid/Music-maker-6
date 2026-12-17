import '../../model/instrument.dart';
import 'draft.dart';

/// What of ours comes closest to the instruments, effects and sounds that
/// only exist inside another program. They are told by words in their
/// names.

/// The effect of ours for one named [name]; null when none is like it.
/// Analyzers, controllers and the like do nothing to the sound.
String? nearestEffect(String name) {
  final n = _words(name);
  if (_unlike.any(n.contains)) return null;
  for (final (words, effect) in _effects) {
    if (words.any(n.contains)) return effect;
  }
  return null;
}

/// Whether an effect only shows, measures or controls something: leaving
/// it out changes nothing by itself.
bool isSilentEffect(String name) {
  final n = _words(name);
  return const [
    'analy', 'spectrum', ' tuner', ' meter', 'scope', 'notebook', 'note book', ' html', 'wave candy', ' x y ', //
    'controller', ' surface', ' clock', 'edison', 'midi',
  ].any(n.contains);
}

/// Names that would be taken for something else.
const _unlike = ['phase invert', 'pitch', 'frequency shift', 'vocod', 'sampler'];

const _effects = <(List<String>, String)>[
  (['sidechain compressor', 'ducker', 'pumper'], 'Tide'),
  (['de ess', 'deess'], 'Tame'),
  (['multiband', 'maximus', ' glue', 'compress', 'comp ', 'leveler', 'leveller'], 'Press'),
  (['limit', 'maximiz', 'maximis', 'clipper', 'soft clip'], 'Ceiling'),
  ([' gate', 'expander'], 'Sluice'),
  (['verb', ' plate', ' room', ' hall', 'convol', 'space', ' hybrid'], 'Nave'),
  (['delay', ' echo'], 'Relay'),
  (['flang'], 'Jet'),
  (['phas'], 'Swirl'),
  (['chorus', 'ensemble', 'vibrato', 'dimension'], 'Tandem'),
  (['crush', 'redux', 'lo fi', 'lofi', 'decimat', 'squeeze'], 'Mosaic'),
  (
    [
      ' dist', 'distort', 'drive', 'satur', 'waveshap', ' amp', ' tube', 'valve', 'fuzz', ' roar', 'pedal', //
      'foldback', ' blood', 'hardcore', 'cabinet', 'drum buss', 'exciter', 'bass boost', 'bassboost', 'erosion',
    ],
    'Ember',
  ),
  (['stereo', 'widen', ' width', 'utility', ' haas', ' balance', 'spreader'], 'Span'),
  (['filter', ' wah', 'philter', ' moog', 'lowpass', 'low pass', 'highpass', 'high pass', ' fast lp'], 'Sweep'),
  ([' eq', 'equal'], 'Contour'),
];

/// Instruments of ours: a synthesizer with a factory patch, or a drum
/// sound. [hint] says what it plays (the name of a preset) and counts
/// before [name].
({Instrument? instrument, String? sound, String product}) nearestInstrument(String name, {String hint = ''}) {
  for (final text in [hint, name]) {
    final n = _words(text);
    for (final (words, patch) in _instruments) {
      if (words.any(n.contains)) return _patch(patch);
    }
  }
  return _patch('Saw Lead');
}

({Instrument? instrument, String? sound, String product}) _patch(String name) {
  if (name.startsWith('builtin:')) return (instrument: null, sound: name, product: name.substring(8));
  for (final p in trioPresets) {
    if (p.name == name) return (instrument: Instrument.trio(p.values, p.name), sound: null, product: 'Trio · $name');
  }
  final p = orbitPresets.firstWhere((p) => p.name == name);
  return (instrument: Instrument.orbit(p.values, p.name), sound: null, product: 'Orbit · $name');
}

const _instruments = <(List<String>, String)>[
  (['kick'], 'builtin:kick'),
  (['snare'], 'builtin:snare'),
  (['303', 'bassline', 'transistor', ' lb ', ' acid'], 'Acid Line'),
  (['electric', ' tines', 'rhodes', ' keys', 'piano'], 'Electric Piano'),
  ([' organ', 'drawbar'], 'Drawbar Organ'),
  ([' bell', 'mallet', 'collision', ' stk'], 'Bell'),
  (['pluck', 'string', 'guitar', 'tension', 'slayer', ' vibed', ' harp '], 'Pluck'),
  (['bass', ' sub '], 'Sub Bass'),
  ([' dx', ' fm', 'operator', 'sytrus', 'opulenz', 'toxic'], 'FM Bass'),
  (['brass', ' horn'], 'Brass'),
  ([' pad', ' zyn', 'harmor', 'harmless', 'wavetable', ' meld', 'choir', ' ogun'], 'Soft Pad'),
  ([' sid ', ' nes ', 'gameboy', 'freeboy', ' papu', ' chip', 'analog', ' drift'], 'Square Lead'),
  (['3x osc', '3xosc', 'triple', 'mini synth', 'minisynth', ' gms', 'poizone', 'sawer', 'morphine'], 'Wide Stack'),
];

/// The engine's own sound for a sample that came with another program and
/// is not on this computer; null when its name says nothing.
String? nearestSound(String file) {
  final n = _words(file.split(RegExp(r'[\\/]')).last);
  for (final (words, sound) in _sounds) {
    if (words.any(n.contains)) return 'builtin:$sound';
  }
  return null;
}

const _sounds = <(List<String>, String)>[
  (['openhat', 'open hat', ' ohat', ' o hat', 'hat open', ' hho', ' oh ', ' hat o ', 'open hh'], 'hat_open'),
  ([' hat', 'hihat', ' hh', ' ch ', ' chat '], 'hat_closed'),
  ([' rim', ' stick', ' clav'], 'rim'),
  (['snare', ' snr', ' sd '], 'snare'),
  (['clap', ' snap'], 'clap'),
  (['kick', 'bassdrum', 'bass drum', ' bd ', ' kik'], 'kick'),
  (['crash', 'cymbal', ' ride', 'splash'], 'crash'),
  (['cowbell'], 'cowbell'),
  (['shaker', 'tamb', 'maraca', 'cabasa'], 'shaker'),
  (['tom low', 'low tom', 'floor tom'], 'tom_low'),
  (['tom hi', 'high tom', 'hi tom'], 'tom_high'),
  ([' tom', 'conga', 'bongo'], 'tom_mid'),
];

/// Lower case, with everything but letters and digits as single spaces,
/// `TwoWords` apart, and a space at both ends: short words can be looked
/// for whole.
String _words(String s) {
  final apart = s.replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').toLowerCase();
  final words = ' ${apart.replaceAll(RegExp('[^a-z0-9]+'), ' ').trim()} ';
  return words.replaceAllMapped(RegExp('([a-z])([0-9]+) '), (m) => '${m[1]} ${m[2]} ');
}

/// Ours in place of theirs, with a remark for each.
extension Substitutes on DraftSong {
  /// The effect of ours most like [name]; null when there is none, or when
  /// it did nothing to the sound. [send]: it is heard next to the dry
  /// sound, so it has to be all wet.
  DraftEffect? effectLike(String name, {Map<String, double> values = const {}, bool send = false}) {
    final kind = nearestEffect(name);
    if (kind == null) {
      if (!isSilentEffect(name)) note(RemarkKind.dropped, name);
      return null;
    }
    note(RemarkKind.replaced, name, kind);
    return effect(kind, values: values, send: send);
  }

  /// [kind] of ours; what [values] do not say is set with care, because it
  /// is not how the other one was set.
  DraftEffect effect(String kind, {Map<String, double> values = const {}, bool send = false}) => DraftEffect(kind, {
    ...switch (kind) {
      'Nave' || 'Relay' => {'mix': send ? 1 : 0.3},
      'Press' => const {'ratio': 2},
      'Ember' => const {'drive': 6},
      'Sluice' => const {'threshold': -60},
      _ => const {},
    },
    ...values,
  });

  /// Gives [channel], whose notes went nowhere (or to a device outside), an
  /// instrument that waits: it is off, so that the song sounds as it did.
  void silent(DraftChannel channel) {
    channel
      ..instrument = channel.name.toLowerCase().contains('drum')
          ? Instrument.kit()
          : nearestInstrument(channel.name).instrument ?? Instrument.trio()
      ..params = channel.params.copyWith(mute: true);
    note(RemarkKind.silent, channel.name);
  }

  /// Gives [channel] the instrument of ours most like [name]; see
  /// [nearestInstrument] for [hint].
  void instrumentLike(DraftChannel channel, String name, {String hint = ''}) {
    final near = nearestInstrument(name, hint: hint);
    channel
      ..instrument = near.instrument ?? channel.instrument
      ..sampleId = near.sound ?? channel.sampleId
      // Our patches are made to be played alone.
      ..gain *= near.instrument == null ? 1 : 0.5;
    note(RemarkKind.replaced, name, near.product);
  }
}
