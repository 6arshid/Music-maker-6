import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/digits.dart';
import '../../l10n/app_localizations.dart';
import '../../model/automix.dart';
import '../../model/mastering.dart';
import '../../model/part_maker.dart';
import '../../services/ai/ai_client.dart';
import '../generate/generate_actions.dart' show roleName;
import 'app_help.dart';

/// What the built-in assistant knows of the song when it suggests a step.
typedef SongLook = ({Set<PartRole> roles, bool hasAudio});

/// The assistant that needs no model and no network: it understands plain
/// requests in English and Persian, runs the same tools a model would, tells
/// what came out, and offers the next step, which it only takes when the
/// user says yes.
class BuiltinAssistant implements AiClient {
  BuiltinAssistant({required this.look, math.Random? random}) : _random = random ?? math.Random();

  final SongLook Function() look;
  final math.Random _random;

  static const model = AiModel('builtin', 'Built-in');

  @override
  Future<List<AiModel>> models() async => const [model];

  @override
  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  }) => BuiltinSession(look: look, tools: {for (final t in tools) t.name}, random: _random);

  @override
  void close() {}
}

/// A call the assistant is about to make or offers to make.
typedef _Step = ({String tool, Map<String, Object?> args});

class BuiltinSession implements AiSession {
  BuiltinSession({required this.look, required this.tools, math.Random? random}) : _random = random ?? math.Random();

  final SongLook Function() look;

  /// The tools the app gave; nothing else is called.
  final Set<String> tools;
  final math.Random _random;

  String _input = '';
  List<AiToolResult>? _results;
  bool _fa = false;
  _Step? _offer;
  final _done = <String>{};
  int _calls = 0;

  @override
  void addUser(String text) {
    // What the app adds for models (the project changed…) is not for it.
    var t = text;
    if (t.startsWith('(From the app:')) {
      final end = t.indexOf(')\n\n');
      if (end >= 0) t = t.substring(end + 3);
    }
    _input = t.trim();
    _results = null;
    if (RegExp(r'[؀-ۿ]').hasMatch(_input)) {
      _fa = true;
    } else if (RegExp('[A-Za-z]').hasMatch(_input)) {
      _fa = false;
    }
  }

  @override
  void addResults(List<AiToolResult> results) => _results = results;

  @override
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel}) async {
    if (cancel?.cancelled ?? false) throw const AiException(AiErrorKind.cancelled);
    final results = _results;
    _results = null;
    final turn = results != null ? _after(results) : _reply(_input);
    _input = '';
    if (turn.text.isNotEmpty) onText?.call(turn.text);
    return turn;
  }

  String _say(String en, String fa) => _fa ? fa : en;

  L10n get _l => lookupL10n(Locale(_fa ? 'fa' : 'en'));

  AiTurn _calling(List<_Step> steps) => AiTurn(
    calls: [for (final s in steps) AiToolCall(id: 'b${++_calls}', name: s.tool, arguments: s.args)],
    stop: AiStop.tools,
  );

  AiTurn _reply(String text) {
    final t = _norm(text);
    final offer = _offer;
    _offer = null;
    if (offer != null && _isYes(t)) return _calling([offer]);
    if (offer != null && _isNo(t)) {
      return AiTurn(text: _say('All right. Tell me what to do next.', 'باشه. بگو قدم بعد چه باشد.'));
    }
    if (_asks(t)) {
      if (_has(t, const ['what can you do', 'what do you do', 'چه کار می', 'چه کاری می', 'چکار می'])) {
        return AiTurn(text: _abilities());
      }
      final h = helpFor(t);
      if (h != null) return AiTurn(text: _fa ? h.fa : h.en);
      return AiTurn(text: _abilities());
    }
    final steps = <_Step>[];
    final texts = <String>[];
    for (final part in _segments(t)) {
      final s = _intent(part);
      if (s == null) continue;
      if (steps.isNotEmpty) {
        // "separate the drums and bass", "find the key and tempo": the rest
        // of one request, not a new one.
        final prev = steps.last.tool;
        final joins =
            (s.tool == prev && prev != 'generate_part') ||
            (s.tool == 'generate_part' && _ofAudio.contains(prev) && !_has(part, _verbs));
        if (joins) {
          texts.last = '${texts.last} $part';
          steps.last = _intent(texts.last) ?? steps.last;
          continue;
        }
      }
      texts.add(part);
      steps.add(s);
    }
    steps.removeWhere((s) => !tools.contains(s.tool));
    if (steps.isNotEmpty) return _calling(steps);
    if (_has(t, const ['next', 'what now', 'suggest', 'بعد چی', 'بعدش', 'پیشنهاد', 'حالا چی', 'قدم بعد'])) {
      final next = _next();
      if (next != null) return AiTurn(text: next);
    }
    return AiTurn(text: _abilities());
  }

  /// What came out of the tools, then the next step.
  AiTurn _after(List<AiToolResult> results) {
    final lines = <String>[];
    var good = false;
    for (final r in results) {
      if (r.isError) {
        lines.add(_say('That did not work: ${r.text}', 'نشد: ${r.text}'));
        continue;
      }
      good = true;
      _done.add(r.call.name);
      Object? answer;
      try {
        answer = jsonDecode(r.text);
      } on FormatException {
        answer = r.text;
      }
      lines.add(_told(r.call.name, answer));
    }
    if (good) {
      final next = _next();
      if (next != null) lines.add(next);
    }
    return AiTurn(text: lines.join('\n\n'));
  }

  String _n(Object? v) => _fa ? Digits.localize('$v', 'fa') : '$v';

  String _told(String tool, Object? answer) {
    final a = answer is Map ? answer : const {};
    final l = _l;
    switch (tool) {
      case 'generate_part':
        final role = PartRole.values.where((r) => r.name == a['role']).firstOrNull;
        final style = styleById('${a['style']}')?.name ?? '';
        final what = role == null ? '' : roleName(l, role);
        return _say(
          'I wrote a $what part ($style) in ${a['key']}, bars ${a['from_bar']} to ${a['to_bar']}, on track '
              '${a['track']}. It is one undo step.',
          'یک بخش $what ($style) در ${a['key']} از میزان ${_n(a['from_bar'])} تا ${_n(a['to_bar'])} روی ترک '
              '${_n(a['track'])} نوشتم. با یک بار واگرد برمی‌گردد.',
        );
      case 'make_sample':
        final kind = a['one_shot'] == true
            ? _say('a one-shot', 'یک تک‌ضرب')
            : _say('a ${a['bars']}-bar loop', 'یک لوپ ${_n(a['bars'])} میزانی');
        return _say(
          'I made $kind (${a['sound']}) in the song key and tempo and saved it as WAV and MIDI: ${a['wav']}',
          '$kind (${a['sound']}) در کلید و تمپوی آهنگ ساختم و به صورت WAV و MIDI ذخیره کردم: ${a['wav']}',
        );
      case 'auto_mix':
        final measured = a['measured'] != false;
        return _say(
          'I mixed ${a['count']} parts: EQ, compression, reverb and delay sends, panning'
              '${measured ? ', and levels from a measured render' : '; the levels could not be measured'}.',
          '${_n(a['count'])} بخش را میکس کردم: اکولایزر، کمپرسور، ارسال به ریورب و دیلی، پن'
              '${measured ? ' و سطح‌ها از روی رندر اندازه‌گیری‌شده' : '؛ سطح‌ها اندازه‌گیری نشد'}.',
        );
      case 'master_song':
        return _say(
          'Mastered: ${a['lufs']} LUFS, true peak ${a['true_peak_db']} dBTP.',
          'مستر شد: ${_n(a['lufs'])} LUFS، پیک واقعی ${_n(a['true_peak_db'])} dBTP.',
        );
      case 'analyze_audio':
        final chords = (a['chords'] as List? ?? const []).take(8).join(' ');
        return _say(
          'Clip ${a['clip']}: ${a['bpm']} BPM, key ${a['key']} (or ${a['other_key']}), ${a['lufs']} LUFS'
              '${chords.isEmpty ? '' : ', chords $chords'}'
              '${(a['clipped_samples'] as num? ?? 0) > 0 ? '. It clips in ${a['clipped_samples']} samples' : ''}.',
          'کلیپ ${_n(a['clip'])}: ${_n(a['bpm'])} BPM، کلید ${a['key']} (یا ${a['other_key']})، ${_n(a['lufs'])} LUFS'
              '${chords.isEmpty ? '' : '، آکوردها $chords'}'
              '${(a['clipped_samples'] as num? ?? 0) > 0 ? '. در ${_n(a['clipped_samples'])} نمونه کلیپ دارد' : ''}.',
        );
      case 'audio_to_midi':
        return _say(
          'I wrote ${a['notes']} notes from the audio on a new channel, track ${a['track']}.',
          '${_n(a['notes'])} نت از صدا روی یک کانال تازه، ترک ${_n(a['track'])}، نوشتم.',
        );
      case 'separate_stems':
        final stems = (a['stems'] as List? ?? const []).join(_fa ? '، ' : ', ');
        return _say(
          'Separated into $stems on new tracks; the original clip is muted.',
          'به $stems روی ترک‌های تازه جدا شد؛ کلیپ اصلی بی‌صدا شد.',
        );
      case 'play':
        return _say('Playing.', 'در حال پخش.');
      case 'stop':
        return _say('Stopped.', 'متوقف شد.');
      case 'set_song':
        return _say('The song is set.', 'تنظیم آهنگ انجام شد.');
    }
    final done = a['done'];
    return done is String ? done : _say('Done.', 'انجام شد.');
  }

  /// Offers the next step of a song and keeps it for a yes.
  String? _next() {
    final look = this.look();
    for (final r in const [PartRole.drums, PartRole.bass, PartRole.chords, PartRole.melody, PartRole.pad]) {
      if (look.roles.contains(r) || !tools.contains('generate_part')) continue;
      _offer = (tool: 'generate_part', args: {'instrument': r.name, 'bars': 8});
      final what = roleName(_l, r);
      return _say(
        'Next I can add a $what part that fits the key and chords. Shall I? (yes / no)',
        'قدم بعد: یک بخش $what که با کلید و آکوردهای آهنگ جور باشد اضافه کنم؟ (بله / نه)',
      );
    }
    if (!_done.contains('auto_mix') && tools.contains('auto_mix')) {
      _offer = (tool: 'auto_mix', args: const {});
      return _say('Next I can mix the song. Shall I? (yes / no)', 'قدم بعد: آهنگ را میکس کنم؟ (بله / نه)');
    }
    if (!_done.contains('master_song') && tools.contains('master_song')) {
      _offer = (tool: 'master_song', args: const {});
      return _say(
        'Next I can master it for streaming (-14 LUFS). Shall I? (yes / no)',
        'قدم بعد: آهنگ را برای استریم (۱۴- LUFS) مستر کنم؟ (بله / نه)',
      );
    }
    return _say('The song is ready to export: File › Export.', 'آهنگ آماده‌ی خروجی است: پرونده › خروجی.');
  }

  String _abilities() => _say(
    'I am the built-in assistant: I work without a model or the internet. Tell me for example:\n'
        '- "make a funk bass for 8 bars", "add drums", "write chords and a melody"\n'
        '- "make a dark pad loop sample", "a kick one-shot"\n'
        '- "mix it lo-fi", "master for club"\n'
        '- "find the key and tempo of the clip and write its chords", "audio to midi", "separate the vocals"\n'
        '- "how does comping work?"\n'
        'For free conversation, choose a local model (Ollama, llama.cpp) or a service in Settings › AI.',
    'من دستیار داخلی هستم و بدون مدل و اینترنت کار می‌کنم. مثلاً بگو:\n'
        '- «یک بیس فانک ۸ میزانی بساز»، «درام اضافه کن»، «آکورد و ملودی بنویس»\n'
        '- «یک لوپ پد تاریک بساز»، «یک تک‌ضرب کیک»\n'
        '- «میکس لوفای کن»، «برای کلاب مستر کن»\n'
        '- «کلید و تمپوی کلیپ را پیدا کن و آکوردهایش را بنویس»، «صدا به میدی»، «وکال را جدا کن»\n'
        '- «کامپینگ چطور کار می‌کند؟»\n'
        'برای گفتگوی آزاد، در تنظیمات › هوش مصنوعی یک مدل محلی (Ollama، llama.cpp) یا یک سرویس انتخاب کن.',
  );

  _Step? _intent(String s) {
    // Stems first: "separate the drums" is not a request for drums.
    if (_has(s, const ['stem', 'separat', 'split the', 'acapella', 'instrumental', 'استم', 'جدا', 'تفکیک'])) {
      final want = <String>[
        if (_has(s, const ['vocal', 'voice', 'singer', 'acapella', 'وکال', 'خواننده', 'آواز'])) 'vocals',
        if (_has(s, const ['kick', 'کیک'])) 'kick',
        if (_has(s, const ['snare', 'اسنیر'])) 'snare',
        if (_has(s, const ['hat', 'هایهت', 'های هت'])) 'hihat',
        if (_has(s, const ['drum', 'درام'])) 'drums',
        if (_has(s, const ['bass', 'بیس', 'باس'])) 'bass',
        if (_has(s, const ['other', 'rest', 'instrumental', 'بقیه', 'سایر'])) 'other',
      ];
      return (tool: 'separate_stems', args: {if (want.isNotEmpty) 'stems': want});
    }
    if (_has(s, const ['midi', 'میدی', 'into notes', 'to notes', 'transcrib', 'به نت', 'نت نویسی', 'نت‌نویسی'])) {
      final mode = _has(s, const ['drum', 'beat', 'درام', 'ضرب'])
          ? 'drums'
          : _has(s, const ['chord', 'آکورد'])
          ? 'chords'
          : 'melody';
      return (tool: 'audio_to_midi', args: {'mode': mode});
    }
    final chords = _has(s, const ['chord', 'آکورد']);
    if (_has(s, const [
          'analy',
          'detect',
          'what key',
          'which key',
          'the key',
          'bpm',
          'tempo of',
          'clipping',
          'تحلیل',
          'آنالیز',
          'کلید',
          'گام',
          'تمپوی',
          'تشخیص',
          'پیدا کن',
        ]) &&
        !_has(s, const ['make', 'add', 'بساز', 'اضافه'])) {
      return (
        tool: 'analyze_audio',
        args: {
          if (chords) 'write_chords': true,
          if (_has(s, const ['tempo', 'bpm', 'تمپو'])) 'use_tempo': true,
        },
      );
    }
    if (_has(s, const ['master', 'مستر'])) {
      return (tool: 'master_song', args: {'style': ?_masterStyle(s), 'loudness': ?_loudness(s)});
    }
    if (_has(s, const ['mix', 'میکس'])) {
      return (tool: 'auto_mix', args: {'style': ?_mixStyle(s)});
    }
    if (_has(s, const [
      'sample',
      'one-shot',
      'one shot',
      'oneshot',
      'loop',
      'سمپل',
      'نمونه',
      'لوپ',
      'تک ضرب',
      'تک‌ضرب',
    ])) {
      final oneShot = _has(s, const ['one-shot', 'one shot', 'oneshot', 'hit', 'تک ضرب', 'تک‌ضرب', 'تکی']);
      return (tool: 'make_sample', args: {'description': s, if (oneShot) 'one_shot': true});
    }
    final prompt = PartPrompt.parse(s);
    if (prompt.role != null) {
      final latin = Digits.toLatin(s);
      final from = RegExp(r'(?:from|at) bar (\d+)|از میزان (\d+)').firstMatch(latin);
      final again = _has(s, const ['another', 'again', 'regenerate', 'different', 'دوباره', 'یکی دیگر', 'متفاوت']);
      return (
        tool: 'generate_part',
        args: {
          'instrument': prompt.role!.name,
          'description': s,
          if (from != null) 'from_bar': int.parse(from.group(1) ?? from.group(2)!),
          if (again) 'seed': 2 + _random.nextInt(9999),
        },
      );
    }
    if (_has(s, const ['stop', 'pause', 'توقف', 'بایست', 'نگه دار', 'قطع کن'])) return (tool: 'stop', args: const {});
    if (_has(s, const ['play', 'listen', 'پخش', 'بشنو', 'گوش'])) return (tool: 'play', args: const {});
    final tempo = RegExp(r'(\d{2,3})\s*(?:bpm|بی پی ام)|(?:tempo|تمپو)\D{0,12}(\d{2,3})').firstMatch(Digits.toLatin(s));
    if (tempo != null) {
      final bpm = int.parse(tempo.group(1) ?? tempo.group(2)!);
      if (bpm >= 20 && bpm <= 400) return (tool: 'set_song', args: {'tempo': bpm});
    }
    return null;
  }

  static const _ofAudio = {'separate_stems', 'audio_to_midi', 'analyze_audio'};
  static const _verbs = ['make', 'add', 'write', 'generate', 'create', 'بساز', 'اضافه', 'بنویس', 'درست کن', 'تولید'];

  static const _mixWords = <String, List<String>>{
    'hiphop': ['hip-hop', 'hip hop', 'hiphop', 'هیپ هاپ', 'هیپ‌هاپ', 'رپ'],
    'trap': ['trap', 'ترپ'],
    'edm': ['edm', 'big room', 'festival'],
    'house': ['house', 'هاوس'],
    'techno': ['techno', 'تکنو'],
    'rock': ['rock', 'راک'],
    'metal': ['metal', 'heavy', 'متال'],
    'jazz': ['jazz', 'جاز'],
    'acoustic': ['acoustic', 'آکوستیک'],
    'lofi': ['lo-fi', 'lofi', 'lo fi', 'لوفای', 'لوفی'],
    'ambient': ['ambient', 'امبینت', 'اَمبینت'],
    'cinematic': ['cinematic', 'film', 'سینمایی', 'فیلم'],
    'rnb': ['r&b', 'rnb', 'آر اند بی'],
    'reggae': ['reggae', 'رگی', 'رگه'],
    'latin': ['latin', 'لاتین'],
    'funk': ['funk', 'فانک'],
    'ballad': ['ballad', 'بالاد'],
    'vocal': ['voice first', 'vocal', 'وکال'],
    'pop': ['pop', 'پاپ'],
  };

  String? _mixStyle(String s) {
    for (final e in _mixWords.entries) {
      if (_has(s, e.value) && mixStyles.any((m) => m.id == e.key)) return e.key;
    }
    return null;
  }

  static const _masterWords = <String, List<String>>{
    'warm': ['warm', 'گرم'],
    'bright': ['bright', 'روشن', 'براق'],
    'punchy': ['punch', 'پرضرب', 'ضربه'],
    'wide': ['wide', 'پهن', 'عریض'],
    'gentle': ['gentle', 'soft', 'ملایم', 'نرم'],
  };

  String? _masterStyle(String s) {
    for (final e in _masterWords.entries) {
      if (_has(s, e.value) && masterStyles.any((m) => m.id == e.key)) return e.key;
    }
    return null;
  }

  static const _loudWords = <String, List<String>>{
    'club': ['club', 'dj', 'کلاب', 'باشگاه'],
    'podcast': ['podcast', 'پادکست'],
    'dynamic': ['dynamic', 'دینامیک', 'classical', 'کلاسیک'],
    'loud': ['loud', 'بلند'],
    'streaming': ['stream', 'spotify', 'youtube', 'استریم', 'یوتیوب', 'اسپاتیفای'],
  };

  String? _loudness(String s) {
    for (final e in _loudWords.entries) {
      if (_has(s, e.value) && masterTargets.any((m) => m.id == e.key)) return e.key;
    }
    return null;
  }
}

String _norm(String text) => text
    .toLowerCase()
    .replaceAll('‌', ' ')
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool _has(String s, List<String> words) => words.any((w) => s.contains(_norm(w)));

/// One request each: "drums and bass, then mix it" is three.
List<String> _segments(String t) => [
  for (final s in t.split(
    RegExp(r'\s+(?:and then|then|and|also|plus|after that|و بعد|بعد از آن|سپس|بعدش|بعد|و)\s+|[,،;؛]\s*|\.\s+'),
  ))
    if (s.trim().isNotEmpty) s.trim(),
];

const _yes = [
  'yes',
  'yeah',
  'yep',
  'sure',
  'ok',
  'okay',
  'do it',
  'go ahead',
  'please do',
  'بله',
  'آره',
  'اره',
  'باشه',
  'بلی',
  'حتما',
  'انجام بده',
  'بکن',
  'بزن بریم',
  'اوکی',
  'چرا که نه',
];
const _no = ['no', 'nope', 'not now', 'later', 'نه', 'خیر', 'نمی خواهم', 'نمیخوام', 'فعلا نه', 'بعدا'];

String _bare(String t) => t.replaceAll(RegExp(r'[.!?؟،,]'), '').trim();

bool _isYes(String t) {
  final b = _bare(t);
  return _yes.any((w) => b == w || b.startsWith('$w ')) && !_isNo(t);
}

bool _isNo(String t) {
  final b = _bare(t);
  return _no.any((w) => b == w || b.startsWith('$w '));
}

/// A question about the app rather than a request.
bool _asks(String t) =>
    _has(t, const [
      'how do',
      'how does',
      'how can',
      'how to',
      'what is',
      "what's",
      'what does',
      'what can you',
      'explain',
      'چطور',
      'چگونه',
      'چیست',
      'چیه',
      'یعنی چه',
      'توضیح بده',
      'راهنما',
      'چه کار می',
      'چه کاری می',
      'چکار می',
    ]) &&
    !_has(t, const ['bpm', 'what key', 'which key']);
