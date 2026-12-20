/// How the app's tools work, in English and Persian: what the built-in
/// assistant answers to "how does … work?", and what a model reads through
/// the `app_help` tool.
class HelpTopic {
  const HelpTopic(this.id, this.words, this.en, this.fa);
  final String id;

  /// Words that point to it (both languages, lower case).
  final List<String> words;
  final String en;
  final String fa;
}

const List<HelpTopic> helpTopics = [
  HelpTopic(
    'amp',
    ['amp', 'nam', 'guitar tone', 'kiln', 'amp model', 'آمپ', 'شبیه ساز آمپ', 'شبیه‌ساز آمپ', 'صدای گیتار'],
    'Kiln, the amp modeler, is an effect: put it in a mixer slot of the guitar track. Without a file it is a built-in amp '
        '(Drive, Bass, Mid, Treble). Load model plays a .nam file (WaveNet, LSTM or linear captures of real amps and pedals); '
        'the file is saved inside the project. Tone takes words such as "tight metal" or "warm clean" and sets the amp and '
        'an EQ after it; Match a reference listens to a recording you pick and moves that EQ toward its sound.',
    'Kiln، شبیه‌ساز آمپ، یک افکت است: آن را در یک اسلات میکسرِ ترک گیتار بگذارید. بدون فایل، یک آمپ داخلی است (درایو، بم، میانه، '
        'زیر). «بارگذاری مدل» یک فایل ‎.nam‎ (ضبط WaveNet، LSTM یا خطی از آمپ و پدال واقعی) را می‌نوازد و فایل داخل پروژه ذخیره '
        'می‌شود. «رنگ صدا» کلماتی مثل «متال سفت» یا «کلین گرم» را می‌گیرد و آمپ و یک اکولایزر بعد از آن را تنظیم می‌کند؛ «تطبیق با '
        'مرجع» به یک ضبطی که انتخاب می‌کنید گوش می‌دهد و آن اکولایزر را به سمت صدای آن می‌برد.',
  ),
  HelpTopic(
    'rack',
    ['channel rack', 'rack', 'step', 'sequencer', 'رک', 'کانال', 'استپ', 'سکوئنسر'],
    'The Channel Rack holds the sounds of the song. Click a step to switch it on; every row plays one channel in the '
        'current pattern. Right-click a channel for its menu (piano roll, clone, colour, route to a mixer insert). Select '
        'several channels to play and record them together.',
    'رک کانال صداهای آهنگ را نگه می‌دارد. روی هر خانه کلیک کنید تا روشن شود؛ هر ردیف یک کانال را در پترن فعلی می‌نوازد. '
        'با راست‌کلیک روی کانال، منوی آن (پیانو رول، کپی، رنگ، اتصال به اینسرت میکسر) باز می‌شود. چند کانال را انتخاب کنید تا '
        'با هم نواخته و ضبط شوند.',
  ),
  HelpTopic(
    'pianoroll',
    ['piano roll', 'notes', 'پیانو رول', 'نت'],
    'The piano roll edits the notes of one channel: draw with the pencil, drag to move, drag the right edge to change '
        'length, Alt-drag to change velocity. Typing keys play the channel when the typing keyboard is on.',
    'پیانو رول نت‌های یک کانال را ویرایش می‌کند: با مداد بکشید، با کشیدن جابه‌جا کنید، لبه‌ی راست را برای طول بکشید، با Alt '
        'سرعت ضربه را تغییر دهید. وقتی کیبورد تایپ روشن است کلیدها کانال را می‌نوازند.',
  ),
  HelpTopic(
    'playlist',
    ['playlist', 'timeline', 'arrange', 'پلی‌لیست', 'تایم‌لاین', 'تنظیم'],
    'The playlist arranges patterns and audio on tracks. Drag clips to move them, drag edges to trim, Ctrl+B to split, '
        'right-click for clip tools (fades, pitch, stretch, audio tools). Drag on the ruler to set the loop range.',
    'پلی‌لیست پترن‌ها و صداها را روی ترک‌ها می‌چیند. کلیپ‌ها را بکشید تا جابه‌جا شوند، لبه‌ها را برای کوتاه کردن بکشید، Ctrl+B '
        'برای برش، و راست‌کلیک برای ابزارهای کلیپ (فید، زیر و بمی، کشش زمان، ابزارهای صدا). روی خط‌کش بکشید تا محدوده‌ی تکرار تعیین شود.',
  ),
  HelpTopic(
    'sections',
    ['section', 'marker', 'move section', 'copy section', 'بخش', 'مارکر', 'نشانگر'],
    'Markers on the ruler divide the song into sections (verse, chorus…). Right-click a marker to loop, duplicate, copy, '
        'move or delete its whole section: clips, chords, lyrics and comments move together.',
    'مارکرهای روی خط‌کش آهنگ را به بخش‌ها (بند، ترجیع…) تقسیم می‌کنند. با راست‌کلیک روی مارکر، کل بخش را تکرار، کپی، جابه‌جا '
        'یا حذف کنید: کلیپ‌ها، آکوردها، شعر و یادداشت‌ها با هم جابه‌جا می‌شوند.',
  ),
  HelpTopic(
    'lanes',
    ['chord track', 'lyrics', 'comment', 'ترک آکورد', 'شعر', 'یادداشت', 'کامنت'],
    'Under the ruler are the chord, lyrics and comment lanes (the Lanes button shows them). Double-click to add, drag to '
        'move, drag the right edge to resize, right-click to edit, reply or resolve.',
    'زیر خط‌کش، ردیف‌های آکورد، شعر و یادداشت هستند (دکمه‌ی Lanes نشانشان می‌دهد). دوبار کلیک برای افزودن، کشیدن برای '
        'جابه‌جایی، لبه‌ی راست برای اندازه، و راست‌کلیک برای ویرایش، پاسخ یا بستن.',
  ),
  HelpTopic(
    'generate',
    ['generate', 'part', 'stem generation', 'بساز', 'تولید', 'قطعه', 'ساختن'],
    'Tools › Generate writes a drum, bass, chord, melody or pad part in the song\'s key, tempo and chords — 58 styles, '
        'no model needed. Describe it in words or press "Match the song". Choose a section and a track to replace just '
        'that part; "Another take" tries again. The result is notes (MIDI) or rendered audio.',
    'ابزارها › ساختن، یک قطعه‌ی درام، بیس، آکورد، ملودی یا پد در کلید، تمپو و آکوردهای آهنگ می‌نویسد — ۵۸ سبک، بدون نیاز به مدل. '
        'با کلمات توصیف کنید یا «هماهنگ با آهنگ» را بزنید. یک بخش و یک ترک انتخاب کنید تا فقط همان قسمت عوض شود؛ «نسخه‌ی دیگر» '
        'دوباره امتحان می‌کند. نتیجه نت (MIDI) یا صدای رندرشده است.',
  ),
  HelpTopic(
    'sample',
    ['sample', 'one-shot', 'loop', 'نمونه', 'تک‌ضرب', 'لوپ'],
    'Tools › Generate › Sample makes a one-shot or loop from a description ("dark pluck loop", "kick"), in the song\'s '
        'key and tempo, with the built-in synths and drums. It saves a WAV and a MIDI file under Music/Generated/Samples '
        'and can add it to the song.',
    'ابزارها › ساختن › نمونه، از روی توصیف («لوپ پلاک تاریک»، «کیک») یک تک‌ضرب یا لوپ در کلید و تمپوی آهنگ با سینت‌ها و '
        'درام‌های داخلی می‌سازد. یک WAV و یک فایل MIDI در Music/Generated/Samples ذخیره می‌کند و می‌تواند به آهنگ اضافه کند.',
  ),
  HelpTopic(
    'audiotools',
    ['analyze', 'key', 'bpm', 'tempo detection', 'chord detection', 'تحلیل', 'کلید', 'تشخیص'],
    'Right-click an audio clip › Audio tools: it finds the tempo, key, chords, loudness and clipping. It can set the song '
        'tempo, write the chords into the chord track, and repair clipping.',
    'راست‌کلیک روی کلیپ صوتی › ابزارهای صدا: تمپو، کلید، آکوردها، بلندی و کلیپ را پیدا می‌کند. می‌تواند تمپوی آهنگ را تنظیم '
        'کند، آکوردها را در ترک آکورد بنویسد و کلیپ را ترمیم کند.',
  ),
  HelpTopic(
    'tomidi',
    ['audio to midi', 'transcribe', 'midi', 'صدا به میدی', 'میدی'],
    'Audio tools › Audio to MIDI writes the notes of a recording onto a new channel: one voice (melody), several voices '
        '(chords) or drums (kick, snare, hats on drum channels).',
    'ابزارهای صدا › صدا به MIDI نت‌های یک ضبط را روی یک کانال تازه می‌نویسد: تک‌صدا (ملودی)، چندصدا (آکورد) یا درام (کیک، '
        'اسنیر، هت روی کانال‌های درام).',
  ),
  HelpTopic(
    'stems',
    ['stem', 'separate', 'separation', 'vocal remover', 'استم', 'جداسازی', 'جدا'],
    'Audio tools › Separate splits a recording into vocals, drums, bass and other (and drums into kick, snare, hi-hat). '
        'Each stem lands on its own track, which you can solo or mute. It runs without a model: drums and bass separate '
        'well, vocals and instruments roughly.',
    'ابزارهای صدا › جداسازی، یک ضبط را به وکال، درام، بیس و بقیه (و درام را به کیک، اسنیر، های‌هت) جدا می‌کند. هر استم روی '
        'ترک خودش است که می‌توانید سولو یا میوت کنید. بدون مدل کار می‌کند: درام و بیس خوب جدا می‌شوند، وکال و سازها تقریبی.',
  ),
  HelpTopic(
    'mix',
    ['mix', 'auto-mix', 'automix', 'میکس'],
    'Tools › Mix and master › Auto-mix gives every part its own mixer insert with EQ and compression for its role, '
        'reverb and delay sends, panning, and a level measured from a render — in one of 20 styles. One undo step.',
    'ابزارها › میکس و مسترینگ › میکس خودکار به هر بخش یک اینسرت با اکولایزر و کمپرسور مناسب نقشش، ارسال ریورب و دیلی، پن، و '
        'سطح اندازه‌گیری‌شده از رندر می‌دهد — با یکی از ۲۰ سبک. با یک واگرد برمی‌گردد.',
  ),
  HelpTopic(
    'master',
    ['master', 'mastering', 'loudness', 'lufs', 'مستر', 'مسترینگ', 'بلندی'],
    'Tools › Mix and master › Mastering puts tone, glue compression, width and a limiter on the master and drives it to '
        'a loudness target (streaming −14 LUFS, loud, club, podcast, dynamic), measuring the result.',
    'ابزارها › میکس و مسترینگ › مسترینگ، رنگ صدا، کمپرسور چسباننده، پهنا و لیمیتر را روی مستر می‌گذارد و آن را به بلندی هدف '
        '(پخش آنلاین −۱۴ LUFS، بلند، کلاب، پادکست، پویا) می‌رساند و نتیجه را اندازه می‌گیرد.',
  ),
  HelpTopic(
    'versions',
    ['version', 'time travel', 'history', 'restore', 'نسخه', 'تاریخچه', 'بازگردانی'],
    'File › Version history keeps a version every few minutes and at every save. Listen to one, restore it (one undo '
        'step, later versions stay) or save it as a new project.',
    'فایل › تاریخچه‌ی نسخه‌ها هر چند دقیقه و در هر ذخیره یک نسخه نگه می‌دارد. یکی را بشنوید، بازگردانید (با یک واگرد؛ نسخه‌های '
        'بعدی می‌مانند) یا به عنوان پروژه‌ی تازه ذخیره کنید.',
  ),
  HelpTopic(
    'setlist',
    ['setlist', 'ست لیست', 'فهرست اجرا'],
    'File › Setlists orders songs for a show with notes and pauses. Step through them, or export every song and one '
        'combined file at once.',
    'فایل › ست‌لیست‌ها آهنگ‌ها را برای اجرا با یادداشت و مکث مرتب می‌کند. بینشان جلو و عقب بروید یا همه‌ی آهنگ‌ها و یک فایل '
        'یکجا را یکباره خروجی بگیرید.',
  ),
  HelpTopic(
    'comping',
    ['take', 'comp', 'comping', 'تیک', 'کامپ'],
    'Record over the same place several times: each pass is a take. Track menu › Takes and comping shows the takes in '
        'lanes; swipe over the best parts to build one comp.',
    'چند بار روی یک جا ضبط کنید: هر بار یک تیک است. منوی ترک › تیک‌ها و کامپینگ، تیک‌ها را در ردیف‌ها نشان می‌دهد؛ روی بهترین '
        'قسمت‌ها بکشید تا یک کامپ ساخته شود.',
  ),
  HelpTopic(
    'recording',
    ['record', 'arm', 'ضبط', 'آرم'],
    'Arm mixer inserts with an input to record audio on several tracks at once; select several channels to record MIDI '
        'into all of them. Press record, then play.',
    'اینسرت‌های میکسر را با ورودی آرم کنید تا هم‌زمان روی چند ترک صدا ضبط شود؛ چند کانال را انتخاب کنید تا MIDI در همه ضبط شود. '
        'ضبط را بزنید و پخش کنید.',
  ),
  HelpTopic(
    'export',
    ['export', 'stems export', 'dawproject', 'خروجی', 'اکسپورت'],
    'File › Export audio renders the mix and stems (WAV, FLAC, MP3, OGG). Export MIDI writes the notes. "Export for other '
        'programs" writes a .dawproject file with tracks, notes, audio and markers.',
    'فایل › خروجی صدا، میکس و استم‌ها را رندر می‌کند (WAV، FLAC، MP3، OGG). خروجی MIDI نت‌ها را می‌نویسد. «خروجی برای برنامه‌های '
        'دیگر» یک فایل ‎.dawproject‎ با ترک‌ها، نت‌ها، صدا و مارکرها می‌سازد.',
  ),
  HelpTopic(
    'presets',
    ['preset', 'synth', 'instrument', 'پریست', 'سینت', 'ساز'],
    'Add channel › Trio or Orbit lists over 300 factory patches by family (bass, lead, pad, keys…). In the instrument '
        'window the preset menu changes the sound; turning any knob makes it your own.',
    'افزودن کانال › Trio یا Orbit بیش از ۳۰۰ صدای کارخانه را به تفکیک خانواده (بیس، لید، پد، کلاویه…) دارد. در پنجره‌ی ساز، منوی '
        'پریست صدا را عوض می‌کند؛ چرخاندن هر پیچ آن را مال شما می‌کند.',
  ),
  HelpTopic(
    'undo',
    ['undo', 'redo', 'واگرد', 'بازگرد'],
    'Every change is one undo step (Ctrl+Z, Ctrl+Y) with no limit; Edit › History jumps to any point.',
    'هر تغییر یک گام واگرد است (Ctrl+Z و Ctrl+Y) بدون محدودیت؛ ویرایش › تاریخچه به هر نقطه می‌پرد.',
  ),
];

/// The topic [text] asks about, if any.
HelpTopic? helpFor(String text) {
  final t = text.toLowerCase().replaceAll('‌', ' ');
  HelpTopic? best;
  var score = 0;
  for (final h in helpTopics) {
    var s = 0;
    for (final w in h.words) {
      if (t.contains(w.replaceAll('‌', ' '))) s += w.length;
    }
    if (s > score) {
      score = s;
      best = h;
    }
  }
  return best;
}
