// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Persian (`fa`).
class L10nFa extends L10n {
  L10nFa([String locale = 'fa']) : super(locale);

  @override
  String get appTitle => 'Music Maker 6';

  @override
  String get menuFile => 'فایل';

  @override
  String get menuEdit => 'ویرایش';

  @override
  String get menuView => 'نما';

  @override
  String get menuOptions => 'گزینه‌ها';

  @override
  String get menuHelp => 'راهنما';

  @override
  String get menuSettings => 'تنظیمات…';

  @override
  String get menuAbout => 'درباره Music Maker 6';

  @override
  String get menuDesignBoard => 'تابلوی طراحی (دیباگ)';

  @override
  String get menuExit => 'خروج';

  @override
  String get menuResetLayout => 'بازنشانی چیدمان پنل‌ها';

  @override
  String get panelChannelRack => 'ردیف کانال‌ها';

  @override
  String get panelPianoRoll => 'پیانو رول';

  @override
  String get panelPlaylist => 'پلی‌لیست';

  @override
  String get panelMixer => 'میکسر';

  @override
  String get panelBrowser => 'مرورگر';

  @override
  String panelBuiltInStage(String stage) {
    return 'این ویرایشگر در مرحلهٔ $stage نقشهٔ کار ساخته می‌شود.';
  }

  @override
  String get panelMaximize => 'بزرگ کردن';

  @override
  String get panelRestore => 'اندازهٔ قبلی';

  @override
  String get panelFloat => 'شناور کردن';

  @override
  String get panelDock => 'برگرداندن به جای خود';

  @override
  String get panelClose => 'بستن پنل';

  @override
  String panelToggleHint(String panel, String key) {
    return 'نمایش یا پنهان کردن $panel ($key)';
  }

  @override
  String get transportPlay => 'پخش';

  @override
  String get transportStop => 'توقف';

  @override
  String get transportRecord => 'ضبط';

  @override
  String get transportPattern => 'الگو';

  @override
  String get transportSong => 'آهنگ';

  @override
  String get transportModeHint => 'حالت الگو فقط الگوی فعلی را پخش می‌کند؛ حالت آهنگ کل پلی‌لیست را.';

  @override
  String get transportPlayHint => 'شروع یا مکث پخش (Space).';

  @override
  String get transportStopHint => 'توقف و برگشت به ابتدا.';

  @override
  String get transportRecordHint => 'آماده‌سازی ضبط. با شروع پخش، نت‌ها، اتوماسیون و صدا ضبط می‌شوند.';

  @override
  String get transportTempo => 'تمپو';

  @override
  String get transportTempoHint =>
      'تمپو بر حسب BPM، از ۲۰ تا ۴۰۰. عمودی بکشید؛ با Shift دقیق‌تر؛ دو بار کلیک برای ۱۳۰.';

  @override
  String get transportTap => 'ضرب';

  @override
  String get transportTapHint => 'دست‌کم دو بار هم‌ضرب بزنید تا تمپو تنظیم شود.';

  @override
  String get transportTimeHint => 'موقعیت پخش. برای جابه‌جایی بین میزان:ضرب:تیک و دقیقه:ثانیه کلیک کنید.';

  @override
  String get transportSignature => 'میزان‌نما';

  @override
  String get transportSignatureHint => 'میزان‌نما. برای تغییر، روی عدد بالا یا پایین کلیک کنید.';

  @override
  String get transportMetronome => 'مترونوم';

  @override
  String get transportMetronomeHint => 'صدای مترونوم هنگام پخش و ضبط.';

  @override
  String get transportCountIn => 'شمارش';

  @override
  String get transportCountInHint => 'پیش از شروع ضبط، یک میزان شمارش می‌شود.';

  @override
  String get transportLoop => 'حلقه';

  @override
  String get transportLoopHint => 'تکرار محدودهٔ انتخاب‌شده.';

  @override
  String get transportCpu => 'پردازنده';

  @override
  String get transportCpuHint =>
      'سهمی از مهلت پردازش صدا که موتور مصرف می‌کند. با راه افتادن موتور در مرحلهٔ ۱ فعال می‌شود.';

  @override
  String get transportMemory => 'حافظه';

  @override
  String get transportMemoryHint => 'حافظه‌ای که Music Maker 6 مصرف می‌کند.';

  @override
  String get transportThemeHint => 'جابه‌جایی بین تم تیره و روشن.';

  @override
  String get transportSettingsHint => 'باز کردن تنظیمات.';

  @override
  String get hintIdle => 'نشانگر را روی هر کنترل ببرید تا کارش را ببینید.';

  @override
  String get settingsTitle => 'تنظیمات';

  @override
  String get settingsSectionGeneral => 'عمومی';

  @override
  String get settingsSectionAppearance => 'ظاهر';

  @override
  String get settingsSectionAudio => 'صدا';

  @override
  String get settingsSectionNarration => 'VoiceStudio';

  @override
  String get settingsLanguage => 'زبان';

  @override
  String get settingsLanguageHint => 'زبان رابط برنامه. تغییر بلافاصله اعمال می‌شود.';

  @override
  String get settingsTheme => 'تم';

  @override
  String get settingsThemeDark => 'تیره';

  @override
  String get settingsThemeLight => 'روشن';

  @override
  String get settingsThemeSystem => 'مطابق سیستم';

  @override
  String get settingsScale => 'بزرگ‌نمایی رابط';

  @override
  String get settingsScaleHint => 'کل رابط را از ۸۰ تا ۱۵۰ درصد بزرگ یا کوچک می‌کند.';

  @override
  String get settingsDisplayDigits => 'ارقام نمایشگرهای زمان';

  @override
  String get settingsDisplayDigitsHint => 'فقط در رابط فارسی: نمایشگرهای نوار انتقال و زمان با ارقام فارسی یا لاتین.';

  @override
  String get settingsDigitsPersian => 'فارسی';

  @override
  String get settingsDigitsLatin => 'لاتین';

  @override
  String get settingsAudioLater => 'انتخاب کارت صدا همراه با موتور صدا در مرحلهٔ ۱ اضافه می‌شود.';

  @override
  String get settingsNarrationLater => 'اتصال به VoiceStudio در مرحلهٔ ۷ اضافه می‌شود.';

  @override
  String get settingsClose => 'بستن';

  @override
  String get aboutTitle => 'درباره';

  @override
  String aboutVersion(String version) {
    return 'نسخهٔ $version';
  }

  @override
  String get aboutDeveloper => 'برنامه‌نویس';

  @override
  String get aboutEmail => 'ایمیل';

  @override
  String get aboutWebsite => 'وب‌سایت';

  @override
  String get aboutEngine => 'موتور صدا';

  @override
  String aboutEngineValue(String name, String version, String ppq) {
    return '$name $version · $ppq PPQ';
  }

  @override
  String get aboutEngineUnavailable => 'بارگذاری نشده';

  @override
  String get aboutLicenses => 'مجوزهای متن‌باز';

  @override
  String get aboutVoiceStudioCredit =>
      'بخش صدای گوینده می‌تواند از VoiceStudio استفاده کند؛ پروژه‌ای متن‌باز و مستقل از سازندگان خودش. Music Maker 6 هیچ وابستگی یا تأییدیه‌ای از آن ندارد.';

  @override
  String get aboutVoiceStudioLink => 'VoiceStudio در GitHub';

  @override
  String get aboutCopyright => '© ۲۰۲۶ 6arshid. همهٔ حقوق محفوظ است.';

  @override
  String get boardTitle => 'تابلوی طراحی';

  @override
  String get boardColors => 'توکن‌های رنگ';

  @override
  String get boardType => 'تایپوگرافی';

  @override
  String get boardControls => 'کنترل‌ها';

  @override
  String get boardIcons => 'آیکون‌ها';

  @override
  String get boardMeters => 'میترها و نمایشگرها';

  @override
  String get boardPalette => 'پالت کانال‌ها';

  @override
  String get boardSample => 'تمپو، میکسر و الگو';

  @override
  String get langEnglish => 'English';

  @override
  String get langPersian => 'فارسی';
}
