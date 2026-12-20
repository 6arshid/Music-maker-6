import 'dart:math' as math;

import 'music_theory.dart';
import 'project.dart';

/// What a generated part plays.
enum PartRole { drums, bass, chords, melody, pad }

/// A way of playing a part. Rhythm strings have one character per sixteenth
/// and repeat over the bar.
class PartStyle {
  const PartStyle(
    this.id,
    this.role,
    this.name, {
    this.tags = const [],
    this.tempo = (60, 200),
    this.sound = '',
    this.swing = 0,
    this.lanes = const {},
    this.rhythm = const [],
    this.leap = 0.25,
    this.octave = 0,
  });

  final String id;
  final PartRole role;

  /// Display name (our own words, the same in every language).
  final String name;

  /// Words a prompt can use for it (English and Persian).
  final List<String> tags;

  /// Tempo range it suits.
  final (int, int) tempo;

  /// Factory sound: a Trio/Orbit library preset (`trio:Name`), or for drums
  /// nothing (the lanes name the drum sounds).
  final String sound;
  final double swing;

  /// Drums: sound → rhythm.
  final Map<String, String> lanes;

  /// Bass, chords, pad, melody: rhythm bars (one is picked per bar).
  final List<String> rhythm;

  /// Melody: chance of a leap instead of a step.
  final double leap;

  /// Octave shift from the role's register.
  final int octave;

  bool suits(double bpm) => bpm >= tempo.$1 && bpm <= tempo.$2;
}

// Drum rhythm characters: X accent, x hit, o soft, g ghost (busy parts
// only), ? sometimes (more with energy), . rest.
// Bass characters: R root, O octave up, F fifth, T third, 7 seventh,
// A approach to the next chord, S scale step up, - hold, . rest; lower case
// is played short. Chord characters: X chord, x short chord, 0-3 one chord
// tone (arpeggio), - hold, . rest. Melody: x note, - hold, . rest.

const List<PartStyle> partStyles = [
  // ---- drums ----
  PartStyle(
    'drums.house',
    PartRole.drums,
    'Four on the floor',
    tags: ['house', 'هاوس', 'dance', 'رقص', 'club', 'کلاب', 'edm'],
    tempo: (115, 130),
    lanes: {
      'kick': 'X...x...x...x...',
      'clap': '....x.......x...',
      'hat_open': '..x...x...x...x.',
      'hat_closed': '?.o.?.o.?.o.?.o.',
    },
  ),
  PartStyle(
    'drums.techno',
    PartRole.drums,
    'Driving',
    tags: ['techno', 'تکنو', 'industrial', 'driving'],
    tempo: (124, 145),
    lanes: {
      'kick_punch': 'X...x...x...x...',
      'hat_closed': 'o.x.o.x.o.x.o.x.',
      'rim': '...?..?....?..?.',
      'clap': '....?.......x...',
    },
  ),
  PartStyle(
    'drums.boombap',
    PartRole.drums,
    'Boom bap',
    tags: ['hiphop', 'hip hop', 'هیپ‌هاپ', 'هیپ هاپ', 'rap', 'رپ', 'boom bap', 'old school'],
    tempo: (80, 100),
    swing: 0.3,
    lanes: {
      'kick': 'x......x..x..?..',
      'snare': '....X.......X...',
      'hat_closed': 'x.o.x.o.x.o.x.o.',
      'rim': '.......g.....g..',
    },
  ),
  PartStyle(
    'drums.trap',
    PartRole.drums,
    'Half-time rolls',
    tags: ['trap', 'ترپ', 'drill', 'دریل', '808'],
    tempo: (130, 160),
    lanes: {
      'kick': 'x......x..x.....',
      'clap': '........X.......',
      'hat_closed': 'xoxoxoxoxoxoxoxo',
      'hat_open': '..............?.',
    },
  ),
  PartStyle(
    'drums.rock',
    PartRole.drums,
    'Backbeat rock',
    tags: ['rock', 'راک', 'band', 'گروه', 'punk', 'پانک'],
    tempo: (95, 170),
    lanes: {'kick': 'x.......x.x..?..', 'snare': '....X.......X...', 'hat_closed': 'x.o.x.o.x.o.x.o.'},
  ),
  PartStyle(
    'drums.funk',
    PartRole.drums,
    'Ghost notes',
    tags: ['funk', 'فانک', 'groove', 'گروو', 'soul', 'سول'],
    tempo: (90, 120),
    swing: 0.12,
    lanes: {'kick': 'x..x..x...x..x..', 'snare': '....X..g.g..X..g', 'hat_closed': 'xoxoxoxoxoxoxoxo'},
  ),
  PartStyle(
    'drums.dembow',
    PartRole.drums,
    'Latin pulse',
    tags: ['reggaeton', 'رگیتون', 'latin', 'لاتین', 'dembow'],
    tempo: (88, 105),
    lanes: {
      'kick': 'x...x...x...x...',
      'snare': '...x..x....x..x.',
      'hat_closed': 'o.x.o.x.o.x.o.x.',
      'shaker': '?o?o?o?o?o?o?o?o',
    },
  ),
  PartStyle(
    'drums.breaks',
    PartRole.drums,
    'Broken beat',
    tags: ['breakbeat', 'بریک', 'breaks', 'big beat'],
    tempo: (100, 140),
    lanes: {
      'kick': 'x.x.......xx....',
      'snare': '....X..g.x..X..g',
      'hat_closed': 'x.x.x.x.x.x.x.x.',
      'hat_open': '..........?.....',
    },
  ),
  PartStyle(
    'drums.dnb',
    PartRole.drums,
    'Fast breaks',
    tags: ['dnb', 'drum and bass', 'drum & bass', 'درام اند بیس', 'jungle', 'جنگل'],
    tempo: (160, 180),
    lanes: {
      'kick': 'x.........x.....',
      'snare': '....X..g....X...',
      'hat_closed': 'x.x.x.x.x.x.x.x.',
      'shaker': '?.?.?.?.?.?.?.?.',
    },
  ),
  PartStyle(
    'drums.halftime',
    PartRole.drums,
    'Laid back',
    tags: ['lofi', 'لوفای', 'chill', 'چیل', 'ballad', 'بالاد', 'slow', 'آرام'],
    tempo: (60, 95),
    swing: 0.35,
    lanes: {
      'kick': 'x.......?.x.....',
      'snare': '........X.......',
      'rim': '....o.......?...',
      'hat_closed': 'x.o.x.o.x.o.x.o.',
    },
  ),
  PartStyle(
    'drums.bossa',
    PartRole.drums,
    'Bossa',
    tags: ['bossa', 'بوسا', 'bossa nova', 'samba', 'سامبا', 'brazil', 'برزیل'],
    tempo: (110, 150),
    lanes: {'kick': 'x..xx..xx..xx..x', 'rim': 'x..x..x...x..x..', 'hat_closed': 'oooooooooooooooo'},
  ),
  PartStyle(
    'drums.afro',
    PartRole.drums,
    'Afro groove',
    tags: ['afro', 'آفرو', 'afrobeat', 'afrobeats', 'africa', 'آفریقا'],
    tempo: (95, 120),
    swing: 0.15,
    lanes: {
      'kick': 'x.....x...x.....',
      'rim': '..x..x...x..x...',
      'shaker': 'xoxoxoxoxoxoxoxo',
      'cowbell': 'x.x.xx.x.x.xx.x.',
      'snare': '............?...',
    },
  ),
  PartStyle(
    'drums.disco',
    PartRole.drums,
    'Disco',
    tags: ['disco', 'دیسکو', 'nu disco', 'funky house'],
    tempo: (110, 128),
    lanes: {
      'kick': 'x...x...x...x...',
      'snare': '....X.......X...',
      'hat_open': '..x...x...x...x.',
      'hat_closed': 'o.o.o.o.o.o.o.o.',
    },
  ),

  // ---- bass ----
  PartStyle(
    'bass.eighths',
    PartRole.bass,
    'Driving eighths',
    tags: ['rock', 'راک', 'punk', 'پانک', 'driving'],
    sound: 'trio:Saw Bass',
    rhythm: ['r.r.r.r.r.r.r.r.', 'r.r.r.r.r.r.r.ra'],
  ),
  PartStyle(
    'bass.pump',
    PartRole.bass,
    'Offbeat pump',
    tags: ['house', 'هاوس', 'trance', 'ترنس', 'dance', 'رقص', 'edm'],
    tempo: (115, 140),
    sound: 'trio:Round Bass',
    rhythm: ['..r...r...r...r.', '..r...r...r.o.r.'],
  ),
  PartStyle(
    'bass.octave',
    PartRole.bass,
    'Octave jump',
    tags: ['disco', 'دیسکو', 'nu disco', 'octave', 'اکتاو'],
    tempo: (105, 130),
    sound: 'trio:Pulse Bass',
    rhythm: ['r.o.r.o.r.o.r.o.', 'r.o.r.o.r.o.f.o.'],
  ),
  PartStyle(
    'bass.walking',
    PartRole.bass,
    'Walking',
    tags: ['jazz', 'جاز', 'swing', 'سوینگ', 'walking', 'blues', 'بلوز'],
    tempo: (80, 200),
    sound: 'orbit:Deep FM Bass',
    swing: 0.3,
  ),
  PartStyle(
    'bass.funk',
    PartRole.bass,
    'Syncopated funk',
    tags: ['funk', 'فانک', 'groove', 'گروو', 'slap', 'اسلپ'],
    tempo: (90, 125),
    sound: 'orbit:Slap FM',
    rhythm: ['r..r..o.r.f..r.a', 'r..o..r.r..f.o.a'],
  ),
  PartStyle(
    'bass.sub',
    PartRole.bass,
    'Long sub',
    tags: ['ambient', 'امبینت', 'cinematic', 'سینمایی', 'sub', 'ساب', 'ballad', 'بالاد'],
    sound: 'trio:Sub Bass',
    rhythm: ['R---------------', 'R-------R-------'],
  ),
  PartStyle(
    'bass.808',
    PartRole.bass,
    'Gliding 808',
    tags: ['trap', 'ترپ', 'drill', 'دریل', '808', 'hiphop', 'هیپ‌هاپ'],
    tempo: (60, 160),
    sound: 'trio:Sub Bass Glide',
    rhythm: ['R------R--R-----', 'R-----.R--O-----'],
  ),
  PartStyle(
    'bass.acid',
    PartRole.bass,
    'Squelchy sixteenths',
    tags: ['acid', 'اسید', 'techno', 'تکنو', 'squelch'],
    tempo: (118, 145),
    sound: 'trio:Acid Line',
    rhythm: ['rror.rfror.raror', 'r.orr.f.ro.r.sro'],
  ),
  PartStyle(
    'bass.reggae',
    PartRole.bass,
    'Dub one-drop',
    tags: ['reggae', 'رگی', 'dub', 'داب', 'ska', 'اسکا'],
    tempo: (60, 100),
    sound: 'trio:Round Bass Dark',
    rhythm: ['R---..f.R-..t...', 'R-..r.f...t.R...'],
  ),
  PartStyle(
    'bass.tumbao',
    PartRole.bass,
    'Latin tumbao',
    tags: ['latin', 'لاتین', 'salsa', 'سالسا', 'bossa', 'بوسا', 'samba', 'سامبا'],
    tempo: (90, 200),
    sound: 'orbit:Deep FM Bass',
    rhythm: ['...r..f-...r..f-', 'r..f..r...r..f..'],
  ),
  PartStyle(
    'bass.arp',
    PartRole.bass,
    'Arpeggio bass',
    tags: ['synthwave', 'سینث‌ویو', 'retro', 'رترو', '80s', 'arp'],
    tempo: (90, 140),
    sound: 'trio:Pulse Bass',
    rhythm: ['rtfortforftrotfr', 'rrorrorrfrrfrror'],
  ),
  PartStyle(
    'bass.pop',
    PartRole.bass,
    'Pop roots',
    tags: ['pop', 'پاپ', 'indie', 'ایندی', 'simple', 'ساده'],
    sound: 'trio:Round Bass',
    rhythm: ['R--.r.R-..r.R-.a', 'R---..r.R---r.ra'],
  ),

  // ---- chords ----
  PartStyle(
    'chords.block',
    PartRole.chords,
    'Held chords',
    tags: ['ballad', 'بالاد', 'ambient', 'امبینت', 'simple', 'ساده', 'slow', 'آرام'],
    sound: 'orbit:Tine Piano',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'chords.stabs',
    PartRole.chords,
    'Offbeat stabs',
    tags: ['house', 'هاوس', 'dance', 'رقص', 'garage', 'گراژ', 'stab'],
    tempo: (110, 135),
    sound: 'trio:Stab',
    rhythm: ['..x...x...x...x.', '..x...x...x..x..'],
  ),
  PartStyle(
    'chords.eighths',
    PartRole.chords,
    'Pumping eighths',
    tags: ['pop', 'پاپ', 'rock', 'راک', 'anthem', 'سرود'],
    sound: 'trio:Poly Keys',
    rhythm: ['x.x.x.x.x.x.x.x.'],
  ),
  PartStyle(
    'chords.broken',
    PartRole.chords,
    'Broken chords',
    tags: ['piano', 'پیانو', 'ballad', 'بالاد', 'classical', 'کلاسیک'],
    sound: 'orbit:Tine Piano Soft',
    rhythm: ['0.2.1.2.0.2.1.2.', '0.2.3.2.1.2.3.2.'],
  ),
  PartStyle(
    'chords.arpup',
    PartRole.chords,
    'Rising arpeggio',
    tags: ['arp', 'آرپ', 'arpeggio', 'آرپژ', 'trance', 'ترنس', 'synthwave'],
    tempo: (100, 150),
    sound: 'trio:Arp Saw',
    rhythm: ['0123012301230123'],
  ),
  PartStyle(
    'chords.arpupdown',
    PartRole.chords,
    'Up and down arpeggio',
    tags: ['arp', 'آرپ', 'arpeggio', 'آرپژ', 'retro', 'رترو', 'cinematic', 'سینمایی'],
    sound: 'trio:Arp Square',
    rhythm: ['0123210123210123', '0123232101232321'],
  ),
  PartStyle(
    'chords.ballad',
    PartRole.chords,
    'Ballad pulse',
    tags: ['ballad', 'بالاد', 'soul', 'سول', 'gospel', 'گاسپل', 'rnb', 'آر اند بی'],
    tempo: (55, 100),
    sound: 'orbit:Tine Piano',
    rhythm: ['X-------X---X---', 'X-----X-X---X---'],
  ),
  PartStyle(
    'chords.skank',
    PartRole.chords,
    'Offbeat skank',
    tags: ['reggae', 'رگی', 'ska', 'اسکا', 'dub', 'داب'],
    tempo: (60, 170),
    sound: 'orbit:Clav',
    rhythm: ['....x.......x...', '..x...x...x...x.'],
  ),
  PartStyle(
    'chords.bossa',
    PartRole.chords,
    'Bossa comping',
    tags: ['bossa', 'بوسا', 'jazz', 'جاز', 'latin', 'لاتین'],
    tempo: (100, 160),
    sound: 'orbit:Tine Piano Mellow',
    rhythm: ['x..x..x...x..x..', 'x..x...x..x..x..'],
  ),
  PartStyle(
    'chords.gospel',
    PartRole.chords,
    'Push chords',
    tags: ['gospel', 'گاسپل', 'soul', 'سول', 'funk', 'فانک', 'neo soul'],
    tempo: (70, 115),
    sound: 'orbit:Jazz Organ',
    rhythm: ['X--x--X-.X--x-x.', 'X-----x.X--x--x.'],
  ),
  PartStyle(
    'chords.strum',
    PartRole.chords,
    'Strummed',
    tags: ['acoustic', 'آکوستیک', 'folk', 'فولک', 'guitar', 'گیتار', 'strum', 'country'],
    sound: 'orbit:FM Harp',
    rhythm: ['X-.x-.x-X-.x-.x.', 'X-.X-.X-x.x.X-.x'],
  ),
  PartStyle(
    'chords.charleston',
    PartRole.chords,
    'Swing hits',
    tags: ['jazz', 'جاز', 'swing', 'سوینگ', 'charleston', 'big band'],
    tempo: (100, 220),
    sound: 'orbit:Tine Piano',
    swing: 0.3,
    rhythm: ['x..x............', 'x..x......x.....'],
  ),

  // ---- melody ----
  PartStyle(
    'melody.hook',
    PartRole.melody,
    'Catchy hook',
    tags: ['pop', 'پاپ', 'hook', 'هوک', 'catchy', 'ترجیع', 'chorus', 'کورس'],
    sound: 'trio:Bright Lead',
    rhythm: ['x.x.x---x.x-x---', 'x-x.x.x-..x.x---'],
    leap: 0.2,
  ),
  PartStyle(
    'melody.callresponse',
    PartRole.melody,
    'Call and response',
    tags: ['blues', 'بلوز', 'soul', 'سول', 'call', 'response', 'پرسش و پاسخ'],
    sound: 'trio:Mono Lead',
    rhythm: ['x.x.x.x-x---....', 'x-x.x---........'],
    leap: 0.3,
  ),
  PartStyle(
    'melody.pentatonic',
    PartRole.melody,
    'Pentatonic run',
    tags: ['pentatonic', 'پنتاتونیک', 'rock', 'راک', 'solo', 'سولو', 'asian', 'آسیایی'],
    sound: 'trio:Mono Lead Glide',
    rhythm: ['x.x.x.x.x.x.x---', 'xxx.x.x.x-x.x---'],
    leap: 0.15,
  ),
  PartStyle(
    'melody.long',
    PartRole.melody,
    'Long tones',
    tags: ['ambient', 'امبینت', 'cinematic', 'سینمایی', 'slow', 'آرام', 'ballad', 'بالاد'],
    sound: 'trio:Whistle',
    rhythm: ['x-------x-------', 'x-----------x---'],
    leap: 0.35,
  ),
  PartStyle(
    'melody.arplead',
    PartRole.melody,
    'Arpeggio lead',
    tags: ['trance', 'ترنس', 'edm', 'arp', 'آرپ', 'synthwave'],
    tempo: (110, 150),
    sound: 'trio:Arp Saw Wide',
    rhythm: ['xxxxxxxxxxxxxxxx', 'x.xxx.xxx.xxx.xx'],
    leap: 0.6,
  ),
  PartStyle(
    'melody.syncopated',
    PartRole.melody,
    'Syncopated',
    tags: ['funk', 'فانک', 'rnb', 'آر اند بی', 'afro', 'آفرو', 'groove', 'گروو'],
    sound: 'orbit:FM Lead',
    rhythm: ['..x..x..x.x...x.', '.x..x..x..x.x...'],
    leap: 0.25,
  ),
  PartStyle(
    'melody.stepwise',
    PartRole.melody,
    'Stepwise',
    tags: ['folk', 'فولک', 'simple', 'ساده', 'children', 'کودک', 'lullaby', 'لالایی'],
    sound: 'orbit:Kalimba',
    rhythm: ['x-x-x-x-x-x-x---', 'x-x-x---x-x-x---'],
    leap: 0.05,
  ),
  PartStyle(
    'melody.leaps',
    PartRole.melody,
    'Wide leaps',
    tags: ['jazz', 'جاز', 'modern', 'مدرن', 'angular', 'experimental', 'تجربی'],
    sound: 'orbit:Mallet Keys',
    rhythm: ['x--x--x-x--x----', 'x-x---x--x-x----'],
    leap: 0.7,
  ),
  PartStyle(
    'melody.triplet',
    PartRole.melody,
    'Triplet feel',
    tags: ['triplet', 'تریوله', 'trap', 'ترپ', 'shuffle', 'شافل', '6/8'],
    sound: 'orbit:Music Box',
    rhythm: ['t...t...t-------', 't...x.x.t...x---'],
    leap: 0.25,
  ),
  PartStyle(
    'melody.ostinato',
    PartRole.melody,
    'Ostinato',
    tags: ['ostinato', 'اوستیناتو', 'minimal', 'مینیمال', 'cinematic', 'سینمایی', 'loop'],
    sound: 'orbit:Glock',
    rhythm: ['x.x.xx.xx.x.xx.x'],
    leap: 0.3,
  ),
  PartStyle(
    'melody.riff',
    PartRole.melody,
    'Low riff',
    tags: ['riff', 'ریف', 'rock', 'راک', 'metal', 'متال', 'grunge'],
    sound: 'trio:Saw Lead',
    rhythm: ['x.x.x..x.x.x..x.', 'x.xx..x.x.xx..x.'],
    leap: 0.15,
    octave: -1,
  ),

  // ---- pad ----
  PartStyle(
    'pad.sustain',
    PartRole.pad,
    'Sustained',
    tags: ['pad', 'پد', 'warm', 'گرم', 'background', 'پس‌زمینه'],
    sound: 'trio:Warm Pad',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'pad.swell',
    PartRole.pad,
    'Slow swell',
    tags: ['cinematic', 'سینمایی', 'swell', 'epic', 'حماسی', 'strings', 'زهی'],
    sound: 'trio:String Ensemble Swell',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'pad.gate8',
    PartRole.pad,
    'Gated eighths',
    tags: ['trance', 'ترنس', 'gate', 'گیت', 'rhythmic', 'ریتمیک'],
    tempo: (110, 150),
    sound: 'trio:Warm Pad Bright',
    rhythm: ['x.x.x.x.x.x.x.x.'],
  ),
  PartStyle(
    'pad.gate16',
    PartRole.pad,
    'Chopped sixteenths',
    tags: ['chopped', 'چاپ', 'edm', 'stutter'],
    tempo: (110, 150),
    sound: 'trio:Choir Pad',
    rhythm: ['xxx.xx.xxx.xx.x.'],
  ),
  PartStyle(
    'pad.fifths',
    PartRole.pad,
    'Open fifths',
    tags: ['fifths', 'پنجم', 'power', 'medieval', 'epic', 'حماسی'],
    sound: 'trio:Dust Pad',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'pad.shimmer',
    PartRole.pad,
    'High shimmer',
    tags: ['shimmer', 'درخشان', 'bright', 'روشن', 'dreamy', 'رویایی'],
    sound: 'orbit:Crystal Pad',
    rhythm: ['X---------------'],
    octave: 1,
  ),
  PartStyle(
    'pad.drone',
    PartRole.pad,
    'Tonic drone',
    tags: ['drone', 'درون', 'ambient', 'امبینت', 'meditation', 'مدیتیشن', 'persian', 'ایرانی'],
    sound: 'trio:Dust Pad Dark',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'pad.pulse',
    PartRole.pad,
    'Quarter pulse',
    tags: ['pulse', 'ضربان', 'synthwave', 'retro', 'رترو'],
    sound: 'trio:Warm Pad Motion',
    rhythm: ['x---x---x---x---'],
  ),
  PartStyle(
    'pad.voicelead',
    PartRole.pad,
    'Smooth voices',
    tags: ['choir', 'کر', 'voices', 'صدا', 'smooth', 'نرم', 'gospel', 'گاسپل'],
    sound: 'trio:Choir Pad',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'pad.open',
    PartRole.pad,
    'Wide voicing',
    tags: ['wide', 'پهن', 'open', 'باز', 'lush', 'big', 'بزرگ'],
    sound: 'trio:Warm Pad Drift',
    rhythm: ['X---------------'],
  ),
  PartStyle(
    'pad.cluster',
    PartRole.pad,
    'Clustered',
    tags: ['cluster', 'خوشه', 'tense', 'تنش', 'dark', 'تاریک', 'horror', 'ترسناک'],
    sound: 'orbit:Crystal Pad Detuned',
    rhythm: ['X---------------'],
  ),
];

List<PartStyle> stylesOf(PartRole r) => [
  for (final s in partStyles)
    if (s.role == r) s,
];

PartStyle? styleById(String id) {
  for (final s in partStyles) {
    if (s.id == id) return s;
  }
  return null;
}

/// What to generate.
class PartRequest {
  const PartRequest({
    required this.style,
    required this.key,
    required this.start,
    required this.end,
    required this.barTicks,
    required this.chords,
    this.seed = 1,
    this.energy = 0.5,
    this.octave = 0,
  });

  final PartStyle style;
  final MusicKey key;
  final int start;
  final int end;
  final int barTicks;

  /// Chords in song ticks, covering [start]..[end].
  final List<ChordEvent> chords;
  final int seed;

  /// 0 calm … 1 busy.
  final double energy;

  /// Extra octave shift (register).
  final int octave;
}

/// Notes of a generated part, by lane (a drum sound for drums, '' for a
/// pitched part), in ticks from the start of the request.
class PartNotes {
  const PartNotes(this.lanes, this.lengthTicks);
  final Map<String, List<Note>> lanes;
  final int lengthTicks;

  int get count => lanes.values.fold(0, (n, l) => n + l.length);
}

class _Gen {
  _Gen(this.r) : rnd = math.Random(r.seed * 7919 + r.style.id.hashCode);

  final PartRequest r;
  final math.Random rnd;

  int get length => r.end - r.start;
  int get steps => (length / stepTicks).ceil();
  int get stepsPerBar => math.max(1, r.barTicks ~/ stepTicks);

  ChordEvent chordAt(int tick) {
    ChordEvent? best;
    for (final c in r.chords) {
      if (c.tick <= tick) best = c;
    }
    best ??= r.chords.isEmpty ? null : r.chords.first;
    if (best != null) return best;
    final (root, q) = diatonicChord(r.key, 0);
    return ChordEvent(id: 0, tick: r.start, length: length, root: root, quality: q);
  }

  ChordEvent? nextChordAfter(int tick) {
    for (final c in r.chords) {
      if (c.tick > tick) return c;
    }
    return null;
  }

  double vel(double base) => (base + (rnd.nextDouble() - 0.5) * 0.08).clamp(0.05, 1.0);

  /// Swing: every second sixteenth is pushed later.
  int at(int step) {
    final t = step * stepTicks;
    return step.isOdd && r.style.swing > 0 ? t + (r.style.swing * stepTicks * 0.66).round() : t;
  }

  String rhythmFor(int bar) {
    final list = r.style.rhythm;
    if (list.isEmpty) return 'X---------------';
    // Bars of a phrase: A A A B (the last bar of each four varies).
    return list.length == 1 || bar % 4 != 3 ? list[0] : list[1 + (bar ~/ 4) % (list.length - 1)];
  }

  /// Hold length from [i] in [rhythm] (counting '-' after it).
  int holdSteps(String rhythm, int i) {
    var n = 1;
    while (n < rhythm.length && rhythm[(i + n) % rhythm.length] == '-' && i + n < rhythm.length) {
      n++;
    }
    return n;
  }

  // ---- drums ----

  Map<String, List<Note>> drums() {
    final out = <String, List<Note>>{};
    final bars = (steps / stepsPerBar).ceil();
    for (final e in r.style.lanes.entries) {
      final notes = <Note>[];
      for (var s = 0; s < steps; s++) {
        final bar = s ~/ stepsPerBar, i = s % stepsPerBar;
        final ch = e.value[i % e.value.length];
        final fill = r.energy > 0.35 && bar % 4 == 3 && i >= stepsPerBar - 4 && bars > 1;
        if (fill && (e.key == 'snare' || e.key.startsWith('tom') || e.key == 'clap')) continue;
        double? v = switch (ch) {
          'X' => 1.0,
          'x' => 0.85,
          'o' => 0.55,
          'g' => r.energy > 0.45 ? 0.28 : null,
          '?' => rnd.nextDouble() < 0.2 + r.energy * 0.6 ? 0.6 : null,
          _ => null,
        };
        // Calm parts thin out the hats to eighths.
        if (v != null && e.key.startsWith('hat_closed') && r.energy < 0.3 && i.isOdd) v = null;
        if (v == null) continue;
        notes.add(Note(start: at(s), length: stepTicks, key: defaultStepKey, velocity: vel(v)));
      }
      // Busy hats get the odd roll (32nd notes).
      if (e.key == 'hat_closed' && r.style.id == 'drums.trap') {
        for (var b = 0; b < bars; b++) {
          if (rnd.nextDouble() > 0.3 + r.energy * 0.5) continue;
          final s = b * stepsPerBar + 12 + rnd.nextInt(3);
          if (s >= steps) continue;
          notes.removeWhere((n) => n.start >= s * stepTicks && n.start < (s + 2) * stepTicks);
          for (var k = 0; k < 4; k++) {
            notes.add(
              Note(
                start: s * stepTicks + k * stepTicks ~/ 2,
                length: stepTicks ~/ 2,
                key: defaultStepKey,
                velocity: vel(0.45 + k * 0.1),
              ),
            );
          }
        }
      }
      if (notes.isNotEmpty) out[e.key] = notes;
    }
    // Fills at the end of every fourth bar, on the snare (or toms).
    if (r.energy > 0.35 && bars > 1) {
      final useToms = r.energy > 0.7;
      for (var b = 3; b < bars; b += 4) {
        final first = b * stepsPerBar + stepsPerBar - 4;
        if (first + 3 >= steps) continue;
        for (var k = 0; k < 4; k++) {
          final lane = useToms ? const ['tom_high', 'tom_mid', 'tom_mid', 'tom_low'][k] : 'snare';
          (out[lane] ??= []).add(
            Note(start: (first + k) * stepTicks, length: stepTicks, key: defaultStepKey, velocity: vel(0.6 + k * 0.1)),
          );
        }
      }
      // A crash on the downbeat after each fill.
      for (var b = 4; b < bars; b += 4) {
        (out['crash'] ??= []).add(
          Note(start: b * r.barTicks, length: stepTicks, key: defaultStepKey, velocity: vel(0.8)),
        );
      }
    }
    for (final l in out.values) {
      l.sort((a, b) => a.start.compareTo(b.start));
    }
    return out;
  }

  // ---- bass ----

  List<Note> bass() {
    if (r.style.id == 'bass.walking') return walking();
    final notes = <Note>[];
    final floor = 36 + r.style.octave * 12 + r.octave * 12; // C2
    var last = -1;
    for (var s = 0; s < steps; s++) {
      final bar = s ~/ stepsPerBar, i = s % stepsPerBar;
      final rhythm = rhythmFor(bar);
      final ch = rhythm[i % rhythm.length];
      if (ch == '-' || ch == '.') continue;
      // Calm parts skip some of the off-sixteenths.
      if (r.energy < 0.3 && i.isOdd && ch != ch.toUpperCase()) continue;
      final tick = r.start + s * stepTicks;
      final chord = chordAt(tick);
      final root = chord.bass >= 0 ? chord.bass : chord.root;
      final rootKey = keyAtOrAbove(root, floor);
      final pcs = chord.intervals;
      final key = switch (ch.toUpperCase()) {
        'O' => rootKey + 12,
        'F' => rootKey + (pcs.length > 2 ? pcs[2] : 7),
        'T' => rootKey + (pcs.length > 1 ? pcs[1] : 4),
        '7' => rootKey + (pcs.length > 3 ? pcs[3] : 10),
        'S' => _scaleStep(last < 0 ? rootKey : last, 1),
        'A' => () {
          final next = nextChordAfter(tick);
          if (next == null) return rootKey + 7;
          final nk = keyAtOrAbove(next.bass >= 0 ? next.bass : next.root, floor);
          return _scaleStep(nk, rnd.nextBool() ? -1 : 1);
        }(),
        _ => rootKey,
      };
      final hold = holdSteps(rhythm, i % rhythm.length);
      final short = ch == ch.toLowerCase() && ch != '7';
      final len = short ? (stepTicks * 0.8).round() : hold * stepTicks - 20;
      notes.add(
        Note(
          start: at(s),
          length: math.max(60, len),
          key: key.clamp(24, 72),
          velocity: vel(i % 4 == 0 ? 0.9 : 0.75),
          slide: r.style.id == 'bass.808' && last >= 0 && last != key && rnd.nextDouble() < 0.4,
        ),
      );
      last = key;
    }
    return notes;
  }

  int _scaleStep(int key, int by) {
    final scale = scaleOf(r.key);
    var k = key;
    for (var n = 0; n < by.abs(); n++) {
      do {
        k += by.sign;
      } while (!scale.contains(k % 12));
    }
    return k;
  }

  List<Note> walking() {
    final notes = <Note>[];
    const beat = ppq;
    final floor = 36 + r.octave * 12;
    var prev = -1;
    for (var t = 0; t < length; t += beat) {
      final tick = r.start + t;
      final chord = chordAt(tick);
      final onChord = chord.tick == tick || t == 0;
      final next = nextChordAfter(tick);
      final beforeNext = next != null && next.tick - tick <= beat;
      final root = keyAtOrAbove(chord.root, floor);
      int key;
      if (onChord) {
        key = prev < 0 ? root : nearestKey(chord.root, prev);
      } else if (beforeNext) {
        final target = nearestKey(next.root, prev < 0 ? root : prev);
        key = target + (prev >= 0 && prev < target ? -1 : 1);
      } else {
        final tones = [for (final i in chord.intervals) chord.root + i];
        final options = [
          for (final pc in tones) nearestKey(pc % 12, prev < 0 ? root : prev),
          _scaleStep(prev < 0 ? root : prev, rnd.nextBool() ? 1 : -1),
        ]..removeWhere((k) => k == prev);
        key = options.isEmpty ? root : options[rnd.nextInt(options.length)];
      }
      key = key.clamp(28, 60);
      notes.add(Note(start: t, length: beat - 60, key: key, velocity: vel(t % (beat * 2) == 0 ? 0.85 : 0.7)));
      prev = key;
    }
    return notes;
  }

  // ---- chords and pads ----

  /// Chord tones of [c] voiced near [center], lowest first.
  List<int> voicing(ChordEvent c, int center, {bool open = false, bool fifths = false, bool cluster = false}) {
    final iv = c.intervals;
    if (fifths) {
      final r = keyAtOrAbove(c.root, center - 7);
      return [r, r + 7, r + 12];
    }
    var keys = [for (final i in iv) nearestKey((c.root + i) % 12, center)]..sort();
    if (cluster) keys = [...keys, nearestKey((c.root + 2) % 12, center)]..sort();
    if (open && keys.length >= 3) keys = [keys[0] - 12, ...keys.sublist(1), keys[1] + 12]..sort();
    return keys.toSet().toList()..sort();
  }

  List<int>? _lastVoicing;

  /// Close voicing nearest the previous one (smooth voice leading).
  List<int> led(ChordEvent c, int center) {
    final prev = _lastVoicing;
    if (prev == null) return _lastVoicing = voicing(c, center);
    final pcs = c.pitchClasses;
    final out = <int>[];
    for (final k in prev) {
      var best = nearestKey(pcs.first, k);
      for (final pc in pcs) {
        final cand = nearestKey(pc, k);
        if ((cand - k).abs() < (best - k).abs()) best = cand;
      }
      out.add(best);
    }
    // Every chord tone at least once.
    for (final pc in pcs) {
      if (!out.any((k) => k % 12 == pc)) out[out.length - 1] = nearestKey(pc, out.last);
    }
    out.sort();
    // Drift back towards the centre.
    final mean = out.reduce((a, b) => a + b) / out.length;
    final shifted = mean > center + 7
        ? [for (final k in out) k - 12]
        : (mean < center - 7 ? [for (final k in out) k + 12] : out);
    return _lastVoicing = shifted.toSet().toList()..sort();
  }

  List<Note> chords({required bool pad}) {
    final notes = <Note>[];
    final id = r.style.id;
    final center = (pad ? 62 : 64) + r.style.octave * 12 + r.octave * 12;
    final arp = r.style.rhythm.any((x) => x.contains(RegExp('[0-3]')));
    for (var s = 0; s < steps; s++) {
      final bar = s ~/ stepsPerBar, i = s % stepsPerBar;
      final rhythm = rhythmFor(bar);
      final ch = rhythm[i % rhythm.length];
      final tick = r.start + s * stepTicks;
      final chord = chordAt(tick);
      // Held chords restart at each chord change.
      final change = chord.tick == tick && s > 0 && (ch == '-' || ch == '.');
      if (ch == '.' || (ch == '-' && !change)) continue;
      // Calm parts drop some offbeat hits.
      if (r.energy < 0.25 && !arp && i % 4 != 0 && ch == 'x' && rnd.nextDouble() < 0.4) continue;
      final next = nextChordAfter(tick);
      var hold = change ? _restOfHold(rhythm, i) : holdSteps(rhythm, i % rhythm.length) * stepTicks;
      if (next != null) hold = math.min(hold, next.tick - tick);
      hold = math.min(hold, r.end - tick);
      if (hold <= 0) continue;
      final short = ch == 'x' || arp;
      final len = short ? math.min(hold, (stepTicks * (arp ? 0.9 : 1.3)).round()) : hold - 10;
      final List<int> keys = switch (id) {
        'pad.fifths' => voicing(chord, center, fifths: true),
        'pad.open' => voicing(chord, center, open: true),
        'pad.cluster' => voicing(chord, center, cluster: true),
        'pad.drone' => [keyAtOrAbove(r.key.tonic, center - 12), keyAtOrAbove(r.key.tonic, center - 12) + 7],
        'pad.voicelead' || 'pad.sustain' || 'pad.swell' || 'chords.block' || 'chords.ballad' => led(chord, center),
        'pad.shimmer' => [...voicing(chord, center), nearestKey((chord.root + 2) % 12, center + 12)],
        _ => voicing(chord, center),
      };
      final v = pad ? 0.62 : (i % 4 == 0 ? 0.8 : 0.68);
      if (arp && ch != 'X' && ch != 'x') {
        final idx = int.tryParse(ch) ?? 0;
        final ext = [...keys, keys.first + 12];
        final key = ext[idx % ext.length];
        notes.add(Note(start: at(s), length: math.max(60, len), key: key, velocity: vel(i % 4 == 0 ? 0.8 : 0.66)));
        continue;
      }
      final strum = id == 'chords.strum';
      for (final (n, key) in keys.indexed) {
        final offset = strum ? n * 18 : 0;
        notes.add(Note(start: at(s) + offset, length: math.max(60, len - offset), key: key, velocity: vel(v)));
      }
    }
    return notes;
  }

  int _restOfHold(String rhythm, int i) {
    var n = 0;
    while (i + n < rhythm.length && (n == 0 || rhythm[i + n] == '-')) {
      n++;
    }
    return n * stepTicks;
  }

  // ---- melody ----

  List<Note> melody() {
    final notes = <Note>[];
    final scale = scaleOf(r.key);
    final penta = r.style.id == 'melody.pentatonic' ? pentatonicOf(r.key) : scale;
    final center = 72 + r.style.octave * 12 + r.octave * 12;
    final low = center - 9, high = center + 10;
    // A motif of two bars: rhythm per bar and the step taken at each onset.
    final motifSteps = <int>[for (var k = 0; k < 64; k++) _motifStep()];
    var prev = nearestKey(r.key.tonic, center);
    var onset = 0;
    final bars = (steps / stepsPerBar).ceil();
    for (var s = 0; s < steps; s++) {
      final bar = s ~/ stepsPerBar, i = s % stepsPerBar;
      final rhythm = rhythmFor(bar);
      var ch = rhythm[i % rhythm.length];
      if (ch == 't') ch = 'x';
      if (ch != 'x') continue;
      // Calm melodies leave out some short notes.
      if (r.energy < 0.3 && i.isOdd && rnd.nextDouble() < 0.5) continue;
      final tick = r.start + s * stepTicks;
      final chord = chordAt(tick);
      final phraseBar = bar % 4;
      final lastOfPhrase = phraseBar == 3 && _lastOnset(rhythm, i);
      final strong = i % 4 == 0;
      final step = motifSteps[(phraseBar % 2) * 16 + onset % 16];
      onset++;
      int key;
      if (lastOfPhrase || (bar == bars - 1 && _lastOnset(rhythm, i))) {
        // Phrases end at home: the tonic on the last phrase, else a chord root.
        key = nearestKey(bar == bars - 1 || bar % 8 == 7 ? r.key.tonic : chord.root, prev);
      } else {
        key = _moveIn(penta, prev, step);
        if (strong) {
          // Strong beats land on a chord tone near where the line went.
          final pcs = chord.pitchClasses;
          var best = nearestKey(pcs.first, key);
          for (final pc in pcs) {
            final c = nearestKey(pc, key);
            if ((c - key).abs() < (best - key).abs()) best = c;
          }
          key = best;
        }
      }
      while (key > high) {
        key -= 12;
      }
      while (key < low) {
        key += 12;
      }
      final hold = holdSteps(rhythm, i % rhythm.length) * stepTicks;
      final triplet = r.style.id == 'melody.triplet' && rhythm[i % rhythm.length] == 't';
      if (triplet) {
        // A beat of three: the line steps through them.
        const third = ppq ~/ 3;
        var k = key;
        for (var n = 0; n < 3; n++) {
          notes.add(Note(start: at(s) + n * third, length: third - 15, key: k, velocity: vel(n == 0 ? 0.85 : 0.68)));
          k = _moveIn(penta, k, rnd.nextBool() ? 1 : -1);
        }
        prev = k;
        continue;
      }
      notes.add(Note(start: at(s), length: math.max(60, hold - 30), key: key, velocity: vel(strong ? 0.86 : 0.7)));
      prev = key;
    }
    return notes;
  }

  bool _lastOnset(String rhythm, int i) {
    for (var k = i + 1; k < rhythm.length; k++) {
      if (rhythm[k] == 'x' || rhythm[k] == 't') return false;
    }
    return true;
  }

  int _motifStep() {
    final leap = rnd.nextDouble() < r.style.leap;
    final size = leap ? 2 + rnd.nextInt(3) : 1;
    if (rnd.nextDouble() < 0.12) return 0;
    return rnd.nextBool() ? size : -size;
  }

  int _moveIn(List<int> scale, int from, int by) {
    var k = from;
    if (!scale.contains(k % 12)) {
      while (!scale.contains(k % 12)) {
        k += by >= 0 ? 1 : -1;
      }
      if (by.abs() <= 1) return k;
    }
    for (var n = 0; n < by.abs(); n++) {
      do {
        k += by.sign;
      } while (!scale.contains(k % 12));
    }
    return k;
  }
}

/// Generates the notes of [r]. Deterministic for the same request.
PartNotes generatePart(PartRequest r) {
  final g = _Gen(r);
  final lanes = switch (r.style.role) {
    PartRole.drums => g.drums(),
    PartRole.bass => {'': g.bass()},
    PartRole.chords => {'': g.chords(pad: false)},
    PartRole.pad => {'': g.chords(pad: true)},
    PartRole.melody => {'': g.melody()},
  };
  // Nothing may stick out of the range.
  final len = r.end - r.start;
  return PartNotes({
    for (final e in lanes.entries)
      e.key: List.unmodifiable([
        for (final n in e.value)
          if (n.start >= 0 && n.start < len) n.copyWith(length: math.min(n.length, len - n.start)),
      ]),
  }, len);
}

// ---------------------------------------------------------------- prompt --

/// What a short description asks for.
class PartPrompt {
  const PartPrompt({this.role, this.style, this.energy, this.octave = 0, this.bars});
  final PartRole? role;
  final PartStyle? style;
  final double? energy;
  final int octave;
  final int? bars;

  static const _roles = <PartRole, List<String>>{
    PartRole.drums: ['drum', 'beat', 'groove', 'percussion', 'درام', 'ریتم', 'بیت', 'ضرب', 'کوبه'],
    PartRole.bass: ['bass', 'بیس', 'باس', 'bassline', '808'],
    PartRole.chords: [
      'chord',
      'keys',
      'piano',
      'comp',
      'آکورد',
      'پیانو',
      'کلاویه',
      'هارمونی',
      'harmony',
      'guitar',
      'گیتار',
    ],
    PartRole.melody: ['melody', 'lead', 'hook', 'tune', 'riff', 'ملودی', 'لید', 'نغمه', 'هوک', 'ریف', 'آهنگ اصلی'],
    PartRole.pad: ['pad', 'پد', 'atmosphere', 'فضا', 'texture', 'بافت', 'strings', 'زهی', 'ambient pad'],
  };
  static const _busy = [
    'busy',
    'energetic',
    'fast',
    'complex',
    'dense',
    'شلوغ',
    'پرانرژی',
    'سریع',
    'پیچیده',
    'هیجانی',
    'intense',
  ];
  static const _calm = [
    'calm',
    'soft',
    'simple',
    'sparse',
    'minimal',
    'gentle',
    'آرام',
    'ملایم',
    'ساده',
    'خلوت',
    'لطیف',
  ];
  static const _high = ['high', 'bright', 'بالا', 'زیر', 'روشن'];
  static const _low = ['low', 'deep', 'dark', 'بم', 'پایین', 'تاریک', 'عمیق'];

  /// Reads [text] (English or Persian); [role] wins when the text names none.
  static PartPrompt parse(String text, {PartRole? role}) {
    final t = ' ${text.toLowerCase().replaceAll('‌', ' ')} ';
    bool has(String w) => t.contains(w.toLowerCase().replaceAll('‌', ' '));
    PartRole? found;
    for (final e in _roles.entries) {
      if (e.value.any(has)) {
        found = e.key;
        break;
      }
    }
    final r = found ?? role;
    PartStyle? best;
    var bestScore = 0;
    for (final s in partStyles) {
      if (r != null && s.role != r) continue;
      final score = s.tags.where(has).length * 2 + (has(s.name) ? 3 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    final energy = _busy.any(has) ? 0.85 : (_calm.any(has) ? 0.25 : null);
    final octave = _high.any(has) ? 1 : (_low.any(has) ? -1 : 0);
    final m = RegExp(r'(\d+|[۰-۹]+)\s*(bar|bars|میزان)').firstMatch(t);
    int? bars;
    if (m != null) {
      final digits = m.group(1)!.split('').map((c) {
        final i = '۰۱۲۳۴۵۶۷۸۹'.indexOf(c);
        return i >= 0 ? '$i' : c;
      }).join();
      bars = int.tryParse(digits)?.clamp(1, 128);
    }
    return PartPrompt(role: best?.role ?? r, style: best, energy: energy, octave: octave, bars: bars);
  }
}

// ------------------------------------------------------------ auto-match --

/// What the song already has, for matching a new part to it.
class SongPicture {
  const SongPicture({required this.key, required this.keySure, required this.drumHitsPerBar, required this.roles});
  final MusicKey key;

  /// How well the notes fit the key (correlation), 0 when guessed.
  final double keySure;

  /// Average drum hits per bar in the song's patterns (0 = no drums).
  final double drumHitsPerBar;

  /// Roles the song seems to have already.
  final Set<PartRole> roles;
}

/// Looks at [p]: key, how busy its drums are and which parts it has.
SongPicture pictureOf(Project p, {required int barTicks}) {
  final found = keyOfProject(p);
  var hits = 0, bars = 0.0;
  final roles = <PartRole>{};
  for (final pat in p.patterns) {
    var any = false;
    for (final e in pat.notes.entries) {
      final c = p.channelById(e.key);
      if (c == null || e.value.isEmpty) continue;
      any = true;
      if (!isPitched(c)) {
        hits += e.value.length;
        roles.add(PartRole.drums);
        continue;
      }
      final avg = e.value.fold(0, (s, n) => s + n.key) / e.value.length;
      final poly = _polyphony(e.value);
      final avgLen = e.value.fold(0, (s, n) => s + n.length) / e.value.length;
      if (avg < 52) {
        roles.add(PartRole.bass);
      } else if (poly >= 2.5 && avgLen >= ppq * 2) {
        roles.add(PartRole.pad);
      } else if (poly >= 2) {
        roles.add(PartRole.chords);
      } else {
        roles.add(PartRole.melody);
      }
    }
    if (any) bars += pat.lengthTicks / barTicks;
  }
  return SongPicture(
    key: found?.$1 ?? (tonic: 0, minor: true),
    keySure: found?.$2 ?? 0,
    drumHitsPerBar: bars == 0 ? 0 : hits / bars,
    roles: roles,
  );
}

double _polyphony(List<Note> notes) {
  final starts = <int, int>{};
  for (final n in notes) {
    starts[n.start] = (starts[n.start] ?? 0) + 1;
  }
  return starts.isEmpty ? 1 : notes.length / starts.length;
}

/// The part that would fit [pic] best at [bpm]: the first role the song
/// lacks (drums, bass, chords, melody, pad) and a style that suits the tempo
/// and the song's busyness. [seed] picks among equal choices.
(PartStyle, double) autoMatch(SongPicture pic, double bpm, {PartRole? role, int seed = 0}) {
  final r = role ?? PartRole.values.firstWhere((x) => !pic.roles.contains(x), orElse: () => PartRole.melody);
  final fit = [
    for (final s in stylesOf(r))
      if (s.suits(bpm)) s,
  ];
  final list = fit.isEmpty ? stylesOf(r) : fit;
  // Narrow tempo ranges are more specific: prefer them.
  list.sort((a, b) => (a.tempo.$2 - a.tempo.$1).compareTo(b.tempo.$2 - b.tempo.$1));
  final pick = list[seed % math.min(3, list.length)];
  // Energy follows the drums: 16 hits a bar is moderate.
  final energy = pic.drumHitsPerBar == 0 ? 0.5 : (pic.drumHitsPerBar / 32).clamp(0.2, 0.9).toDouble();
  return (pick, energy);
}
