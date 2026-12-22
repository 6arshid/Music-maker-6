// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Persian (`fa`).
class L10nFa extends L10n {
  L10nFa([String locale = 'fa']) : super(locale);

  @override
  String get appTitle => 'Edner records 6';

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
  String get menuAbout => 'درباره Edner records 6';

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
  String panelToggleHint(String panel) {
    return 'نمایش یا پنهان کردن $panel.';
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
  String get transportPlayHint => 'شروع یا مکث پخش.';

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
  String get transportCpuHint => 'سهمی از مهلت پردازش صدا که موتور مصرف می‌کند. بالای ۱۰۰٪ صدا قطع می‌شود.';

  @override
  String get transportMemory => 'حافظه';

  @override
  String get transportMemoryHint => 'حافظه‌ای که Edner records 6 مصرف می‌کند.';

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
  String get settingsSectionNarration => 'صدای گوینده';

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
  String get aboutThanks => 'سپاس ویژه از Edner Magby برای حمایت از این نرم‌افزار.';

  @override
  String get aboutContribute =>
      'Edner records 6 متن‌باز است. اگر دوست دارید در توسعهٔ آن سهیم باشید، می‌توانید در این مخزن با ما همکاری کنید:';

  @override
  String get aboutVoiceStudioCredit =>
      'بخش صدای گوینده می‌تواند از VoiceStudio استفاده کند؛ پروژه‌ای متن‌باز و مستقل از سازندگان خودش. Edner records 6 هیچ وابستگی یا تأییدیه‌ای از آن ندارد.';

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

  @override
  String get menuNewProject => 'پروژهٔ جدید';

  @override
  String get menuUndo => 'واگرد';

  @override
  String get menuRedo => 'از نو';

  @override
  String menuUndoWhat(String what) {
    return 'واگرد: $what';
  }

  @override
  String menuRedoWhat(String what) {
    return 'از نو: $what';
  }

  @override
  String get dialogOk => 'تأیید';

  @override
  String get dialogCancel => 'انصراف';

  @override
  String get transportMasterMeterHint => 'سطح خروجی مستر (پیک، RMS و نگه‌داشت پیک).';

  @override
  String get audioDevice => 'دستگاه خروجی';

  @override
  String get audioDeviceHint => 'کارت صدا یا خروجی‌ای که موتور از آن پخش می‌کند (WASAPI).';

  @override
  String get audioSystemDefault => 'پیش‌فرض سیستم';

  @override
  String get audioBufferSize => 'اندازهٔ بافر';

  @override
  String get audioBufferSizeHint => 'بافر کوچک‌تر تأخیر را کم می‌کند ولی پردازنده را بیشتر درگیر می‌کند.';

  @override
  String get audioBufferDefault => 'پیش‌فرض';

  @override
  String get audioStatus => 'وضعیت';

  @override
  String get audioStarting => 'در حال راه‌اندازی…';

  @override
  String get audioEngineMissing => 'موتور صدا بارگذاری نشده';

  @override
  String audioRunning(String device, String rate, String latency) {
    return '$device · $rate هرتز · $latency';
  }

  @override
  String get audioStopped => 'متوقف';

  @override
  String get audioRestart => 'راه‌اندازی دوباره';

  @override
  String get audioStart => 'شروع';

  @override
  String audioError(String error) {
    return 'خطای دستگاه: $error';
  }

  @override
  String patternName(int n) {
    return 'الگو $n';
  }

  @override
  String patternCopyName(String name) {
    return '$name (کپی)';
  }

  @override
  String channelCopyName(String name) {
    return '$name (کپی)';
  }

  @override
  String get histSteps => 'ویرایش گام‌ها';

  @override
  String get histStepGraph => 'ویرایش مقدار گام‌ها';

  @override
  String get histChannelParam => 'تغییر تنظیمات کانال';

  @override
  String get histRenameChannel => 'تغییر نام کانال';

  @override
  String get histChannelColor => 'تغییر رنگ کانال';

  @override
  String get histChannelGroup => 'تغییر گروه کانال';

  @override
  String get histChannelSample => 'تغییر نمونهٔ صدا';

  @override
  String get histAddChannel => 'افزودن کانال';

  @override
  String get histCloneChannel => 'همسان‌سازی کانال';

  @override
  String get histDeleteChannel => 'حذف کانال';

  @override
  String get histMoveChannel => 'جابه‌جایی کانال';

  @override
  String get histFill => 'پر کردن گام‌ها';

  @override
  String get histClear => 'پاک کردن گام‌ها';

  @override
  String get histShift => 'جابه‌جایی گام‌ها';

  @override
  String get histAddPattern => 'افزودن الگو';

  @override
  String get histClonePattern => 'همسان‌سازی الگو';

  @override
  String get histDeletePattern => 'حذف الگو';

  @override
  String get histRenamePattern => 'تغییر نام الگو';

  @override
  String get histPatternLength => 'تغییر طول الگو';

  @override
  String get histSwing => 'تغییر سوئینگ';

  @override
  String get soundKick => 'کیک';

  @override
  String get soundKickPunch => 'کیک ضربه‌ای';

  @override
  String get soundSnare => 'اسنیر';

  @override
  String get soundClap => 'کلپ';

  @override
  String get soundRim => 'ریم';

  @override
  String get soundHatClosed => 'های‌هت بسته';

  @override
  String get soundHatOpen => 'های‌هت باز';

  @override
  String get soundShaker => 'شیکر';

  @override
  String get soundTomLow => 'تام بم';

  @override
  String get soundTomMid => 'تام میانی';

  @override
  String get soundTomHigh => 'تام زیر';

  @override
  String get soundCowbell => 'کاوبل';

  @override
  String get soundCrash => 'کرش';

  @override
  String get soundSubBass => 'ساب‌بیس';

  @override
  String get soundPluck => 'پلاک';

  @override
  String get rackEmpty => 'هنوز کانالی نیست. با «+ کانال» یکی اضافه کنید.';

  @override
  String get rackPatternHint => 'الگوی فعلی. ردیف کانال‌ها همین الگو را ویرایش و پخش می‌کند.';

  @override
  String get rackPrevPattern => 'الگوی قبلی';

  @override
  String get rackNextPattern => 'الگوی بعدی';

  @override
  String get rackAddPattern => 'الگوی جدید';

  @override
  String get rackPatternMenu => 'گزینه‌های الگو';

  @override
  String get rackRenamePattern => 'تغییر نام الگو…';

  @override
  String get rackClonePattern => 'همسان‌سازی الگو';

  @override
  String get rackDeletePattern => 'حذف الگو';

  @override
  String get rackSteps => 'گام';

  @override
  String get rackStepsHint => 'طول الگو بر حسب گام شانزدهم (اسکرول یا − / +).';

  @override
  String get rackSwing => 'سوئینگ';

  @override
  String get rackSwingHint => 'هر شانزدهمِ دوم را برای حس شافل عقب می‌اندازد.';

  @override
  String get rackGraphVelocity => 'قدرت';

  @override
  String get rackGraphPan => 'پن';

  @override
  String get rackGraphPitch => 'زیر و بمی';

  @override
  String get rackGraphHint => 'نمودار گام را باز می‌کند تا قدرت، پن یا زیر و بمی هر گام را بکشید.';

  @override
  String get rackGroupAll => 'همهٔ کانال‌ها';

  @override
  String get rackGroupHint => 'فقط کانال‌های یک گروه را نشان می‌دهد.';

  @override
  String get rackAddChannel => 'کانال';

  @override
  String get rackAddChannelHint => 'افزودن کانال با صدای داخلی یا فایل صوتی.';

  @override
  String get rackLoadFile => 'بارگذاری فایل صوتی…';

  @override
  String get rackBuiltinSounds => 'صداهای داخلی';

  @override
  String get rackMuteHint => 'کلیک برای بی‌صدا کردن، کلیک راست برای تک‌نوازی.';

  @override
  String get rackPanHint => 'پن کانال. بکشید، Shift برای دقت بیشتر، دوبار کلیک برای وسط.';

  @override
  String get rackVolumeHint => 'حجم صدای کانال. بکشید، Shift برای دقت بیشتر، دوبار کلیک برای بازنشانی.';

  @override
  String get rackInsertHint => 'اینسرت میکسری که کانال به آن می‌رود. بکشید یا اسکرول کنید؛ — یعنی مستر.';

  @override
  String get rackNameHint =>
      'فشار دهید تا بشنوید و انتخاب شود. Ctrl+کلیک به انتخاب می‌افزاید، دوبار کلیک تنظیمات، کلیک راست گزینه‌ها.';

  @override
  String get rackStepsGridHint => 'کلیک برای روشن/خاموش کردن گام، کشیدن برای نقاشی، کشیدن با کلیک راست برای پاک کردن.';

  @override
  String rackLoadFailed(String file, String error) {
    return 'بارگذاری «$file» ممکن نشد: $error';
  }

  @override
  String get chSettings => 'تنظیمات کانال…';

  @override
  String get chRename => 'تغییر نام…';

  @override
  String get chColor => 'رنگ';

  @override
  String get chGroup => 'گروه';

  @override
  String get chGroupNone => 'بدون گروه';

  @override
  String get chGroupNew => 'گروه جدید…';

  @override
  String get chFill => 'پر کردن گام‌ها';

  @override
  String get chShiftLeft => 'جابه‌جایی گام‌ها به چپ';

  @override
  String get chShiftRight => 'جابه‌جایی گام‌ها به راست';

  @override
  String get chClear => 'پاک کردن گام‌ها';

  @override
  String get chReplaceSample => 'جایگزینی نمونه';

  @override
  String get chAddAfter => 'افزودن کانال زیر این';

  @override
  String get chClone => 'همسان‌سازی';

  @override
  String get chMoveUp => 'بالا بردن';

  @override
  String get chMoveDown => 'پایین بردن';

  @override
  String get chDelete => 'حذف';

  @override
  String chColorN(int n) {
    return 'رنگ $n';
  }

  @override
  String chFillEvery(int n) {
    return 'هر $n گام';
  }

  @override
  String chDeleteN(int n) {
    return 'حذف $n کانال';
  }

  @override
  String get csSample => 'نمونهٔ صدا';

  @override
  String get csPlayback => 'پخش و پوش';

  @override
  String get csFilter => 'فیلتر';

  @override
  String get csMix => 'میکس';

  @override
  String get csOneShot => 'یک‌ضرب';

  @override
  String get csOneShotHint => 'کل نمونه را مستقل از طول نت پخش می‌کند (درام).';

  @override
  String get csLoop => 'حلقه';

  @override
  String get csLoopHint => 'تا وقتی نت نگه داشته شده، نمونه تکرار می‌شود.';

  @override
  String get csReverse => 'وارونه';

  @override
  String get csRootKey => 'نت پایه';

  @override
  String get csRootKeyHint => 'نتی که نمونه در آن با زیر و بمی اصلی پخش می‌شود.';

  @override
  String get csPitch => 'زیر و بمی';

  @override
  String get csAttack => 'حمله';

  @override
  String get csDecay => 'افت';

  @override
  String get csSustain => 'نگه‌داشت';

  @override
  String get csRelease => 'رهایی';

  @override
  String get csCutoff => 'فرکانس قطع';

  @override
  String get csResonance => 'رزونانس';

  @override
  String get csVolume => 'حجم';

  @override
  String get csPan => 'پن';

  @override
  String get csInsert => 'اینسرت';

  @override
  String get csNoSample => 'بدون نمونه';

  @override
  String get filterOff => 'خاموش';

  @override
  String get filterLp => 'پایین‌گذر';

  @override
  String get filterHp => 'بالاگذر';

  @override
  String get filterBp => 'میان‌گذر';

  @override
  String get filterNotch => 'ناچ';

  @override
  String get graphVelocity => 'قدرت';

  @override
  String get graphPan => 'پن';

  @override
  String get graphPitch => 'زیر و بمی';

  @override
  String get graphHint => 'روی ستون‌ها بکشید تا مقدار بدهید.';

  @override
  String csMissing(String id) {
    return 'نمونه پیدا نشد: $id';
  }

  @override
  String csSampleInfo(String rate, String channels, String seconds) {
    return '$rate هرتز · $channels کانال · $seconds ثانیه';
  }

  @override
  String get hintAudioOff => 'صدا خاموش است — تنظیمات';

  @override
  String get hintAudioStatus => 'موتور صدا و دستگاه خروجی. برای تنظیمات صدا کلیک کنید.';

  @override
  String get chPianoRoll => 'پیانو رول';

  @override
  String get histInstrument => 'تغییر ساز';

  @override
  String get histNotes => 'ویرایش نت‌ها';

  @override
  String get histRecord => 'ضبط نت‌ها';

  @override
  String get instEdited => 'ویرایش‌شده';

  @override
  String get instSampler => 'سمپلر';

  @override
  String get instTrio => 'سینت Trio';

  @override
  String get instOrbit => 'سینت FM Orbit';

  @override
  String get instKit => 'درام Kitbox';

  @override
  String get instSoundFont => 'پخش‌کننده SoundFont';

  @override
  String get instSoundFontLoad => 'پخش‌کننده SoundFont…';

  @override
  String get instPreset => 'پیش‌تنظیم';

  @override
  String get instPresetHint => 'صداهای کارخانه. با چرخاندن هر پیچ، صدا مال شما می‌شود.';

  @override
  String get kitChoke => 'گروه قطع';

  @override
  String get kitChokeHint => 'پدهای یک گروه همدیگر را قطع می‌کنند (های‌هت بسته، باز را خاموش می‌کند).';

  @override
  String get kitChokeNone => 'هیچ';

  @override
  String get kitClearPad => 'خالی کردن پد';

  @override
  String get kitEmpty => 'خالی';

  @override
  String get kitSoundHint => 'صدای پد انتخاب‌شده.';

  @override
  String kitPad(String number, String key) {
    return 'پد $number · $key';
  }

  @override
  String get lfoOff => 'خاموش';

  @override
  String get lfoPitch => 'زیر و بمی';

  @override
  String get lfoCutoff => 'کات‌آف';

  @override
  String get lfoAmp => 'بلندی';

  @override
  String get lfoPan => 'پن';

  @override
  String get orbitAlgorithm => 'الگوریتم';

  @override
  String get orbitFeedback => 'فیدبک';

  @override
  String get orbitRatio => 'نسبت';

  @override
  String orbitCarrier(int n) {
    return 'اپراتور $n · حامل';
  }

  @override
  String orbitModulator(int n) {
    return 'اپراتور $n · مدولاتور';
  }

  @override
  String get paramAmount => 'مقدار';

  @override
  String get paramDetune => 'دیتیون';

  @override
  String get paramEnvAmount => 'مقدار پوش';

  @override
  String get paramFine => 'ریز';

  @override
  String get paramGain => 'گین';

  @override
  String get paramGlide => 'گلاید';

  @override
  String get paramKeyTrack => 'ردگیری نت';

  @override
  String get paramLevel => 'سطح';

  @override
  String get paramOctave => 'اکتاو';

  @override
  String get paramPulseWidth => 'پهنای پالس';

  @override
  String get paramRate => 'سرعت';

  @override
  String get paramSemi => 'نیم‌پرده';

  @override
  String get paramSpread => 'پهنا';

  @override
  String get paramTune => 'کوک';

  @override
  String get paramVelocity => 'شدت';

  @override
  String get paramVoices => 'صداها';

  @override
  String trioOsc(int n) {
    return 'اسیلاتور $n';
  }

  @override
  String trioLfo(int n) {
    return 'LFO $n';
  }

  @override
  String get trioUnison => 'یونیسون';

  @override
  String get trioFilterEnv => 'پوش فیلتر';

  @override
  String get trioAmpEnv => 'پوش بلندی';

  @override
  String get trioOutput => 'خروجی';

  @override
  String get waveSine => 'سینوسی';

  @override
  String get waveSaw => 'اره‌ای';

  @override
  String get waveSquare => 'مربعی';

  @override
  String get waveTriangle => 'مثلثی';

  @override
  String get waveNoise => 'نویز';

  @override
  String get waveSampleHold => 'S&H';

  @override
  String get prNoChannel => 'برای نوشتن نت یک کانال اضافه کنید.';

  @override
  String get prTargetHint => 'کانالی که ویرایش می‌شود. MIDI و صفحه‌کلید هم همین را می‌نوازند.';

  @override
  String get prToolDraw => 'رسم';

  @override
  String get prToolPaint => 'نقاشی';

  @override
  String get prToolSelect => 'انتخاب';

  @override
  String get prToolErase => 'پاک‌کن';

  @override
  String get prToolHint =>
      'رسم: کلیک اضافه می‌کند، کشیدن جابه‌جا می‌کند، لبهٔ راست طول را تغییر می‌دهد. راست‌کلیک حذف. Ctrl+کشیدن انتخاب.';

  @override
  String get prSnapHint => 'شبکهٔ چسبندگی برای رسم و جابه‌جایی نت‌ها.';

  @override
  String get prSlide => 'اسلاید';

  @override
  String get prSlideHint => 'نت‌های جدید صدای در حال پخش را به زیر و بمی خود می‌لغزانند.';

  @override
  String get prChordHint => 'مُهر آکورد: هر کلیک یک آکورد کامل می‌نویسد.';

  @override
  String get prChordOff => 'تک‌نت';

  @override
  String get prScaleHint => 'نت‌های یک گام را برجسته می‌کند.';

  @override
  String get prGhosts => 'سایه‌ها';

  @override
  String get prGhostsHint => 'نت‌های کانال‌های دیگر این الگو را کم‌رنگ نشان می‌دهد.';

  @override
  String get prTools => 'ابزارها';

  @override
  String get prToolsHint => 'روی نت‌های انتخاب‌شده (یا همه) کار می‌کند.';

  @override
  String get prZoomIn => 'بزرگ‌نمایی (Ctrl+چرخ)';

  @override
  String get prZoomOut => 'کوچک‌نمایی (Ctrl+چرخ)';

  @override
  String get prTypingKeys => 'صفحه‌کلید پیانو';

  @override
  String get prTypingKeysHint => 'نواختن کانال با صفحه‌کلید: ردیف Z تا M و Q تا U؛ [ و ] اکتاو را عوض می‌کنند.';

  @override
  String prOctave(int n) {
    return 'اکتاو $n';
  }

  @override
  String get prQuantize => 'کوانتایز';

  @override
  String get prQuantizeEnds => 'کوانتایز شروع و طول';

  @override
  String get prQuantizeHalf => 'کوانتایز ۵۰٪';

  @override
  String get prHumanize => 'انسانی‌سازی';

  @override
  String get prStrumUp => 'استروم رو به بالا';

  @override
  String get prStrumDown => 'استروم رو به پایین';

  @override
  String get prArpeggiate => 'آرپژ';

  @override
  String get prArpUp => 'بالارونده';

  @override
  String get prArpDown => 'پایین‌رونده';

  @override
  String get prArpUpDown => 'بالا و پایین';

  @override
  String get prArpRandom => 'تصادفی';

  @override
  String get prLegato => 'لگاتو';

  @override
  String get prOctaveUp => 'یک اکتاو بالا';

  @override
  String get prOctaveDown => 'یک اکتاو پایین';

  @override
  String get prTranspose => 'جابه‌جایی زیر و بمی';

  @override
  String get prToggleSlide => 'اسلاید روشن/خاموش';

  @override
  String get prSelectAll => 'انتخاب همه';

  @override
  String get prDeleteSelection => 'حذف انتخاب‌شده‌ها';

  @override
  String get prDeleteNotes => 'حذف نت‌ها';

  @override
  String get prDrawNotes => 'رسم نت';

  @override
  String get prMoveNotes => 'جابه‌جایی نت‌ها';

  @override
  String get prResizeNotes => 'تغییر طول نت‌ها';

  @override
  String get prDuplicate => 'تکثیر نت‌ها';

  @override
  String get prEditLane => 'ویرایش مقدار نت‌ها';

  @override
  String get prLaneVelocity => 'شدت';

  @override
  String get prLanePan => 'پن';

  @override
  String get rackMiniRollHint => 'نت‌های پیانو رول. برای ویرایش کلیک کنید.';

  @override
  String get scaleChromatic => 'بدون گام';

  @override
  String get scaleMajor => 'ماژور';

  @override
  String get scaleMinor => 'مینور';

  @override
  String get scaleHarmonicMinor => 'مینور هارمونیک';

  @override
  String get scaleDorian => 'دورین';

  @override
  String get scalePhrygian => 'فریژین';

  @override
  String get scaleLydian => 'لیدین';

  @override
  String get scaleMixolydian => 'میکسولیدین';

  @override
  String get scaleMajorPenta => 'پنتاتونیک ماژور';

  @override
  String get scaleMinorPenta => 'پنتاتونیک مینور';

  @override
  String get scaleBlues => 'بلوز';

  @override
  String get sfLoad => 'بارگذاری SoundFont…';

  @override
  String sfLoadFailed(String file, String error) {
    return 'بارگذاری «$file» ممکن نشد: $error';
  }

  @override
  String get sfNone => 'هیچ SoundFontی بارگذاری نشده';

  @override
  String sfPresets(String count) {
    return 'پیش‌تنظیم‌ها ($count)';
  }

  @override
  String get sfLicenseNote => 'فایل‌های SoundFont مال خود شماست؛ پیش از انتشار، مجوز هر فونت را بررسی کنید.';

  @override
  String get snapNone => 'بدون چسبندگی';

  @override
  String get snapBar => 'میزان';

  @override
  String get snapBeat => 'ضرب';

  @override
  String get snapHalfBeat => '۱/۲ ضرب';

  @override
  String get snapStep => 'گام';

  @override
  String get snapHalfStep => '۱/۲ گام';

  @override
  String get snapTripletBeat => '۱/۳ ضرب';

  @override
  String get snapTripletStep => '۱/۶ ضرب';

  @override
  String get midiInput => 'ورودی MIDI';

  @override
  String get midiInputHint => 'نت‌ها روی کانال انتخاب‌شده در ردیف کانال‌ها نواخته و هنگام ضبط، ضبط می‌شوند.';

  @override
  String get midiNone => 'هیچ';

  @override
  String get midiRefresh => 'تازه‌سازی';

  @override
  String midiOpen(String name) {
    return 'در حال دریافت از $name';
  }

  @override
  String get midiClosed => 'ورودی باز نیست';

  @override
  String get midiNoDevices => 'دستگاه MIDI پیدا نشد';

  @override
  String midiError(String error) {
    return 'خطای MIDI: $error';
  }

  @override
  String get histAddTrack => 'افزودن ترک';

  @override
  String get histDeleteTrack => 'حذف ترک';

  @override
  String get histRenameTrack => 'تغییر نام ترک';

  @override
  String get histTrackColor => 'تغییر رنگ ترک';

  @override
  String get histTrackSettings => 'تغییر تنظیمات ترک';

  @override
  String get histMoveTrack => 'جابه‌جایی ترک';

  @override
  String get histAddClips => 'افزودن کلیپ';

  @override
  String get histPaintClips => 'نقاشی کلیپ‌ها';

  @override
  String get histMoveClips => 'جابه‌جایی کلیپ‌ها';

  @override
  String get histCopyClips => 'کپی کلیپ‌ها';

  @override
  String get histResizeClips => 'تغییر طول کلیپ‌ها';

  @override
  String get histStretchClips => 'کشش زمانی صدا';

  @override
  String get histFadeClips => 'تغییر فید';

  @override
  String get histDeleteClips => 'حذف کلیپ‌ها';

  @override
  String get histSplitClips => 'برش کلیپ‌ها';

  @override
  String get histDuplicateClips => 'تکثیر کلیپ‌ها';

  @override
  String get histMakeUnique => 'یکتا کردن کلیپ';

  @override
  String get histClipColor => 'تغییر رنگ کلیپ';

  @override
  String get histMuteClips => 'بی‌صدا کردن کلیپ‌ها';

  @override
  String get histClipSettings => 'تغییر تنظیمات کلیپ';

  @override
  String get histAddMarker => 'افزودن نشانگر';

  @override
  String get histRenameMarker => 'تغییر نام نشانگر';

  @override
  String get histMoveMarker => 'جابه‌جایی نشانگر';

  @override
  String get histDeleteMarker => 'حذف نشانگر';

  @override
  String get histLoopRange => 'تعیین محدودهٔ حلقه';

  @override
  String trackName(int n) {
    return 'ترک $n';
  }

  @override
  String markerName(int n) {
    return 'نشانگر $n';
  }

  @override
  String get plToolDraw => 'رسم';

  @override
  String get plToolPaint => 'نقاشی';

  @override
  String get plToolSelect => 'انتخاب';

  @override
  String get plToolSlice => 'برش';

  @override
  String get plToolErase => 'پاک‌کن';

  @override
  String get plToolHint =>
      'رسم: کلیک منبع را می‌گذارد، کشیدن جابه‌جا می‌کند (با Shift کپی)، لبه‌ها طول را تغییر می‌دهند، Alt + لبهٔ راست صدا را می‌کشد. نقاشی: با کشیدن تکرار می‌شود. برش: کلیک کلیپ را می‌بُرد. راست‌کلیک منوی کلیپ را باز می‌کند.';

  @override
  String get plSnapHint => 'شبکه برای گذاشتن، جابه‌جایی و برش کلیپ‌ها.';

  @override
  String get plSourceHint => 'چیزی که کلیک روی ترک می‌گذارد: یک الگو یا یک فایل صوتی.';

  @override
  String get plSourcePatterns => 'الگوها';

  @override
  String get plSourceAudio => 'فایل‌های صوتی';

  @override
  String get plImportAudio => 'وارد کردن فایل صوتی…';

  @override
  String get plAddTrack => 'ترک';

  @override
  String get plAddTrackHint => 'افزودن یک ترک به پایین پلی‌لیست.';

  @override
  String get plAddMarker => 'نشانگر';

  @override
  String get plAddMarkerHint => 'افزودن نشانگر در موقعیت پخش.';

  @override
  String get plFollow => 'دنبال کردن';

  @override
  String get plFollowHint => 'نما همراه موقعیت پخش جابه‌جا شود.';

  @override
  String get plRulerHint =>
      'کلیک: پخش از این نقطه در حالت آهنگ. کشیدن: تعیین محدودهٔ حلقه. راست‌کلیک: نشانگرها و حلقه.';

  @override
  String get plClearLoop => 'پاک کردن محدودهٔ حلقه';

  @override
  String get plLoopSelection => 'حلقه روی کلیپ‌های انتخاب‌شده';

  @override
  String get plMarkerHere => 'افزودن نشانگر در اینجا';

  @override
  String get plMarkerRename => 'تغییر نام نشانگر…';

  @override
  String get plMarkerDelete => 'حذف نشانگر';

  @override
  String get plTrackMuteHint => 'بی‌صدا کردن این ترک.';

  @override
  String get plTrackSoloHint => 'تک‌نوازی این ترک (ترک‌های دیگر بی‌صدا می‌شوند).';

  @override
  String get plTrackHint => 'دو بار کلیک برای تغییر نام، راست‌کلیک برای گزینه‌ها.';

  @override
  String get plTrackRename => 'تغییر نام ترک…';

  @override
  String get plTrackColor => 'رنگ';

  @override
  String get plTrackInsert => 'درگاه میکسر (کلیپ‌های صوتی)';

  @override
  String get plInsertMaster => 'مستر';

  @override
  String get plTrackAddBelow => 'افزودن ترک در زیر';

  @override
  String get plTrackMoveUp => 'انتقال به بالا';

  @override
  String get plTrackMoveDown => 'انتقال به پایین';

  @override
  String get plTrackDelete => 'حذف ترک';

  @override
  String plTrackDeleteConfirm(String name, String count) {
    return '«$name» و $count کلیپ آن حذف شود؟';
  }

  @override
  String get plDelete => 'حذف';

  @override
  String get plClipProperties => 'ویژگی‌ها…';

  @override
  String get plClipOpenPattern => 'ویرایش الگو';

  @override
  String get plClipMakeUnique => 'یکتا کردن';

  @override
  String get plClipSplit => 'برش در این نقطه';

  @override
  String get plClipMute => 'بی‌صدا';

  @override
  String get plClipUnmute => 'صدادار';

  @override
  String get plClipColor => 'رنگ';

  @override
  String get plClipTrackColor => 'رنگ ترک';

  @override
  String get plClipDuplicate => 'تکثیر';

  @override
  String get plClipDelete => 'حذف';

  @override
  String get plSelectAll => 'انتخاب همه';

  @override
  String get plEmpty =>
      'یک الگو یا فایل صوتی را در نوار ابزار انتخاب کنید، سپس برای گذاشتن آن روی یک ترک کلیک کنید؛ یا صدایی را از مرورگر به اینجا بکشید.';

  @override
  String get plAudioTitle => 'کلیپ صوتی';

  @override
  String get plAudioFile => 'فایل';

  @override
  String get plAudioMissing => 'فایل صوتی پیدا نشد.';

  @override
  String get plAudioGain => 'بهره';

  @override
  String get plAudioFadeIn => 'فید ورود';

  @override
  String get plAudioFadeOut => 'فید خروج';

  @override
  String get plAudioPitch => 'زیر و بمی';

  @override
  String get plAudioMode => 'سرعت';

  @override
  String get plModeOff => 'اصلی';

  @override
  String get plModeResample => 'سرعت متغیر';

  @override
  String get plModeStretch => 'کشش زمانی';

  @override
  String get plModeHint =>
      'اصلی: با سرعت ضبط پخش می‌شود و تغییر زیر و بمی زمان‌بندی را عوض نمی‌کند. سرعت متغیر: سرعت و زیر و بمی با هم تغییر می‌کنند. کشش زمانی: نسبت زمان طول را تغییر می‌دهد، نه زیر و بمی را.';

  @override
  String get plAudioRatio => 'نسبت زمان';

  @override
  String get plAudioTempoLock => 'پیروی از تمپو';

  @override
  String get plAudioTempoLockHint =>
      'با تغییر تمپوی پروژه کلیپ کشیده می‌شود. تمپویی را که صدا با آن ضبط شده وارد کنید.';

  @override
  String get plAudioSourceBpm => 'تمپوی ضبط';

  @override
  String get plAudioNaturalLength => 'طول کامل';

  @override
  String get plAudioNaturalLengthHint => 'طول کلیپ برابر باقی‌ماندهٔ ضبط می‌شود.';

  @override
  String get plAudioReset => 'بازنشانی';

  @override
  String get plAudioRendering => 'در حال آماده‌سازی صدای کشیده…';

  @override
  String plAudioInfo(String rate, String channels, String secs) {
    return '$rate هرتز · $channels کانال · $secs ثانیه';
  }

  @override
  String get plUnitDb => 'dB';

  @override
  String get plUnitSemitones => 'نیم‌پرده';

  @override
  String get plUnitMs => 'ms';

  @override
  String get plUnitBpm => 'BPM';

  @override
  String get histMixerLevel => 'تغییر سطح میکسر';

  @override
  String get histMixerSwitch => 'تغییر کلید میکسر';

  @override
  String get histMixerRename => 'تغییر نام اینسرت';

  @override
  String get histMixerColor => 'تغییر رنگ اینسرت';

  @override
  String get histRouting => 'تغییر مسیردهی';

  @override
  String get histAddEffect => 'افزودن افکت';

  @override
  String get histRemoveEffect => 'حذف افکت';

  @override
  String get histMoveEffect => 'جابه‌جایی افکت';

  @override
  String get histEffectParam => 'تغییر تنظیم افکت';

  @override
  String get histEffectBypass => 'روشن یا خاموش کردن افکت';

  @override
  String get mixMaster => 'مستر';

  @override
  String mixInsertN(String n) {
    return 'اینسرت $n';
  }

  @override
  String mixInsertRange(String from, String to) {
    return 'اینسرت‌های $from تا $to';
  }

  @override
  String get mixFaderHint => 'فیدر. بکشید یا اسکرول کنید؛ Shift برای گام ریز؛ دوبار کلیک برای ۰ دسی‌بل.';

  @override
  String get mixPan => 'پن';

  @override
  String get mixWidth => 'پهنای استریو';

  @override
  String get mixMute => 'بی‌صدا';

  @override
  String get mixSolo => 'تک‌نوازی. با Ctrl کلیک، چند اینسرت با هم تک‌نواز می‌شوند.';

  @override
  String get mixInvert => 'وارونه‌سازی فاز';

  @override
  String get mixSelectHint => 'برای انتخاب کلیک کنید. دوبار کلیک برای تغییر نام. کلیک راست برای گزینه‌های بیشتر.';

  @override
  String mixRouteHint(String source, String target) {
    return 'ارسال $source به $target. کلیک راست: سایدچین، فقط همین مسیر.';
  }

  @override
  String mixRouteBlocked(String source, String target) {
    return '$target خودش به $source می‌رسد: این مسیر حلقه می‌سازد.';
  }

  @override
  String get mixSendLevel => 'سطح ارسال';

  @override
  String get mixSidechainTo => 'سایدچین به این اینسرت';

  @override
  String get mixAudioTo => 'ارسال صدا به این اینسرت';

  @override
  String get mixRouteOnly => 'فقط به این اینسرت بفرست';

  @override
  String get mixRemoveRoute => 'حذف مسیر';

  @override
  String get mixRename => 'تغییر نام…';

  @override
  String get mixRenameTitle => 'تغییر نام اینسرت';

  @override
  String get mixColor => 'رنگ';

  @override
  String get mixNoColor => 'بدون رنگ';

  @override
  String get mixEffects => 'افکت‌ها';

  @override
  String get mixSlotEmpty => 'خالی';

  @override
  String mixSlotHint(String n) {
    return 'جایگاه افکت $n. روی جای خالی کلیک کنید تا افکت اضافه شود؛ روی افکت کلیک کنید تا باز شود.';
  }

  @override
  String get mixAddEffect => 'افزودن افکت';

  @override
  String get mixReplaceEffect => 'جایگزینی با';

  @override
  String get mixRemoveEffect => 'حذف';

  @override
  String get mixMoveUp => 'انتقال به بالا';

  @override
  String get mixMoveDown => 'انتقال به پایین';

  @override
  String get mixOpenEditor => 'باز کردن ویرایشگر';

  @override
  String get mixResetEffect => 'بازگشت به پیش‌فرض';

  @override
  String get mixEffectPower => 'روشن / دور زدن';

  @override
  String get mixSlotMix => 'ترکیب جایگاه (خشک/خیس)';

  @override
  String get mixRouting => 'مسیردهی';

  @override
  String get mixSendsTo => 'ارسال به';

  @override
  String get mixReceivesFrom => 'دریافت از';

  @override
  String get mixNothing => 'هیچ';

  @override
  String get mixNotRouted => 'مسیری ندارد: این اینسرت شنیده نمی‌شود.';

  @override
  String get mixAddRoute => 'افزودن مسیر';

  @override
  String get mixSidechainTag => 'SC';

  @override
  String get mixSidechainShort => 'سایدچین';

  @override
  String get mixMasterNoRoutes => 'مستر به خروجی صدا می‌رود.';

  @override
  String get fxCatEqFilter => 'اکولایزر و فیلتر';

  @override
  String get fxCatDynamics => 'دینامیک';

  @override
  String get fxCatSpace => 'فضا';

  @override
  String get fxCatModulation => 'مدولاسیون';

  @override
  String get fxCatColor => 'رنگ صدا';

  @override
  String get fxCatStereo => 'استریو';

  @override
  String get fxCatAnalysis => 'آنالیز';

  @override
  String get fxOn => 'روشن';

  @override
  String get fxOff => 'خاموش';

  @override
  String get fxIn => 'ورودی';

  @override
  String get fxOut => 'خروجی';

  @override
  String get fxKey => 'کلید';

  @override
  String get fxGateOpen => 'باز';

  @override
  String get fxGateClosed => 'بسته';

  @override
  String get fxEqHint =>
      'نقطه را بکشید تا فرکانس و بهره تنظیم شود؛ چرخ ماوس Q را تغییر می‌دهد؛ دوبار کلیک باند را روشن یا خاموش می‌کند.';

  @override
  String fxBandN(String n) {
    return 'باند $n';
  }

  @override
  String get fxNoSidechain =>
      'ورودی سایدچین ندارد. روی دکمهٔ مسیر یک اینسرت دیگر کلیک راست کنید و «سایدچین به این اینسرت» را بزنید.';

  @override
  String fxSidechainFrom(String names) {
    return 'سایدچین از $names';
  }

  @override
  String get fxTunerNoPitch => 'نت واضحی نیست';

  @override
  String fxTunerCents(String cents) {
    return '$cents سنت';
  }

  @override
  String fxLatency(String n) {
    return '$n نمونه تأخیر اضافه می‌کند (اُوِرسمپلینگ).';
  }

  @override
  String fxWindowHint(String effect, String insert) {
    return '$effect روی $insert';
  }

  @override
  String get histAddAutomation => 'ساخت کلیپ اتوماسیون';

  @override
  String get histRecordAutomation => 'ضبط اتوماسیون';

  @override
  String get histEditAutomation => 'ویرایش اتوماسیون';

  @override
  String get histMidiControl => 'کنترل MIDI';

  @override
  String get histMidiLearn => 'اتصال کنترلر MIDI';

  @override
  String get histMidiForget => 'حذف اتصال MIDI';

  @override
  String get autoCreateClip => 'ساخت کلیپ اتوماسیون';

  @override
  String get autoMidiLearn => 'یادگیری MIDI';

  @override
  String autoMidiForget(String source) {
    return 'حذف اتصال MIDI ($source)';
  }

  @override
  String autoMidiCc(String number) {
    return 'CC $number';
  }

  @override
  String get autoMidiPitchBend => 'پیچ‌بند';

  @override
  String autoMidiLearning(String name) {
    return 'یادگیری MIDI: یک دکمه، فیدر یا چرخ روی دستگاه MIDI را حرکت دهید تا $name را کنترل کند.';
  }

  @override
  String get autoMidiCancel => 'لغو';

  @override
  String autoEditorTitle(String name) {
    return 'اتوماسیون · $name';
  }

  @override
  String get autoEditorHint => 'دوبار کلیک: نقطهٔ تازه. کشیدن: جابه‌جایی. کلیک راست روی نقطه: تغییر شکل منحنی یا حذف.';

  @override
  String get autoCurveLinear => 'خطی';

  @override
  String get autoCurveStep => 'پله‌ای';

  @override
  String get autoCurveSmooth => 'نرم';

  @override
  String get autoDeletePoint => 'حذف نقطه';

  @override
  String get autoTargetMissing => 'پارامتری که این کلیپ کنترل می‌کرد دیگر وجود ندارد.';

  @override
  String get playlistEditAutomation => 'ویرایش اتوماسیون…';

  @override
  String get recFilterHint => 'چه چیزی ضبط شود، و پانچ این/اوت.';

  @override
  String get recNotes => 'نت‌ها (حالت الگو)';

  @override
  String get recAutomation => 'اتوماسیون (حالت آهنگ)';

  @override
  String get recAudio => 'صدا (حالت آهنگ)';

  @override
  String get recPunch => 'پانچ این/اوت در بازه حلقه';

  @override
  String get histRecordAudio => 'ضبط صدا';

  @override
  String recTakeName(String insert, String n) {
    return '$insert برداشت $n';
  }

  @override
  String get recNoArmed => 'برای ضبط صدا، یک کانال میکسر دارای ورودی را آماده ضبط کنید.';

  @override
  String get recInputClosed => 'هیچ دستگاه ورودی‌ای باز نیست. در تنظیمات › ضبط یکی را انتخاب کنید.';

  @override
  String recWriteError(String error) {
    return 'ذخیره فایل ضبط ممکن نشد: $error';
  }

  @override
  String recLostAudio(String ms) {
    return '$ms میلی‌ثانیه از ضبط از دست رفت، چون ذخیره‌سازی عقب افتاد؛ آن بخش ساکت است.';
  }

  @override
  String get mixInput => 'ورودی';

  @override
  String get mixInputHint => 'ورودی صوتی‌ای که این کانال ضبط و مانیتور می‌کند.';

  @override
  String get mixInputNone => 'بدون ورودی';

  @override
  String mixInputMono(String n) {
    return 'ورودی $n';
  }

  @override
  String mixInputStereo(String a, String b) {
    return 'ورودی $a–$b';
  }

  @override
  String get mixArm => 'آماده ضبط';

  @override
  String get mixArmHint => 'هنگام ضبط در حالت آهنگ، ورودی این کانال در پلی‌لیست ضبط شود.';

  @override
  String get mixMonitor => 'مانیتور ورودی';

  @override
  String get mixMonitorHint => 'ورودی را از طریق این کانال بشنوید. برای جلوگیری از فیدبک از هدفون استفاده کنید.';

  @override
  String get setRecording => 'ضبط';

  @override
  String get setInputDevice => 'دستگاه ورودی';

  @override
  String get setInputDeviceHint =>
      'میکروفون یا کارت صدا برای ضبط و مانیتورینگ. وقتی کانالی ورودی داشته باشد باز می‌شود.';

  @override
  String get setInputNone => 'هیچ';

  @override
  String setInputStatus(String name, String rate, String channels) {
    return '$name · $rate هرتز · $channels کانال';
  }

  @override
  String get setInputIdle => 'تا وقتی کانالی ورودی نداشته باشد بسته است.';

  @override
  String setInputError(String error) {
    return 'خطای ورودی: $error';
  }

  @override
  String get setRecordingsFolder => 'پوشه ضبط‌ها';

  @override
  String get setChooseFolder => 'انتخاب…';

  @override
  String get setLatency => 'جبران تأخیر';

  @override
  String setLatencyMeasured(String input, String output) {
    return 'اندازه‌گیری‌شده: ورودی $input میلی‌ثانیه + خروجی $output میلی‌ثانیه';
  }

  @override
  String get setLatencyUnknown => 'وقتی ورودی باز باشد اندازه‌گیری می‌شود.';

  @override
  String get setLatencyOffset => 'جابه‌جایی دستی';

  @override
  String get setLatencyOffsetHint =>
      'به تأخیر اندازه‌گیری‌شده اضافه می‌شود. اگر ضبط‌ها دیر قرار می‌گیرند زیادش کنید و اگر زود، کمش کنید.';

  @override
  String get fileKindAudio => 'فایل‌های صوتی';

  @override
  String get fileKindSoundFont => 'ساندفونت';

  @override
  String get fileKindProject => 'پروژهٔ Edner records 6';

  @override
  String get fileKindMidi => 'فایل MIDI';

  @override
  String get tplBasic => 'پایه: چهار کانال درام';

  @override
  String get tplEmpty => 'خالی';

  @override
  String get tplBeat => 'بیت آماده';

  @override
  String get tplSynths => 'سینت‌ها و درام';

  @override
  String get tplVocal => 'ضبط صدا';

  @override
  String get tplBass => 'بیس';

  @override
  String get tplKeys => 'کیبورد';

  @override
  String get tplPad => 'پد';

  @override
  String get tplLead => 'لید';

  @override
  String get tplVocalName => 'وکال';

  @override
  String get tplReverb => 'ریورب';

  @override
  String get tplSaveTitle => 'ذخیره به‌عنوان قالب';

  @override
  String tplSaved(String name) {
    return 'قالب «$name» ذخیره شد.';
  }

  @override
  String get docUntitled => 'بی‌نام';

  @override
  String get docUnsavedTitle => 'تغییرات ذخیره‌نشده';

  @override
  String docUnsavedMessage(String name) {
    return 'تغییرات «$name» اول ذخیره شود؟';
  }

  @override
  String get docDontSave => 'ذخیره نکن';

  @override
  String get docSave => 'ذخیره';

  @override
  String get docOpening => 'در حال باز کردن…';

  @override
  String get docSaving => 'در حال ذخیره…';

  @override
  String docOpened(String name) {
    return '«$name» باز شد.';
  }

  @override
  String docSaved(String name) {
    return '«$name» ذخیره شد.';
  }

  @override
  String docSavedMissing(String name, String count) {
    return '«$name» ذخیره شد. $count فایلِ پیدانشده فقط به‌صورت ارجاع نگه داشته شد.';
  }

  @override
  String get docReplaceTitle => 'جایگزینی فایل';

  @override
  String docReplaceMessage(String name) {
    return '«$name» از قبل وجود دارد. جایگزین شود؟';
  }

  @override
  String get docReplace => 'جایگزین کن';

  @override
  String get docOpenFailed => 'پروژه باز نشد';

  @override
  String get docSaveFailed => 'پروژه ذخیره نشد';

  @override
  String docErrNotFound(String path) {
    return 'فایل پیدا نشد:\n$path';
  }

  @override
  String docErrUnreadable(String name) {
    return '«$name» خراب است یا پروژهٔ Edner records 6 نیست.';
  }

  @override
  String docErrNotAProject(String name) {
    return '«$name» پروژهٔ Edner records 6 نیست.';
  }

  @override
  String docErrNewer(String name) {
    return '«$name» با نسخهٔ جدیدتری از Edner records 6 ذخیره شده است. برای باز کردنش برنامه را به‌روز کنید.';
  }

  @override
  String docErrWrite(String path, String detail) {
    return 'نوشتن $path ممکن نشد.\n$detail';
  }

  @override
  String get missingTitle => 'فایل‌های پیدانشده';

  @override
  String missingMessage(String count) {
    return '$count فایلی که این پروژه استفاده می‌کند پیدا نشد. کانال‌ها و کلیپ‌هایی که از آن‌ها استفاده می‌کنند تا پیدا شدن فایل‌ها بی‌صدا می‌مانند.';
  }

  @override
  String get missingNone => 'همهٔ فایل‌ها پیدا شدند.';

  @override
  String get missingSearch => 'جستجو در یک پوشه…';

  @override
  String get missingSearching => 'در حال جستجو…';

  @override
  String missingFound(String found, String total) {
    return '$found از $total پیدا شد.';
  }

  @override
  String get historyTitle => 'تاریخچه';

  @override
  String get historyStart => 'شروع';

  @override
  String get historyOlder => 'گام‌های قدیمی‌تر (نگه‌داری نشده)';

  @override
  String get histRelinkFiles => 'پیوند دوبارهٔ فایل‌ها';

  @override
  String get recoverTitle => 'بازیابی کار ذخیره‌نشده';

  @override
  String recoverMessage(String name, String time) {
    return 'Edner records 6 به‌طور عادی بسته نشد. تغییرات ذخیره‌نشدهٔ «$name» از $time قابل بازیابی است.';
  }

  @override
  String get recoverRecover => 'بازیابی';

  @override
  String get recoverDiscard => 'دور بریز';

  @override
  String get recoverLater => 'فعلاً نه';

  @override
  String recoverDone(String name) {
    return '«$name» بازیابی شد. برای نگه‌داشتن، ذخیره‌اش کنید.';
  }

  @override
  String recoverFailed(String error) {
    return 'کار بازیابی‌شده خوانده نشد: $error';
  }

  @override
  String get menuNewFromTemplate => 'جدید از قالب';

  @override
  String get menuOpen => 'باز کردن…';

  @override
  String get menuOpenRecent => 'باز کردن اخیر';

  @override
  String get menuRecentEmpty => 'پروژهٔ اخیری نیست';

  @override
  String get menuRecentClear => 'پاک کردن فهرست';

  @override
  String get menuSave => 'ذخیره';

  @override
  String get menuSaveAs => 'ذخیره با نام…';

  @override
  String get menuSaveAsTemplate => 'ذخیره به‌عنوان قالب…';

  @override
  String get menuDownloadProject => 'دانلود پروژه';

  @override
  String get webDownload => 'دانلود';

  @override
  String get webUploadSounds => 'بارگذاری صدا…';

  @override
  String get webUploadSoundsHint => 'صداها و ساندفونت‌های این رایانه را به مرورگر صدا می‌آورد (زیر Uploads)';

  @override
  String get menuHistory => 'تاریخچه…';

  @override
  String get settingsAutosave => 'ذخیرهٔ خودکار';

  @override
  String get settingsAutosaveHint => 'هر چند وقت یک بار کار ذخیره‌نشده برای بازیابی پس از کرش نگه داشته شود.';

  @override
  String get settingsAutosaveOff => 'خاموش';

  @override
  String settingsAutosaveMinutes(String n) {
    return '$n دقیقه';
  }

  @override
  String get histImportMidi => 'وارد کردن MIDI';

  @override
  String get midiDrums => 'درام';

  @override
  String midiPartName(String n) {
    return 'کانال MIDI $n';
  }

  @override
  String get menuImportMidi => 'وارد کردن MIDI…';

  @override
  String get menuExportMidi => 'خروجی MIDI…';

  @override
  String get midiImportTitle => 'وارد کردن MIDI';

  @override
  String midiImportSummary(String name, String parts, String notes, String bars) {
    return '«$name»: $parts بخش، $notes نت، $bars میزان. هر بخش یک کانال می‌شود و همهٔ نت‌ها در یک الگوی تازه روی پلی‌لیست قرار می‌گیرند.';
  }

  @override
  String midiUseTempo(String tempo) {
    return 'تمپوی فایل ($tempo BPM) و میزان‌نمای آن را به کار ببر';
  }

  @override
  String get midiImport => 'وارد کن';

  @override
  String midiImported(String parts, String notes, String name) {
    return '$parts بخش و $notes نت از «$name» وارد شد.';
  }

  @override
  String midiReadFailed(String name, String error) {
    return '«$name» به‌عنوان فایل MIDI خوانده نشد: $error';
  }

  @override
  String midiNoNotes(String name) {
    return '«$name» هیچ نتی ندارد.';
  }

  @override
  String get midiExportTitle => 'خروجی MIDI';

  @override
  String get midiExportWhat => 'از کل آهنگ (پلی‌لیست) خروجی گرفته شود یا فقط از الگوی فعلی؟';

  @override
  String get midiExportSong => 'کل آهنگ';

  @override
  String midiExportPattern(String name) {
    return 'الگوی «$name»';
  }

  @override
  String midiExported(String name) {
    return 'فایل MIDI ذخیره شد: «$name».';
  }

  @override
  String get midiNothing => 'نتی برای خروجی وجود ندارد (کانال‌ها و ترک‌های بی‌صدا حساب نمی‌شوند).';

  @override
  String midiWriteFailed(String path, String error) {
    return 'نوشتن $path ممکن نشد: $error';
  }

  @override
  String get menuExportAudio => 'خروجی صدا…';

  @override
  String get exportTitle => 'خروجی صدا';

  @override
  String get exportSectionRange => 'بازه';

  @override
  String get exportSectionFormat => 'قالب';

  @override
  String get exportSectionOptions => 'گزینه‌ها';

  @override
  String get exportSectionOutput => 'مقصد';

  @override
  String get exportWholeSong => 'کل آهنگ';

  @override
  String get exportLoopRange => 'محدودهٔ حلقه';

  @override
  String exportPattern(String name) {
    return 'الگوی «$name»';
  }

  @override
  String get exportEmptySong => 'پلی‌لیست خالی است؛ فقط الگو را می‌شود خروجی گرفت.';

  @override
  String get exportRepeats => 'تکرار';

  @override
  String exportTimes(String n) {
    return '$n×';
  }

  @override
  String exportLength(String time) {
    return 'مدت $time';
  }

  @override
  String exportLengthTail(String time) {
    return 'مدت $time، به‌اضافهٔ دنباله';
  }

  @override
  String exportBits(String n) {
    return '$n بیتی';
  }

  @override
  String exportBitsFloat(String n) {
    return '$n بیتی اعشاری';
  }

  @override
  String exportKbps(String n) {
    return '$n کیلوبیت';
  }

  @override
  String exportKhz(String n) {
    return '$n کیلوهرتز';
  }

  @override
  String get exportSampleRate => 'نرخ نمونه‌برداری';

  @override
  String get exportMp3Checking => 'در جست‌وجوی ffmpeg…';

  @override
  String get exportMp3Missing => 'برای MP3 به ffmpeg نیاز است که روی این رایانه پیدا نشد.';

  @override
  String get exportNormalize => 'نرمال‌سازی';

  @override
  String get exportNormalizeHint =>
      'سطح را طوری تنظیم می‌کند که بلندترین قله روی ‎−0.1 dBFS بنشیند (برای MP3 ‎−1 dBFS).';

  @override
  String get exportTail => 'حفظ دنباله';

  @override
  String get exportTailHint => 'رهاسازی نت‌ها، ریورب و دیلی بعد از پایان کامل شنیده می‌شوند.';

  @override
  String get exportStems => 'استم‌ها';

  @override
  String exportStemsHint(String count) {
    return 'برای هر اینسرت میکسرِ در حال استفاده هم یک فایل جدا می‌نویسد ($count).';
  }

  @override
  String get exportFolder => 'پوشه';

  @override
  String get exportChooseFolder => 'انتخاب…';

  @override
  String get exportFileName => 'نام فایل';

  @override
  String exportFiles(String list) {
    return 'فایل‌ها: $list';
  }

  @override
  String exportMoreFiles(String list, String count) {
    return '$list و $count فایل دیگر';
  }

  @override
  String get exportStart => 'خروجی بگیر';

  @override
  String get exportNoFormat => 'دست‌کم یک قالب انتخاب کنید.';

  @override
  String get exportNoName => 'یک نام فایل وارد کنید.';

  @override
  String get exportRendering => 'در حال رندر…';

  @override
  String get exportRenderingTail => 'در حال رندر دنباله…';

  @override
  String get exportEncoding => 'در حال نوشتن فایل‌ها…';

  @override
  String get exportDone => 'خروجی آماده شد';

  @override
  String exportDoneSummary(String count, String time, String peak) {
    return '$count فایل · $time · قله $peak dBFS';
  }

  @override
  String exportGain(String gain) {
    return 'بهرهٔ نرمال‌سازی $gain dB.';
  }

  @override
  String get exportClipped => 'صدا از ‎0 dBFS بالاتر رفت و بریده شد. نرمال‌سازی را روشن کنید یا سطح مستر را کم کنید.';

  @override
  String get exportSilent => 'خروجی بی‌صداست: در این بازه چیزی پخش نشد.';

  @override
  String exportFailed(String error) {
    return 'خروجی ناموفق بود: $error';
  }

  @override
  String get exportCancelled => 'خروجی لغو شد.';

  @override
  String get exportShowFolder => 'نمایش در پوشه';

  @override
  String get exportReplaceTitle => 'جایگزینی فایل‌ها';

  @override
  String exportReplaceMessage(String names) {
    return 'این فایل‌ها از قبل وجود دارند و جایگزین می‌شوند: $names';
  }

  @override
  String get exportEngineMissing => 'موتور صدا بارگذاری نشده و خروجی ممکن نیست.';

  @override
  String get exportClose => 'بستن';

  @override
  String exportNotice(String name) {
    return 'خروجی «$name» ساخته شد.';
  }

  @override
  String get browserSearchHint => 'جستجو';

  @override
  String get browserKeysHint =>
      'برای جستجو بنویسید · ↓ رفتن به فهرست · Enter افزودن · Space پیش‌شنوایی · کشیدن روی ردیف کانال‌ها یا پلی‌لیست';

  @override
  String get browserRootBuiltin => 'صداهای داخلی';

  @override
  String get browserRootFavorites => 'علاقه‌مندی‌ها';

  @override
  String get browserRootRecordings => 'ضبط‌ها';

  @override
  String get browserRootProjects => 'پروژه‌ها';

  @override
  String get browserAddFolder => 'افزودن پوشه…';

  @override
  String get browserAddFolderHint => 'افزودن یک پوشهٔ صدا به مرورگر';

  @override
  String browserFolderExists(String name) {
    return '«$name» از قبل در مرورگر هست';
  }

  @override
  String get browserRemoveFolder => 'حذف از مرورگر';

  @override
  String get browserRefresh => 'تازه‌سازی';

  @override
  String get browserCollapseAll => 'بستن همه';

  @override
  String get browserMore => 'فرمان‌های دیگر مرورگر';

  @override
  String get browserAutoPreview => 'پیش‌شنوایی خودکار';

  @override
  String get browserAutoPreviewHint => 'پیش‌شنوایی خودکار: با کلیک روی هر صدا پخش می‌شود';

  @override
  String get browserPreview => 'پیش‌شنوایی';

  @override
  String get browserPreviewHint => 'برای شنیدن، پخش را بزنید';

  @override
  String get browserStop => 'توقف پیش‌شنوایی';

  @override
  String get browserVolume => 'بلندی پیش‌شنوایی';

  @override
  String get browserAddToRack => 'افزودن به ردیف کانال‌ها';

  @override
  String browserReplaceSample(String name) {
    return 'جایگزینی صدای «$name»';
  }

  @override
  String get browserUseInPlaylist => 'گذاشتن در پلی‌لیست';

  @override
  String browserUseInPlaylistNotice(String name) {
    return 'برای گذاشتن «$name» در پلی‌لیست کلیک کنید';
  }

  @override
  String get browserAddFavorite => 'افزودن به علاقه‌مندی‌ها';

  @override
  String get browserRemoveFavorite => 'حذف از علاقه‌مندی‌ها';

  @override
  String get browserShowInFolder => 'نمایش در پوشه';

  @override
  String get browserShowInTree => 'نمایش در درخت مرورگر';

  @override
  String get browserOpenProject => 'باز کردن پروژه';

  @override
  String get browserImportMidi => 'وارد کردن MIDI';

  @override
  String get browserEmpty => 'چیز قابل‌استفاده‌ای اینجا نیست';

  @override
  String get browserNoFavorites => 'ستارهٔ یک فایل یا پوشه را بزنید تا اینجا بماند';

  @override
  String get browserLoading => 'در حال خواندن…';

  @override
  String get browserFolderMissing => 'پوشه پیدا نشد';

  @override
  String browserFolderError(String error) {
    return 'خوانده نشد: $error';
  }

  @override
  String get browserSearching => 'در حال جستجو…';

  @override
  String browserNoResults(String query) {
    return 'چیزی با «$query» پیدا نشد';
  }

  @override
  String browserResults(String count) {
    return '$count مورد پیدا شد';
  }

  @override
  String browserResultsCapped(String count) {
    return '$count مورد نخست: برای محدود کردن بیشتر بنویسید';
  }

  @override
  String get browserNothingSelected => 'روی یک صدا کلیک کنید تا بشنوید';

  @override
  String browserPreviewFailed(String error) {
    return 'پخش نشد: $error';
  }

  @override
  String browserPreviewCut(String duration) {
    return '$duration نخست';
  }

  @override
  String get browserMono => 'مونو';

  @override
  String get browserStereo => 'استریو';

  @override
  String get browserKindProject => 'پروژه: برای باز کردن دوبار کلیک کنید';

  @override
  String get browserKindMidi => 'فایل MIDI: برای وارد کردن دوبار کلیک کنید';

  @override
  String get browserKindSoundFont => 'ساندفونت: برای افزودن کانال دوبار کلیک کنید یا بکشید';

  @override
  String get browserBuiltinHint => 'صدای داخلی که موتور خودش می‌سازد';

  @override
  String browserChannelAdded(String name) {
    return '«$name» به ردیف کانال‌ها اضافه شد';
  }

  @override
  String get browserDropAdd => 'رها کنید تا کانال اضافه شود';

  @override
  String browserDropReplace(String name) {
    return 'رها کنید تا صدای «$name» جایگزین شود';
  }

  @override
  String get browserDropPlace => 'رها کنید تا در پلی‌لیست قرار بگیرد';

  @override
  String get panelNarration => 'گوینده';

  @override
  String get histNarrationSettings => 'تنظیمات گوینده';

  @override
  String get histNarrationAddLines => 'افزودن خط‌های گوینده';

  @override
  String get histNarrationText => 'ویرایش متن گوینده';

  @override
  String get histNarrationDeleteLines => 'حذف خط‌های گوینده';

  @override
  String get histNarrationMoveLine => 'جابه‌جایی خط گوینده';

  @override
  String get histNarrationTake => 'برداشت تازهٔ گوینده';

  @override
  String get histNarrationChooseTake => 'انتخاب برداشت گوینده';

  @override
  String get histNarrationDeleteTake => 'حذف برداشت گوینده';

  @override
  String get histNarrationInsert => 'چیدن صدای گوینده';

  @override
  String get histNarrationDucking => 'کم‌کردن موسیقی زیر گوینده';

  @override
  String get narrTrackName => 'گوینده';

  @override
  String get narrInsertName => 'گوینده';

  @override
  String get narrMusicBusName => 'موسیقی';

  @override
  String get narrEnable => 'پنل گوینده';

  @override
  String get narrEnableHint =>
      'متن شما را می‌خواند و روی ترک گوینده می‌گذارد. وقتی خاموش باشد هیچ نشانی از آن در برنامه نیست.';

  @override
  String get narrOff => 'خاموش';

  @override
  String get narrOn => 'روشن';

  @override
  String get narrChecking => 'در حال بررسی…';

  @override
  String get narrRunning => 'در حال اجرا';

  @override
  String get narrInstalledOff => 'نصب است، ولی اجرا نشده';

  @override
  String get narrNotInstalled => 'روی این رایانه نصب نیست';

  @override
  String get narrStartingUp => 'در حال آماده شدن';

  @override
  String narrLaunching(String secs) {
    return 'در حال اجرای VoiceStudio… $secs ثانیه';
  }

  @override
  String get narrDenied => 'کلید API را نمی‌پذیرد';

  @override
  String narrNoAnswer(String address) {
    return 'پاسخی از $address نمی‌آید';
  }

  @override
  String get narrStartFailed => 'VoiceStudio به‌موقع آماده نشد. شاید پنجرهٔ خودش دلیل را نوشته باشد.';

  @override
  String get narrStart => 'اجرای VoiceStudio';

  @override
  String get narrStartShort => 'اجرا';

  @override
  String get narrStopWaiting => 'دیگر صبر نکن';

  @override
  String get narrInstall => 'نصب VoiceStudio…';

  @override
  String get narrInstallShort => 'نصب…';

  @override
  String get narrCheckAgain => 'بررسی دوباره';

  @override
  String get narrProgram => 'فایل برنامه';

  @override
  String get narrProgramHint => 'چیزی که دکمهٔ اجرا باز می‌کند. از رجیستری ویندوز و پوشه‌های معمول پیدا می‌شود.';

  @override
  String get narrProgramNone => 'پیدا نشد';

  @override
  String get narrProgramChoose => 'انتخاب…';

  @override
  String get narrProgramAuto => 'یافتن خودکار';

  @override
  String get narrProgramKind => 'برنامهٔ VoiceStudio';

  @override
  String get narrAddress => 'نشانی';

  @override
  String get narrAddressHint => 'جایی که VoiceStudio پاسخ می‌دهد. خالی یعنی همین رایانه، درگاه 3900.';

  @override
  String narrAddressBad(String example) {
    return 'یک نشانی http یا https بنویسید؛ برای نمونه $example.';
  }

  @override
  String get narrApply => 'اعمال';

  @override
  String get narrThisComputer => 'همین رایانه';

  @override
  String get narrApiKey => 'کلید API';

  @override
  String get narrApiKeyHint =>
      'فقط وقتی لازم است که VoiceStudio روی رایانهٔ دیگری باشد. در تنظیمات همین برنامه می‌ماند و در ویندوز برای حساب کاربری شما رمز می‌شود.';

  @override
  String get narrAboutService =>
      'VoiceStudio برنامه‌ای جداست با مجوز خودش (AGPL-3.0). هیچ بخشی از آن داخل Edner records 6 نیست و ارتباط فقط از راه HTTP است.';

  @override
  String narrCatalogInfo(String voices, String presets) {
    return 'صداها: $voices · افکت‌های آماده: $presets';
  }

  @override
  String narrCatalogFailed(String error) {
    return 'فهرست صداها خوانده نشد: $error';
  }

  @override
  String get narrInstTitle => 'نصب VoiceStudio';

  @override
  String get narrInstIntro =>
      'VoiceStudio برنامه‌ای جدا از سازندگان خودش است. تا یکی از راه‌های زیر را انتخاب نکنید چیزی دانلود یا نصب نمی‌شود؛ بقیهٔ کار با نصب‌کنندهٔ خودش است.';

  @override
  String get narrInstSize => 'فضای لازم';

  @override
  String get narrInstSizeValue => 'حدود ۵ گیگابایت؛ با کارت گرافیک NVIDIA تا ۹ گیگابایت';

  @override
  String get narrInstLicense => 'مجوز';

  @override
  String get narrInstModel => 'مدل صدا';

  @override
  String get narrInstModelValue =>
      'مدل پیش‌فرض فقط برای استفادهٔ غیرتجاری است. پیش از انتشار یا فروش صدایی که با آن می‌سازید، مجوزش را ببینید.';

  @override
  String get narrInstSource => 'کد منبع';

  @override
  String get narrInstAgree => 'این‌ها را خواندم و می‌خواهم نصبش کنم';

  @override
  String get narrInstAgreeFirst => 'اول نوشته‌های بالا را تأیید کنید.';

  @override
  String get narrInstMethodInstaller => 'نصب‌کنندهٔ رسمی';

  @override
  String get narrInstAsking => 'گرفتن آخرین نسخه از GitHub…';

  @override
  String narrInstReleaseInfo(String version, String size) {
    return 'نسخهٔ $version، $size مگابایت. پیش از باز کردن با SHA-256 منتشرشده سنجیده می‌شود.';
  }

  @override
  String narrInstReleaseFailed(String error) {
    return 'آخرین نسخه از GitHub گرفته نشد: $error';
  }

  @override
  String get narrInstDownload => 'دانلود';

  @override
  String narrInstDownloading(String done, String total) {
    return 'در حال دانلود: $done از $total مگابایت';
  }

  @override
  String get narrInstDownloaded => 'دانلود و سنجیده شد:';

  @override
  String get narrInstOpen => 'باز کردن نصب‌کننده';

  @override
  String get narrInstOpened => 'مراحل نصب را ادامه دهید و بعد «بررسی دوباره» را بزنید.';

  @override
  String narrInstErrNetwork(String error) {
    return 'دانلود قطع شد: $error';
  }

  @override
  String get narrInstErrChecksum => 'فایل با SHA-256 منتشرشده یکی نبود و پاک شد.';

  @override
  String narrInstErrWrite(String error) {
    return 'فایل ذخیره نشد: $error';
  }

  @override
  String narrInstErrRun(String error) {
    return 'اجرا نشد: $error';
  }

  @override
  String get narrInstMethodScript => 'اسکریپت رسمی';

  @override
  String get narrInstScriptInfo => 'در یک پنجرهٔ PowerShell که می‌بینید و بدون دسترسی مدیر اجرا می‌شود.';

  @override
  String get narrInstScriptRun => 'اجرا در PowerShell';

  @override
  String get narrInstScriptAdmin =>
      'Edner records 6 با دسترسی مدیر باز شده است. برای اجرای اسکریپت آن را معمولی باز کنید.';

  @override
  String get narrInstMethodStore => 'فروشگاه مایکروسافت';

  @override
  String get narrInstStoreInfo => 'فروشگاه خودش آن را دانلود و به‌روز می‌کند.';

  @override
  String get narrInstStoreOpen => 'باز کردن صفحهٔ فروشگاه';

  @override
  String get narrInstMethodBrew => 'Homebrew';

  @override
  String get narrInstCommands => 'این را در ترمینال اجرا کنید:';

  @override
  String get narrInstCopy => 'کپی';

  @override
  String get narrInstCopied => 'کپی شد';

  @override
  String get narrInstFound => 'VoiceStudio همین حالا روی این رایانه هست و نیازی به نصب دوباره نیست.';

  @override
  String get narrInstNotYet => 'هنوز پیدا نشد.';

  @override
  String get narrVoice => 'صدا';

  @override
  String get narrVoiceHint => 'صداهای VoiceStudio؛ اول صداهای خودتان. صدای تازه را همان‌جا بسازید.';

  @override
  String get narrVoiceDefault => 'صدای پیش‌فرض';

  @override
  String narrVoiceSample(String name) {
    return '$name (نمونه)';
  }

  @override
  String narrVoiceMissing(String service, String name) {
    return '$name (در $service نیست)';
  }

  @override
  String get narrLanguage => 'زبان';

  @override
  String get narrLangAuto => 'خودکار';

  @override
  String narrLangUnknown(String service, String language) {
    return '$service، $language را در فهرست زبان‌هایش ندارد.';
  }

  @override
  String get narrEffect => 'افکت';

  @override
  String get narrEffectHint =>
      'زنجیرهٔ افکتی که VoiceStudio روی صدا می‌گذارد. افکت‌های اینسرت گوینده در میکسر جدا هستند.';

  @override
  String get narrFxBroadcast => 'پخش رادیویی';

  @override
  String get narrFxCinematic => 'سینمایی';

  @override
  String get narrFxPodcast => 'پادکست';

  @override
  String get narrFxRaw => 'بدون افکت (خام)';

  @override
  String get narrFxWarm => 'گرم';

  @override
  String get narrFxBright => 'شفاف';

  @override
  String get narrSpeed => 'سرعت';

  @override
  String get narrQuality => 'کیفیت';

  @override
  String get narrQualityHint => 'تعداد گام‌های مدل گفتار: بیشتر یعنی تمیزتر و کندتر. مقدار معمول ۳۲ است.';

  @override
  String get narrSeed => 'Seed';

  @override
  String get narrSeedHint => 'همان seed با همان متن و تنظیمات، همان خوانش را می‌دهد.';

  @override
  String get narrSeedRandom => 'تصادفی';

  @override
  String get narrSeedFixed => 'ثابت';

  @override
  String narrUnsupported(String service) {
    return '$service این تنظیم را نمی‌پذیرد.';
  }

  @override
  String get narrScript => 'متن';

  @override
  String get narrScriptPlaceholder => 'متنی را که گوینده باید بخواند بنویسید یا بچسبانید…';

  @override
  String get narrSplitLines => 'هر خط';

  @override
  String get narrSplitSentences => 'هر جمله';

  @override
  String get narrSplitWhole => 'یک‌تکه';

  @override
  String get narrSplitHint => 'چه چیزی کلیپ جدا می‌شود.';

  @override
  String get narrAddLines => 'افزودن به متن';

  @override
  String get narrAddLinesHint => 'با Ctrl+Enter هم اضافه می‌شود.';

  @override
  String narrPieces(String n) {
    return 'تعداد کلیپ: $n';
  }

  @override
  String get narrEmpty => 'هنوز خطی نیست. از بالا متن اضافه کنید: هر تکه یک کلیپ با برداشت‌های خودش می‌شود.';

  @override
  String narrLineN(String n) {
    return 'خط $n';
  }

  @override
  String get narrGenerate => 'ساخت صدا';

  @override
  String get narrGenerateHint => 'این خط را با تنظیمات بالا بخوان.';

  @override
  String get narrNewTake => 'برداشت تازه';

  @override
  String get narrNewTakeHint => 'خط را دوباره می‌خواند؛ برداشت‌های قبلی می‌مانند.';

  @override
  String get narrPlay => 'پخش برداشت';

  @override
  String get narrStop => 'توقف';

  @override
  String get narrPlace => 'گذاشتن روی پلی‌لیست';

  @override
  String get narrPlaceHint => 'برداشت انتخاب‌شده را روی ترک گوینده می‌گذارد؛ در محل پخش یا روی نشانگر آزاد بعدی.';

  @override
  String get narrShowPlaced => 'نمایش روی پلی‌لیست';

  @override
  String get narrPlacedHint => 'روی پلی‌لیست است: برداشت دیگر، همان‌جا جایش را می‌گیرد. برای دیدنش کلیک کنید.';

  @override
  String narrTakeN(String n) {
    return 'برداشت $n';
  }

  @override
  String narrSecs(String n) {
    return '$n ثانیه';
  }

  @override
  String narrSeedN(String n) {
    return 'seed $n';
  }

  @override
  String get narrOutdated => 'متن بعد از این برداشت عوض شده است.';

  @override
  String narrTooLong(String service, String n) {
    return 'بلندتر از $n نویسه است و $service نمی‌پذیرد. آن را تقسیم کنید.';
  }

  @override
  String get narrLineMenu => 'گزینه‌های خط';

  @override
  String get narrMoveUp => 'بالا بردن';

  @override
  String get narrMoveDown => 'پایین بردن';

  @override
  String get narrDeleteLine => 'حذف خط';

  @override
  String get narrUseSeed => 'استفاده از seed این برداشت';

  @override
  String narrDeleteTakeN(String n) {
    return 'حذف برداشت $n';
  }

  @override
  String get narrQueued => 'در صف';

  @override
  String get narrConnecting => 'در حال فرستادن…';

  @override
  String get narrGenerating => 'در حال خواندن…';

  @override
  String get narrReceiving => 'در حال دریافت…';

  @override
  String narrBusyRetry(String service, String n, String secs) {
    return '$service مشغول است؛ تلاش $n تا $secs ثانیهٔ دیگر';
  }

  @override
  String narrRemaining(String secs) {
    return 'حدود $secs ثانیهٔ دیگر';
  }

  @override
  String get narrRetry => 'تلاش دوباره';

  @override
  String get narrDismiss => 'بستن پیام';

  @override
  String narrErrOffline(String service) {
    return '$service پاسخ نمی‌دهد.';
  }

  @override
  String narrErrUnauthorized(String service) {
    return '$service کلید API را نمی‌پذیرد. آن را در تنظیمات ببینید.';
  }

  @override
  String narrErrRejected(String service, String error) {
    return '$service این خط را نپذیرفت: $error';
  }

  @override
  String narrErrBusy(String service) {
    return '$service بیش از اندازه مشغول ماند.';
  }

  @override
  String narrErrTimeout(String service) {
    return '$service به‌موقع تمام نکرد.';
  }

  @override
  String narrErrBadAudio(String service, String error) {
    return 'آنچه $service فرستاد فایل WAV نبود ($error).';
  }

  @override
  String narrErrServer(String service, String error) {
    return '$service خطا داد: $error';
  }

  @override
  String narrErrSave(String error) {
    return 'برداشت ذخیره نشد: $error';
  }

  @override
  String narrGenerateAll(String n) {
    return 'ساخت همه ($n)';
  }

  @override
  String get narrGenerateAllHint => 'هر خطی را که هنوز برداشت ندارد یا متنش عوض شده می‌خواند.';

  @override
  String narrPlaceAll(String n) {
    return 'چیدن همه ($n)';
  }

  @override
  String get narrPlaceAllHint => 'هر خط آماده‌ای را که هنوز روی پلی‌لیست نیست روی ترک گوینده می‌گذارد.';

  @override
  String narrCancelAll(String n) {
    return 'لغو همه ($n)';
  }

  @override
  String get narrAtPlayhead => 'در محل پخش';

  @override
  String get narrAtMarkers => 'روی نشانگرها';

  @override
  String get narrPlacementHint => 'جای خط‌ها: پشت سر هم از محل پخش، یا هر کدام روی یک نشانگر.';

  @override
  String get narrGap => 'فاصله';

  @override
  String get narrGapHint => 'سکوت میان خط‌هایی که پشت سر هم چیده می‌شوند.';

  @override
  String get narrMore => 'فرمان‌های دیگر گوینده';

  @override
  String get narrNewTakesAll => 'برداشت تازه برای همهٔ خط‌ها';

  @override
  String get narrClearScript => 'حذف همهٔ خط‌ها';

  @override
  String get narrOpenSettings => 'تنظیمات گوینده…';

  @override
  String narrPlaced(String n, String position) {
    return '$n کلیپ از $position چیده شد';
  }

  @override
  String get narrNoInsert => 'همهٔ اینسرت‌های میکسر در حال استفاده‌اند: برای گوینده یا باس موسیقی جای خالی نیست.';

  @override
  String get narrTakeMissing => 'فایل این برداشت پخش نمی‌شود.';

  @override
  String get narrDuck => 'کم‌کردن موسیقی';

  @override
  String get narrDuckHint => 'تا وقتی گوینده حرف می‌زند موسیقی به این اندازه پایین می‌آید و بعد برمی‌گردد.';

  @override
  String get narrDuckAmount => 'مقدار کم‌شدن موسیقی';

  @override
  String narrDuckBypass(String n) {
    return 'منبع‌هایی که مستقیم به مستر می‌روند کم نمی‌شوند: $n';
  }

  @override
  String get narrDuckFix => 'رد کردن از باس موسیقی';

  @override
  String get narrShowMixer => 'نمایش گوینده در میکسر';

  @override
  String get narrTrackHint => 'ترک گوینده: خط‌های خوانده‌شده اینجا چیده می‌شوند.';

  @override
  String get narrStartTitle => 'VoiceStudio اجرا نشده است';

  @override
  String get narrStartMessage =>
      'الان اجرا شود؟ به‌محض آماده شدن، خط‌ها ساخته می‌شوند. اول مدل‌هایش را بار می‌کند و ممکن است چند دقیقه طول بکشد.';

  @override
  String get narrStartGo => 'اجرا و ساخت صدا';

  @override
  String get menuAll => 'منو';

  @override
  String get keysTitle => 'میان‌برهای صفحه‌کلید';

  @override
  String get keysGroupView => 'نما';

  @override
  String get keysGroupTransport => 'پخش و ضبط';

  @override
  String get keysGroupEditors => 'در ویرایشگرها';

  @override
  String get cmdNewProject => 'پروژهٔ جدید';

  @override
  String get cmdOpenProject => 'باز کردن پروژه';

  @override
  String get cmdSaveProject => 'ذخیرهٔ پروژه';

  @override
  String get cmdSaveProjectAs => 'ذخیره با نام دیگر';

  @override
  String get cmdExportAudio => 'خروجی صدا';

  @override
  String get cmdImportMidi => 'وارد کردن MIDI';

  @override
  String get cmdExportMidi => 'خروجی MIDI';

  @override
  String get cmdHistory => 'تاریخچه';

  @override
  String get cmdMaximizePanel => 'بزرگ کردن یا برگرداندن پنل';

  @override
  String get cmdNextPanel => 'پنل بعدی';

  @override
  String get cmdPreviousPanel => 'پنل قبلی';

  @override
  String get cmdInterfaceLarger => 'رابط بزرگ‌تر';

  @override
  String get cmdInterfaceSmaller => 'رابط کوچک‌تر';

  @override
  String get cmdInterfaceNormal => 'رابط با اندازهٔ ۱۰۰٪';

  @override
  String get cmdSettings => 'تنظیمات';

  @override
  String get cmdQuickGuide => 'راهنمای سریع';

  @override
  String get cmdPlayStop => 'پخش، یا توقف و برگشت به اول';

  @override
  String get cmdPlayPause => 'پخش یا مکث';

  @override
  String get cmdRecord => 'آماده‌سازی ضبط';

  @override
  String get cmdSongMode => 'حالت الگو یا آهنگ';

  @override
  String get cmdTapTempo => 'ضرب زدن تمپو';

  @override
  String get cmdTypingKeyboard => 'نواختن با صفحه‌کلید کامپیوتر';

  @override
  String get cmdCut => 'بریدن';

  @override
  String get cmdCopy => 'کپی';

  @override
  String get cmdPaste => 'چسباندن';

  @override
  String get cmdDuplicate => 'تکثیر';

  @override
  String get cmdDelete => 'حذف';

  @override
  String get cmdSelectAll => 'انتخاب همه';

  @override
  String get cmdSelectNext => 'انتخاب بعدی';

  @override
  String get cmdSelectPrevious => 'انتخاب قبلی';

  @override
  String get cmdToolDraw => 'ابزار رسم';

  @override
  String get cmdToolPaint => 'ابزار نقاشی';

  @override
  String get cmdToolSelect => 'ابزار انتخاب';

  @override
  String get cmdToolErase => 'پاک‌کن';

  @override
  String get cmdToolSlice => 'ابزار برش';

  @override
  String get cmdZoomIn => 'بزرگ‌نمایی';

  @override
  String get cmdZoomOut => 'کوچک‌نمایی';

  @override
  String get cmdZoomFit => 'نمایش همه';

  @override
  String get cmdSplitClips => 'برش در محل پخش';

  @override
  String get cmdMuteClips => 'بی‌صدا یا صدادار کردن کلیپ‌ها';

  @override
  String get cmdAddMarker => 'افزودن نشانگر در محل پخش';

  @override
  String get cmdMuteChannel => 'بی‌صدا کردن کانال';

  @override
  String get cmdSoloChannel => 'تک‌نوازی کانال';

  @override
  String get cmdChannelUp => 'بالا بردن کانال';

  @override
  String get cmdChannelDown => 'پایین بردن کانال';

  @override
  String get cmdChannelSettings => 'تنظیمات کانال';

  @override
  String get menuKeys => 'میان‌برهای صفحه‌کلید…';

  @override
  String get settingsKeys => 'میان‌برهای صفحه‌کلید';

  @override
  String get settingsKeysHint => 'برای هر فرمان می‌توانید کلید دلخواه بگذارید.';

  @override
  String get settingsKeysOpen => 'باز کردن فهرست';

  @override
  String get keysTabKeyboard => 'صفحه‌کلید';

  @override
  String get keysTabMouse => 'ماوس و کلیدهای ثابت';

  @override
  String get keysSearch => 'جست‌وجوی فرمان یا کلید';

  @override
  String get keysNoMatch => 'چیزی پیدا نشد.';

  @override
  String get keysNone => 'بدون کلید';

  @override
  String keysAddTo(String command) {
    return 'افزودن کلید به «$command»';
  }

  @override
  String keysRemove(String key) {
    return 'حذف $key';
  }

  @override
  String get keysPress => 'کلیدها را بزنید… (Esc لغو می‌کند)';

  @override
  String keysTaken(String key, String command) {
    return '$key مال «$command» است. برای به‌کار بردنش در اینجا، یک بار دیگر آن را بزنید.';
  }

  @override
  String get keysUseHere => 'اینجا به کار برود';

  @override
  String keysRefused(String key) {
    return '$key را نمی‌شود به فرمان داد؛ سیستم یا خود برنامه آن را لازم دارد.';
  }

  @override
  String keysNeedsModifier(String key) {
    return 'وقتی نواختن با صفحه‌کلید روشن است، $key به‌تنهایی نت می‌نوازد. بهتر است Ctrl یا Alt را هم اضافه کنید.';
  }

  @override
  String get keysReset => 'برگشت به کلیدهای اصلی';

  @override
  String get keysResetAll => 'بازنشانی همه';

  @override
  String get keysResetAllConfirm => 'همهٔ فرمان‌ها به کلیدهای اصلی خود برمی‌گردند.';

  @override
  String get keysChanged => 'تغییر کرده';

  @override
  String get histCutNotes => 'بریدن نت‌ها';

  @override
  String get histPasteNotes => 'چسباندن نت‌ها';

  @override
  String get histCutClips => 'بریدن کلیپ‌ها';

  @override
  String get histPasteClips => 'چسباندن کلیپ‌ها';

  @override
  String copiedNotes(String count) {
    return '$count نت کپی شد.';
  }

  @override
  String copiedClips(String count) {
    return '$count کلیپ کپی شد.';
  }

  @override
  String get pasteNothing => 'هنوز چیزی کپی نشده است.';

  @override
  String get pasteNeedsNotes => 'در حافظه کلیپ‌های پلی‌لیست است. برای اینجا باید نت کپی کنید.';

  @override
  String get pasteNeedsClips => 'در حافظه نت است. برای اینجا باید کلیپ کپی کنید.';

  @override
  String get pasteOtherProject => 'این کلیپ‌ها در پروژهٔ دیگری کپی شده‌اند و اینجا چسبانده نمی‌شوند.';

  @override
  String get pasteNoRoom => 'در این الگو دیگر جا نیست.';

  @override
  String get splitNothing => 'هیچ کلیپی زیر محل پخش نیست.';

  @override
  String get mouseGroupControls => 'پیچ‌ها، فیدرها و دکمه‌ها';

  @override
  String get mouseGroupEverywhere => 'در همهٔ ویرایشگرهای زمانی';

  @override
  String get mouseGroupKeys => 'کلیدهای ثابت';

  @override
  String get gestureDrag => 'کشیدن';

  @override
  String get gestureDragUpDown => 'کشیدن به بالا یا پایین';

  @override
  String get gestureDragEdge => 'کشیدن لبهٔ راست';

  @override
  String get gestureDragEdges => 'کشیدن لبه‌ها';

  @override
  String get gestureWheel => 'چرخ ماوس';

  @override
  String get gestureClick => 'کلیک';

  @override
  String get gestureDoubleClick => 'دوبار کلیک';

  @override
  String get gestureRightClick => 'کلیک راست';

  @override
  String get gestureRightDrag => 'کشیدن با کلیک راست';

  @override
  String get gestureMiddleDrag => 'کشیدن با دکمهٔ وسط';

  @override
  String gestureWith(String key, String gesture) {
    return '$key + $gesture';
  }

  @override
  String get gestureRuler => 'کلیک روی خط‌کش';

  @override
  String get gestureRulerDrag => 'کشیدن روی خط‌کش';

  @override
  String get gestureLed => 'کلیک روی چراغ';

  @override
  String get gestureLedRight => 'کلیک راست روی چراغ';

  @override
  String get gestureName => 'کلیک روی نام';

  @override
  String get gestureNameDouble => 'دوبار کلیک روی نام';

  @override
  String get gestureArrows => 'کلیدهای جهت‌دار';

  @override
  String get mouseChange => 'تغییر مقدار';

  @override
  String get mouseFine => 'تغییر با گام‌های ریز';

  @override
  String get mouseDefault => 'برگشت به مقدار پیش‌فرض';

  @override
  String get mouseAutomate => 'ساخت اتوماسیون یا اتصال کنترلر MIDI';

  @override
  String get mouseScroll => 'پیمایش';

  @override
  String get mouseScrollSideways => 'پیمایش افقی';

  @override
  String get mouseZoomTime => 'بزرگ و کوچک کردن زمان';

  @override
  String get mouseZoomRows => 'تغییر ارتفاع ردیف‌ها';

  @override
  String get mousePan => 'جابه‌جا کردن نما';

  @override
  String get mouseLocate => 'تعیین محل پخش';

  @override
  String get mouseLoopRange => 'تعیین محدودهٔ حلقه';

  @override
  String get mouseAddNote => 'افزودن نت؛ با ادامهٔ کشیدن جابه‌جا می‌شود';

  @override
  String get mouseLength => 'تغییر طول';

  @override
  String get mouseDeleteNotes => 'حذف نت‌ها';

  @override
  String get mouseSelectRegion => 'انتخاب یک ناحیه';

  @override
  String get mouseAddToSelection => 'افزودن به انتخاب';

  @override
  String get mousePlaceClip => 'گذاشتن الگو یا صدایی که در نوار ابزار انتخاب شده';

  @override
  String get mouseCopyClip => 'کپی گرفتن هنگام کشیدن';

  @override
  String get mouseStretch => 'کشش زمانی صدا';

  @override
  String get mouseOpenClip => 'باز کردن محتوای کلیپ';

  @override
  String get mouseMenu => 'باز کردن منو';

  @override
  String get mouseSteps => 'روشن یا خاموش کردن گام؛ کشیدن نقاشی می‌کند';

  @override
  String get mouseStepsErase => 'پاک کردن گام‌ها';

  @override
  String get mouseMute => 'بی‌صدا';

  @override
  String get mouseSolo => 'تک‌نوازی';

  @override
  String get mousePlayChannel => 'انتخاب کانال و شنیدن صدایش';

  @override
  String get mouseOpenInstrument => 'باز کردن ساز';

  @override
  String get keyMoveSelection => 'جابه‌جا کردن نت‌ها یا کلیپ‌های انتخاب‌شده؛ بالا و پایین، نت یا ترک را عوض می‌کند';

  @override
  String get keyOctave => 'جابه‌جا کردن نت‌های انتخاب‌شده به اندازهٔ یک اکتاو';

  @override
  String get keyEscape => 'برداشتن انتخاب، لغو، بستن پنجره';

  @override
  String get keyTab => 'کنترل بعدی یا قبلی';

  @override
  String get keyEnter => 'فشردن کنترلی که صفحه‌کلید روی آن است';

  @override
  String get keyPiano => 'نواختن نت وقتی نواختن با صفحه‌کلید روشن است؛ [ و ] اکتاو را عوض می‌کنند';

  @override
  String get selectChannelFirst => 'اول یک کانال را انتخاب کنید.';

  @override
  String get typingKeysOn => 'حالا صفحه‌کلید نت می‌نوازد.';

  @override
  String typingKeysOnKey(String key) {
    return 'حالا صفحه‌کلید نت می‌نوازد. $key آن را خاموش می‌کند.';
  }

  @override
  String get typingKeysOff => 'صفحه‌کلید دیگر نت نمی‌نوازد.';

  @override
  String get menuGuide => 'راهنمای سریع';

  @override
  String get guideIntro => 'از سکوت تا یک آهنگ کامل. هر قدم نشان می‌دهد هر چیز کجاست.';

  @override
  String get guideShow => 'نشانم بده';

  @override
  String get guideStart => 'شروع';

  @override
  String get guideBeat => 'یک ضرب بسازید';

  @override
  String guideBeatText(String key) {
    return 'هر سطر در ردیف کانال‌ها یک صداست. روی گام‌هایش کلیک کنید تا روشن شوند؛ بعد برای پخش و توقف $key را بزنید.';
  }

  @override
  String get guideSounds => 'صدا اضافه کنید';

  @override
  String get guideSoundsText =>
      'دکمهٔ «کانال» در ردیف کانال‌ها دو سینث، یک درام‌ماشین و صداهای آماده دارد. فایل‌های خودتان در مرورگر است: با کلیک بشنوید و بعد به ردیف کانال‌ها یا پلی‌لیست بکشید.';

  @override
  String get guideMelody => 'ملودی بنویسید';

  @override
  String get guideMelodyText =>
      'یک کانال را انتخاب و پیانو رول را باز کنید. کلیک نت اضافه می‌کند، لبهٔ راست طولش را تعیین می‌کند و کلیک راست حذفش می‌کند.';

  @override
  String get guideSong => 'آهنگ را بچینید';

  @override
  String get guideSongText =>
      'الگوها را روی ترک‌های پلی‌لیست بگذارید. با اولین الگو، پخش به حالت «آهنگ» می‌رود؛ با «الگو» دوباره فقط یک الگو پخش می‌شود.';

  @override
  String get guideMix => 'میکس کنید';

  @override
  String get guideMixText =>
      'در ردیف کانال‌ها به هر کانال یک شمارهٔ اینسرت بدهید (نمایشگر کوچک را بکشید). در میکسر، همان اینسرت سطح صدا، پن و تا ده افکت می‌گیرد.';

  @override
  String get guideMove => 'حرکت بدهید و ضبط کنید';

  @override
  String get guideMoveText =>
      'روی هر پیچ کلیک راست کنید و برایش اتوماسیون بسازید. دکمهٔ قرمز را بزنید و پخش کنید: نت‌ها، حرکت پیچ‌ها و میکروفون ضبط می‌شوند.';

  @override
  String get guideNarration => 'گویندگی اضافه کنید';

  @override
  String get guideNarrationText =>
      'متن را در پنل گویندگی بنویسید، صدا را انتخاب و تولید کنید. برداشت‌ها به ترک گوینده می‌روند و صدای موسیقی خودش کم می‌شود.';

  @override
  String get guideSave => 'ذخیره کنید و خروجی بگیرید';

  @override
  String guideSaveText(String key) {
    return '$key همه چیز را با صداها در یک فایل نگه می‌دارد. «خروجی صدا» در منوی فایل از آن WAV، FLAC یا MP3 می‌سازد.';
  }

  @override
  String get guideHelp => 'نوار پایین پنجره، هر چیزی را که نشانگر ماوس رویش باشد توضیح می‌دهد.';

  @override
  String get zoomFitHint => 'نمایش همه';

  @override
  String get plPasteHere => 'چسباندن در اینجا';

  @override
  String get chCopyNotes => 'کپی نت‌ها';

  @override
  String get windowClose => 'بستن پنجره';

  @override
  String get windowCloseHint => 'بستن پنجره (Esc).';

  @override
  String get chPianoRollHint => 'باز کردن نت‌های این کانال در پیانو رول.';

  @override
  String get cmdSearchSounds => 'جست‌وجو در صداها';

  @override
  String get cmdRenameChannel => 'تغییر نام کانال';

  @override
  String get cmdMuteInsert => 'بی‌صدا کردن اینسرت';

  @override
  String get cmdSoloInsert => 'تک‌نوازی اینسرت';

  @override
  String get cmdRenameInsert => 'تغییر نام اینسرت';

  @override
  String get keyRackChannel => 'انتخاب کانال بالا یا پایین (با Shift به انتخاب اضافه می‌شود)';

  @override
  String get keyRackStep => 'رفتن به گام‌های کانال‌های انتخاب‌شده';

  @override
  String get keyRackToggle => 'روشن یا خاموش کردن همان گام';

  @override
  String get gestureRoute => 'کلیک روی دکمهٔ مسیر یک اینسرت دیگر';

  @override
  String get gestureRouteRight => 'کلیک راست روی آن';

  @override
  String get mouseSelectStrip => 'انتخاب اینسرت';

  @override
  String get mouseRename => 'تغییر نام';

  @override
  String get mouseRoute => 'فرستادن اینسرت انتخاب‌شده به آنجا';

  @override
  String get mouseSidechain => 'سایدچین، یا فقط همین مسیر';

  @override
  String get keyStrip => 'انتخاب اینسرت کناری';

  @override
  String get keyStripVolume => 'جابه‌جا کردن فیدر آن (با Shift در گام‌های ریز)';

  @override
  String get mouseBrowserPlay => 'پخش صدا؛ باز یا بسته کردن پوشه';

  @override
  String get mouseBrowserDrag => 'گذاشتن صدا در ردیف کانال‌ها یا پلی‌لیست';

  @override
  String get mouseBrowserUse => 'افزودن صدا به ردیف کانال‌ها؛ باز کردن پروژه';

  @override
  String get keyBrowserPlay => 'پخش یا توقف صدا';

  @override
  String get keyBrowserTree => 'حرکت در فهرست؛ چپ و راست پوشه‌ها را باز و بسته می‌کند';

  @override
  String get paramPulseWidthShort => 'پهنای پالس';

  @override
  String get paramResonanceShort => 'رزونانس';

  @override
  String get typeValue => 'نوشتن مقدار…';

  @override
  String get typeValueBad => 'این عددی نیست که این کنترل بفهمد.';

  @override
  String get spokenAudible => 'صدا دارد';

  @override
  String get spokenAudibleSolo => 'صدا دارد، تکی';

  @override
  String get transportPosition => 'جای پخش';

  @override
  String get transportBeatsPerBar => 'ضرب در هر میزان';

  @override
  String get transportBeatUnit => 'واحد ضرب';

  @override
  String mixSlotName(String n) {
    return 'جای افکت $n';
  }

  @override
  String get spokenChannels => 'کانال‌ها';

  @override
  String get spokenStrips => 'ستون‌های میکسر';

  @override
  String get spokenTransport => 'نوار پخش';

  @override
  String get spokenStatus => 'وضعیت';

  @override
  String spokenMuted(String name) {
    return '$name، بی‌صدا';
  }

  @override
  String spokenMissing(String name) {
    return '$name، فایل پیدا نشد';
  }

  @override
  String spokenNotes(String n) {
    return '$n نت';
  }

  @override
  String stepN(String n) {
    return 'گام $n';
  }

  @override
  String mixSlotMenu(String n) {
    return 'منوی جای افکت $n';
  }

  @override
  String get plTrackSolo => 'تکی';

  @override
  String get spokenSounds => 'صداها و فایل‌ها';

  @override
  String spokenOpen(String name) {
    return '$name، باز';
  }

  @override
  String spokenClosed(String name) {
    return '$name، بسته';
  }

  @override
  String get browserClearSearch => 'پاک کردن جست‌وجو';

  @override
  String get settingsContrast => 'کنتراست';

  @override
  String get settingsContrastHint => 'بالا: نوشته‌ها و خط‌های پررنگ‌تر. وقتی ویندوز تم کنتراست دارد، همیشه روشن است.';

  @override
  String get settingsContrastNormal => 'معمولی';

  @override
  String get settingsContrastHigh => 'بالا';

  @override
  String get spokenClips => 'کلیپ‌ها';

  @override
  String spokenNotesOf(String name) {
    return 'نت‌های $name';
  }

  @override
  String get spokenCurve => 'نقطه‌های منحنی';

  @override
  String spokenBar(String bar) {
    return 'میزان $bar';
  }

  @override
  String spokenBeat(String bar, String beat) {
    return 'میزان $bar، ضرب $beat';
  }

  @override
  String spokenStep(String bar, String beat, String step) {
    return 'میزان $bar، ضرب $beat، گام $step';
  }

  @override
  String spokenLengthBars(String n) {
    return 'به طول $n میزان';
  }

  @override
  String spokenLengthSteps(String n) {
    return 'به طول $n گام';
  }

  @override
  String get spokenSlide => 'اسلاید';

  @override
  String spokenClipCount(String n) {
    return '$n کلیپ';
  }

  @override
  String spokenFrom(String what, String where) {
    return '$what، از $where';
  }

  @override
  String spokenPoint(String n, String what) {
    return 'نقطهٔ $n: $what';
  }

  @override
  String get spokenPointDeleted => 'نقطه حذف شد';

  @override
  String get keyTypeValue => 'نوشتن مقدار (پیچ‌ها و فیدرها)';

  @override
  String get keyChange => 'تغییر مقدار کنترلی که صفحه‌کلید روی آن است';

  @override
  String get keyDefault => 'برگشت به مقدار پیش‌فرض';

  @override
  String get keyMenuKey => 'کلید منو / Shift+F10';

  @override
  String get keyMenuOpen => 'باز کردن منوی چیزی که صفحه‌کلید روی آن است یا انتخاب شده';

  @override
  String get keySoloLight => 'تک‌نوازی، وقتی صفحه‌کلید روی چراغ بی‌صدا است';

  @override
  String get autoKeysHint =>
      'چپ و راست نقطه‌ها را انتخاب می‌کند و با Shift نقطه را جابه‌جا می‌کند. بالا و پایین مقدار را عوض می‌کند، Enter نقطه می‌افزاید و Delete آن را حذف می‌کند.';

  @override
  String get keyPointSelect => 'نقطهٔ قبلی یا بعدی';

  @override
  String get keyPointValue => 'تغییر مقدار نقطه';

  @override
  String get keyPointAdd => 'افزودن نقطه بعد از آن';

  @override
  String get mousePointAdd => 'افزودن یا حذف نقطه';

  @override
  String get mousePointMove => 'جابه‌جا کردن نقطه';

  @override
  String get keyPointMove => 'جابه‌جا کردن نقطه در زمان';

  @override
  String get keyOpenClip => 'باز کردن کلیپ انتخاب‌شده';

  @override
  String get mouseGroupAutomation => 'پنجرهٔ اتوماسیون';

  @override
  String get nameSnap => 'چسبندگی';

  @override
  String get nameTarget => 'کانال';

  @override
  String get nameChord => 'آکورد';

  @override
  String get nameScaleRoot => 'پایهٔ گام موسیقی';

  @override
  String get nameScale => 'گام موسیقی';

  @override
  String get menuSampleSong => 'باز کردن آهنگ نمونه';

  @override
  String get tplSong => 'آهنگ نمونه';

  @override
  String get tplDrums => 'درام';

  @override
  String get tplArp => 'آرپژ';

  @override
  String get tplMelody => 'ملودی';

  @override
  String get tplBell => 'زنگ';

  @override
  String get tplEcho => 'پژواک';

  @override
  String get songBeat => 'ریتم';

  @override
  String get songFill => 'پرکنندهٔ درام';

  @override
  String songPart(String part, String section) {
    return '$part: $section';
  }

  @override
  String get songIntro => 'شروع';

  @override
  String get songVerse => 'بخش اول';

  @override
  String get songTheme => 'تم اصلی';

  @override
  String get songBreak => 'آرامش';

  @override
  String get songFinale => 'اوج';

  @override
  String get songEnding => 'پایان';

  @override
  String get songFilterOpens => 'پد: فیلتر باز می‌شود';

  @override
  String get songAutomation => 'اتوماسیون';

  @override
  String songOpened(String key) {
    return 'آهنگ نمونه باز شد. $key آن را پخش می‌کند.';
  }

  @override
  String get guideSampleHint =>
      'یک آهنگ کامل که فقط با همین برنامه ساخته شده: گوش کنید، اجزایش را ببینید و تغییرش بدهید';

  @override
  String get setStorage => 'فضای ذخیره';

  @override
  String get setStorageMedia => 'صداهای پروژه‌های باز شده';

  @override
  String get setStorageMediaHint =>
      'رونوشت‌هایی که از فایل‌های پروژه بیرون آمده‌اند. با باز کردن دوبارهٔ پروژه برمی‌گردند.';

  @override
  String get setStorageTakes => 'برداشت‌های گویندگی';

  @override
  String get setStorageTakesHint =>
      'فایل‌های صدایی که تولید شده‌اند. فقط آن‌هایی پاک می‌شوند که هیچ پروژه‌ای به کار نمی‌برد.';

  @override
  String get setStorageMeasuring => 'در حال اندازه‌گیری…';

  @override
  String setStorageAllUsed(String size) {
    return '$size، همه در حال استفاده';
  }

  @override
  String setStorageUnused(String size, String unused) {
    return '$size، $unused لازم نیست';
  }

  @override
  String get setStorageEmpty => 'چیزی ذخیره نشده';

  @override
  String get setStorageClear => 'پاک کردن آنچه لازم نیست';

  @override
  String setStorageFreed(String size) {
    return '$size آزاد شد.';
  }

  @override
  String get setStorageOther => 'یک پنجرهٔ دیگر Edner records 6 باز است. برای آزاد کردن فضا آن را ببندید.';

  @override
  String setStorageUnreadable(String name) {
    return '«$name» خوانده نمی‌شود؛ برای همین فایل‌هایی که شاید به کار ببرد نگه داشته می‌شوند.';
  }

  @override
  String get setStorageTakesTitle => 'برداشت‌های بی‌استفاده پاک شوند؟';

  @override
  String setStorageTakesMessage(String count, String size) {
    return '$count برداشت ($size) در هیچ پروژه‌ای که Edner records 6 می‌شناسد نیست: نه در پروژهٔ باز و گام‌های واگرد آن، نه در پروژه‌های اخیر و نه در پوشهٔ پروژه‌ها. بعد از پاک شدن برنمی‌گردند.';
  }

  @override
  String get setStorageDelete => 'پاک شود';

  @override
  String fileDropOpen(String name) {
    return 'رها کنید تا پروژهٔ «$name» باز شود';
  }

  @override
  String fileDropMidi(String name) {
    return 'رها کنید تا فایل MIDI «$name» وارد شود';
  }

  @override
  String get setErrorLog => 'گزارش خطاها';

  @override
  String get setErrorLogHint => 'خطاهای برنامه در فایلی روی همین کامپیوتر نوشته می‌شوند. چیزی به جایی فرستاده نمی‌شود.';

  @override
  String get setErrorLogEmpty => 'خطایی نیست';

  @override
  String get instPlugin => 'افزونه';

  @override
  String get plugInstall => 'نصب افزونه';

  @override
  String get plugInstallHint =>
      'فایل‌های VST3، CLAP و VST2 (‎.vst3، ‎.clap، ‎.dll) یا فایل ZIP آن‌ها. می‌توانید آن‌ها را روی پنجره هم رها کنید.';

  @override
  String get plugInstallPick => 'انتخاب فایل…';

  @override
  String get fileKindPlugin => 'افزونه‌ها و نصب‌کننده‌ها';

  @override
  String get plugInstalling => 'در حال نصب…';

  @override
  String plugInstallDone(String names) {
    return 'نصب شد: $names';
  }

  @override
  String get plugInstallFailed => 'همه‌چیز نصب نشد';

  @override
  String plugInstallNothing(String file) {
    return '$file: افزونه‌ای برای ویندوز در آن نیست.';
  }

  @override
  String plugInstallArchive(String file) {
    return '$file باز نشد. یا خراب است یا رمز دارد.';
  }

  @override
  String plugInstallWrite(String file, String why) {
    return '$file کپی نشد: $why اگر افزونه در حال استفاده است، برنامه را دوباره باز کنید و باز امتحان کنید.';
  }

  @override
  String get plugOld =>
      'افزونهٔ ۳۲ بیتی است. فقط افزونهٔ ۶۴ بیتی اجرا می‌شود؛ شاید سازنده‌اش نسخهٔ تازه‌تری داشته باشد.';

  @override
  String get plugInstallerTitle => 'این فایل یک نصب‌کننده است';

  @override
  String plugInstallerMessage(String file) {
    return '$file برنامه‌ای است که خودش افزونه را نصب می‌کند. فقط اگر به منبع آن اعتماد دارید اجرایش کنید. وقتی کارش تمام شد، «جست‌وجوی افزونه‌ها» را بزنید.';
  }

  @override
  String get plugInstallerStart => 'اجرای نصب‌کننده';

  @override
  String get plugInstallerRunning => 'وقتی نصب تمام شد: تنظیمات › افزونه‌ها › جست‌وجوی افزونه‌ها.';

  @override
  String plugInstallerFailed(String file) {
    return '$file اجرا نشد.';
  }

  @override
  String fileDropPlugin(String name) {
    return 'رها کنید تا افزونهٔ «$name» نصب شود';
  }

  @override
  String get listSeparator => '، ';

  @override
  String get plugTitle => 'افزونه‌ها';

  @override
  String get plugOpenWindow => 'باز کردن پنجرهٔ خودش';

  @override
  String get plugOpenWindowHint => 'پنجرهٔ خود افزونه، کنار برنامه.';

  @override
  String plugWindowFailed(String name, String why) {
    return '$name نتوانست پنجره‌اش را باز کند: $why';
  }

  @override
  String get plugParameters => 'پارامترهای افزونه';

  @override
  String get plugTryAgain => 'تلاش دوباره';

  @override
  String get plugStartAnyway => 'با این حال اجرا شود';

  @override
  String get plugLoading => 'در حال راه‌اندازی…';

  @override
  String get plugMissing => 'این افزونه روی این کامپیوتر نصب نیست. تنظیماتش در پروژه می‌ماند.';

  @override
  String get plugBlocked => 'برنامه هنگام راه‌اندازی این افزونه بسته شد؛ برای همین دوباره اجرا نشد.';

  @override
  String plugFailed(String why) {
    return 'افزونه اجرا نشد: $why';
  }

  @override
  String plugLatency(String samples) {
    return 'تأخیر: $samples نمونه';
  }

  @override
  String plugLatencyMs(String samples, String ms) {
    return 'تأخیر: $samples نمونه ($ms میلی‌ثانیه)';
  }

  @override
  String get plugLatencyHint =>
      'زمانی که افزونه برای نگاه به جلو لازم دارد. میکسر بقیهٔ صداها را هم‌اندازه عقب می‌اندازد.';

  @override
  String get plugSearch => 'جست‌وجوی پارامتر';

  @override
  String get plugNoParams => 'این افزونه پارامتری برای نمایش ندارد.';

  @override
  String get plugNoMatch => 'پارامتری با این نام نیست.';

  @override
  String get plugMenuNone => 'افزونه‌ای پیدا نشد';

  @override
  String get plugMenuScan => 'جست‌وجوی افزونه‌ها';

  @override
  String get plugLooking => 'در حال جست‌وجوی افزونه‌ها…';

  @override
  String plugFound(String count) {
    return 'افزونه‌های پیداشده: $count';
  }

  @override
  String get plugNever => 'هنوز جست‌وجو نشده';

  @override
  String get plugScan => 'جست‌وجوی افزونه‌ها';

  @override
  String get plugScanHint => 'هر فایل در پردازه‌ای جدا باز می‌شود تا افزونهٔ خراب به برنامه آسیب نزند.';

  @override
  String get plugScanAll => 'بررسی دوبارهٔ همهٔ فایل‌ها';

  @override
  String plugScanning(String done, String total, String file) {
    return '$done از $total: $file';
  }

  @override
  String get plugStop => 'توقف';

  @override
  String get plugFolders => 'پوشه‌های استاندارد';

  @override
  String get plugFoldersHint => 'جایی که نصب‌کننده‌ها افزونه‌ها را می‌گذارند.';

  @override
  String get plugMyFolders => 'پوشه‌های دیگر';

  @override
  String get plugAddFolder => 'افزودن پوشه…';

  @override
  String get plugRemoveFolder => 'حذف';

  @override
  String plugUnreadable(String count) {
    return 'فایل‌های خوانده‌نشده: $count';
  }

  @override
  String get plugSwitchedOff => 'خاموش‌شده';

  @override
  String get plugSwitchedOffHint => 'برنامه هنگام راه‌اندازی آن بسته شد.';

  @override
  String get plugAllow => 'اجازهٔ دوباره';

  @override
  String plugBlockedNotice(String name) {
    return 'برنامه هنگام راه‌اندازی $name بسته شد؛ برای همین خاموش است. از تنظیمات › افزونه‌ها می‌توانید دوباره اجازه دهید.';
  }

  @override
  String docSavedPlugins(String name, String plugins) {
    return '«$name» ذخیره شد، ولی این افزونه‌ها پاسخ ندادند و تنظیمات قبلی‌شان ماند: $plugins';
  }

  @override
  String exportSkipped(String names) {
    return 'این افزونه‌ها در خروجی نیستند، چون اجرا نشدند: $names';
  }

  @override
  String get plugInstalled => 'افزونه‌های نصب‌شده';

  @override
  String get fileKindProjects => 'پروژه‌ها';

  @override
  String importTitle(String program) {
    return 'بازشده از $program';
  }

  @override
  String importDone(String name, String program) {
    return '«$name» از $program باز شد.';
  }

  @override
  String importIntro(String name) {
    return '«$name» حالا یک پروژهٔ تازهٔ Edner records 6 است؛ برای نگه داشتنش آن را ذخیره کنید. فایل اصلی دست نخورده است. تفاوت‌ها با نسخهٔ اصلی:';
  }

  @override
  String get importMissingPlugin => 'افزونه‌هایی که نصب نیستند';

  @override
  String get importMissingPluginText =>
      'با تنظیماتشان در آهنگ می‌مانند ولی صدایی ندارند. نصبشان کنید، از تنظیمات › افزونه‌ها پیدایشان کنید و فایل را دوباره باز کنید.';

  @override
  String get importFreshPlugin => 'افزونه‌هایی با قالب دیگر';

  @override
  String get importFreshPluginText =>
      'تنظیمات داخل آهنگ برای قالبی غیر از قالب نصب‌شده است؛ برای همین با تنظیمات پیش‌فرض شروع می‌کنند.';

  @override
  String get importReplaced => 'جایگزین‌شده با ابزارهای خودمان';

  @override
  String get importReplacedText =>
      'این‌ها جزئی از آن برنامه‌اند و فقط همان‌جا اجرا می‌شوند. نزدیک‌ترین ابزار اینجا به جایشان نشسته، پس صدایشان فرق دارد.';

  @override
  String get importSound => 'صداهای داخلی به جای صداهای آن برنامه';

  @override
  String get importSoundText => 'این صداها همراه آن برنامه می‌آیند و در این رایانه پیدا نشدند.';

  @override
  String get importDropped => 'کنار گذاشته‌شده';

  @override
  String get importDroppedText => 'اینجا چیزی که همان کار را بکند نیست.';

  @override
  String get importAutomation => 'اتوماسیون‌های کنار گذاشته‌شده';

  @override
  String get importAutomationText => 'پارامترهایی که این‌ها حرکت می‌دادند اینجا وجود ندارند.';

  @override
  String get importSignature => 'کسر میزان';

  @override
  String get importSignatureText =>
      'آهنگ اینجا یک کسر میزان دارد؛ این تغییرها کنار گذاشته شدند. جای نت‌ها عوض نشده است.';

  @override
  String get importSession => 'نمای Session';

  @override
  String get importSessionText => 'در این فایل چیزی چیده نشده بود؛ صحنه‌هایش پشت سر هم در پلی‌لیست قرار گرفتند.';

  @override
  String get importMerged => 'کانال‌های میکسر';

  @override
  String importMergedText(String count, String limit) {
    return '$count کانال با کانال مقصدشان یکی شد: میکسر اینجا $limit کانال دارد.';
  }

  @override
  String importErrUnreadable(String name, String program) {
    return '«$name» خوانده نشد؛ یا خراب است یا پروژهٔ $program نیست.';
  }

  @override
  String importErrLocked(String name, String program) {
    return '«$name» با نسخهٔ آزمایشی $program ذخیره شده و قفل است؛ برنامه‌های دیگر نمی‌توانند آن را بخوانند. آن را در نسخهٔ کامل باز کنید، دوباره ذخیره کنید و باز امتحان کنید.';
  }

  @override
  String get aboutTrademarks =>
      'VST نشان تجاری ثبت‌شدهٔ Steinberg Media Technologies GmbH است. FL Studio، REAPER، Ableton و LMMS نام‌های متعلق به صاحبان خودشان هستند. Edner records 6 هیچ وابستگی یا تأییدیه‌ای از هیچ‌کدام ندارد.';

  @override
  String get importSilent => 'ترک‌های بدون ساز';

  @override
  String get importSilentText =>
      'در نسخهٔ اصلی چیزی این نت‌ها را نمی‌نواخت، یا دستگاهی بیرون از برنامه می‌نواخت. کانال‌هایشان خاموش است؛ برای شنیدن، سازی انتخاب و روشنشان کنید.';

  @override
  String importSessionLeftText(String count) {
    return '$count کلیپ نمای Session جزء چیدمان آهنگ نیست و کنار گذاشته شد.';
  }

  @override
  String get narrService => 'سرویس صدا';

  @override
  String get narrServiceHint =>
      'VoiceStudio روی رایانهٔ خودتان اجرا می‌شود. بقیه از راه اینترنت می‌خوانند، با کلید API بخش «هوش مصنوعی · MCP».';

  @override
  String narrCloudReady(String service) {
    return 'آماده · $service';
  }

  @override
  String narrCloudNoKey(String service) {
    return 'هنوز کلید API برای $service وارد نشده';
  }

  @override
  String narrCloudOffline(String service) {
    return 'به $service وصل نمی‌شود';
  }

  @override
  String narrCloudVoiceHint(String service) {
    return 'صداهای $service.';
  }

  @override
  String narrCloudNote(String service) {
    return 'متنی که خوانده می‌شود به $service فرستاده می‌شود و هزینهٔ آن با حساب شماست. این صدا را هوش مصنوعی می‌سازد؛ جایی که منتشرش می‌کنید این را بگویید.';
  }

  @override
  String get panelAssistant => 'دستیار هوش مصنوعی';

  @override
  String histAssistant(String what) {
    return 'هوش مصنوعی: $what';
  }

  @override
  String get aiToolProject => 'نگاه به پروژه';

  @override
  String get aiToolNotes => 'خواندن نت‌ها';

  @override
  String get aiToolSong => 'تنظیم آهنگ';

  @override
  String get aiToolAddChannels => 'افزودن کانال';

  @override
  String get aiToolSetChannels => 'تغییر کانال‌ها';

  @override
  String get aiToolPattern => 'نوشتن الگو';

  @override
  String get aiToolArrange => 'چیدن آهنگ';

  @override
  String get aiToolDelete => 'حذف';

  @override
  String get aiToolClear => 'پاک کردن موسیقی';

  @override
  String get aiToolPlay => 'پخش';

  @override
  String get aiToolStop => 'توقف پخش';

  @override
  String get aiToolWriteText => 'نوشتن متن گوینده';

  @override
  String get aiToolEditText => 'ویرایش متن گوینده';

  @override
  String get aiToolVoices => 'نگاه به صداها';

  @override
  String get aiToolSpeak => 'خواندن متن گوینده';

  @override
  String get aiToolDuck => 'پایین آوردن موسیقی زیر صدا';

  @override
  String get aiToolMakeAudio => 'ساختن فایل صوتی';

  @override
  String get aiIntro =>
      'بگویید چه می‌خواهید بشنوید. دستیار نت، صدا و گویندگی را داخل پروژهٔ خودتان می‌نویسد. کارهایش را می‌شود واگرد کرد، به‌جز تمپو و میزان‌نما.';

  @override
  String get aiExamples => 'برای نمونه';

  @override
  String get aiExampleBeat => 'یک بیت لوفای آرام با درامز، بیس و پیانو الکتریک بساز، ۱۶ میزان';

  @override
  String get aiExampleNarration => 'یک متن کوتاه برای شروع پادکستم بنویس، بخوانش و موسیقی ملایم زیرش بگذار';

  @override
  String get aiExampleMore => 'به آهنگی که دارم یک ملودی و یک قسمت آرام اضافه کن';

  @override
  String get aiNoKeyYet =>
      'دستیار یک کلید لازم دارد. کلید API یکی از ChatGPT،‏ Claude،‏ Gemini،‏ Grok یا DeepSeek را در تنظیمات وارد کنید؛ یکی کافی است.';

  @override
  String get aiEnterKey => 'وارد کردن کلید…';

  @override
  String get aiOpenSettings => 'تنظیمات هوش مصنوعی…';

  @override
  String get aiMessage => 'پیام';

  @override
  String get aiPlaceholder => 'چه بسازد؟';

  @override
  String get aiSend => 'فرستادن';

  @override
  String get aiSendHint => 'Enter می‌فرستد و Shift+Enter خط تازه می‌سازد.';

  @override
  String get aiStop => 'توقف';

  @override
  String get aiStopHint => 'دستیار را متوقف می‌کند. کارهایی که تا اینجا کرده می‌ماند.';

  @override
  String get aiNewChat => 'گفتگوی تازه';

  @override
  String get aiNewChatHint => 'این گفتگو را فراموش می‌کند؛ پروژه همان‌طور می‌ماند.';

  @override
  String aiThinking(String secs) {
    return 'در حال فکر کردن… $secs ثانیه';
  }

  @override
  String get aiYou => 'شما';

  @override
  String get aiService => 'سرویس هوش مصنوعی';

  @override
  String get aiModel => 'مدل';

  @override
  String get aiStopped => 'متوقف شد.';

  @override
  String get aiRetry => 'تلاش دوباره';

  @override
  String get aiCutOff => 'پاسخ بیش از اندازه بلند شد و بریده شد. برای ادامه بنویسید «ادامه بده».';

  @override
  String aiRefused(String service) {
    return '$service به این درخواست پاسخ نداد.';
  }

  @override
  String aiTooMany(String n) {
    return 'بعد از $n دور متوقف شد. برای ادامه بنویسید «ادامه بده».';
  }

  @override
  String get aiOtherProject => 'پروژهٔ دیگری باز شد و کار متوقف شد.';

  @override
  String aiErrOffline(String service) {
    return 'به $service وصل نمی‌شود. اتصال اینترنت را ببینید.';
  }

  @override
  String aiErrKey(String service) {
    return '$service کلید API را نمی‌پذیرد. آن را در تنظیمات ببینید.';
  }

  @override
  String aiErrCredit(String service) {
    return 'اعتبار حساب $service تمام شده است.';
  }

  @override
  String aiErrBusy(String service) {
    return '$service شلوغ است یا به سقف حساب شما رسیده. کمی بعد دوباره تلاش کنید.';
  }

  @override
  String aiErrRejected(String service, String error) {
    return '$service درخواست را نپذیرفت: $error';
  }

  @override
  String aiErrTimeout(String service) {
    return '$service به‌موقع پاسخ نداد.';
  }

  @override
  String aiErrServer(String service, String error) {
    return '$service خطا داد: $error';
  }

  @override
  String get settingsSectionAi => 'هوش مصنوعی · MCP';

  @override
  String get aiKeysNote =>
      'هر سرویس کلید جدای خودش را دارد که در سایت همان سرویس ساخته و هزینه‌اش همان‌جا پرداخت می‌شود. کلید روی همین رایانه می‌ماند، در ویندوز برای حساب شما رمزنگاری می‌شود و فقط به سرویس خودش فرستاده می‌شود. آنچه برای دستیار می‌نویسید و شرح پروژه به سرویسی می‌رود که انتخاب کرده‌اید.';

  @override
  String aiKeyOf(String service) {
    return 'کلید API برای $service';
  }

  @override
  String get aiKeyDoesAll => 'موسیقی و صدای گوینده';

  @override
  String get aiKeyDoesSound => 'صدای گوینده، آهنگ و افکت صوتی؛ گفت‌وگو ندارد';

  @override
  String get aiKeyWorks => 'کار می‌کند';

  @override
  String get aiKeyDoesMusic => 'موسیقی و متن گوینده؛ صدا ندارد';

  @override
  String get aiKeyGet => 'گرفتن کلید';

  @override
  String get aiKeySave => 'ذخیره';

  @override
  String get aiKeyRemove => 'حذف';

  @override
  String aiKeyRemoveOf(String service) {
    return 'حذف کلید $service';
  }

  @override
  String get aiKeyNone => 'بدون کلید';

  @override
  String get aiKeySaved => 'ذخیره شده';

  @override
  String get aiKeyChecking => 'در حال بررسی…';

  @override
  String aiKeyGood(String n) {
    return 'کار می‌کند · $n مدل';
  }

  @override
  String aiModelOf(String service) {
    return 'مدل $service';
  }

  @override
  String get mcpServer => 'سرور MCP';

  @override
  String get mcpServerHint =>
      'می‌گذارد برنامه‌های هوش مصنوعی روی همین رایانه، مثل Claude Code،‏ Codex یا Gemini CLI، در پروژهٔ باز موسیقی و گویندگی بسازند. از بیرون این رایانه چیزی نمی‌تواند وصل شود.';

  @override
  String get mcpRunning => 'در حال اجرا';

  @override
  String get mcpStarting => 'در حال شروع…';

  @override
  String mcpClient(String name) {
    return 'وصل شده: $name';
  }

  @override
  String mcpFailed(String port) {
    return 'درگاه $port در حال استفاده است. یکی دیگر انتخاب کنید.';
  }

  @override
  String get mcpPort => 'درگاه';

  @override
  String get mcpPortBad => 'عددی از 1024 تا 65535 بنویسید.';

  @override
  String get mcpAddress => 'نشانی';

  @override
  String get mcpCopyFor => 'رونوشت تنظیم برای';

  @override
  String get mcpCopyForHint => 'رمز ورود در آن است؛ به کسی نشان ندهید.';

  @override
  String get mcpOther => 'بقیه (JSON)';

  @override
  String get mcpCopiedCommand => 'رونوشت شد. آن را در ترمینال اجرا کنید.';

  @override
  String mcpCopiedConfig(String file) {
    return 'رونوشت شد. آن را در $file بگذارید.';
  }

  @override
  String get mcpCopiedOther => 'رونوشت شد. آن را در تنظیمات MCP آن برنامه بگذارید.';

  @override
  String get mcpNewSecret => 'رمز تازه';

  @override
  String get mcpNewSecretHint => 'برنامه‌هایی که قبلاً تنظیم شده‌اند باید دوباره تنظیم شوند.';

  @override
  String get mcpWebNote =>
      'سایت‌های ChatGPT،‏ Claude،‏ Gemini،‏ Grok و DeepSeek به برنامه‌ای روی رایانهٔ شما دسترسی ندارند. برای کار با آن‌ها در اینجا، کلید API را در بالا وارد کنید.';

  @override
  String get guideAssistant => 'از هوش مصنوعی کمک بگیرید';

  @override
  String get guideAssistantText =>
      'کلید یکی از سرویس‌ها را در تنظیمات وارد کنید، دستیار را باز کنید و بنویسید چه می‌خواهید. کانال و الگو و گویندگی می‌سازد که بعد خودتان می‌توانید تغییرشان دهید.';

  @override
  String get histAddPreset => 'افزودن پریست';

  @override
  String get histImportScore => 'وارد کردن نت';

  @override
  String get presetTitle => 'پریست FL Studio';

  @override
  String presetChannel(String name) {
    return '«$name» به ردیف کانال‌ها اضافه شد.';
  }

  @override
  String presetChannels(String count) {
    return '$count کانال به ردیف کانال‌ها اضافه شد.';
  }

  @override
  String presetEffects(String insert, String count) {
    return 'افکت‌های اضافه‌شده به $insert: $count.';
  }

  @override
  String presetNoRoom(String insert, String count) {
    return 'افکت‌هایی که در $insert جای خالی نداشتند: $count.';
  }

  @override
  String presetNothing(String name) {
    return 'در «$name» چیزی نیست که این برنامه بتواند به کار ببرد.';
  }

  @override
  String get presetNear => 'نسخهٔ اصلی جزئی از FL Studio است؛ این نزدیک‌ترین معادل اینجاست.';

  @override
  String presetErrUnreadable(String name) {
    return '«$name» خوانده نشد؛ یا خراب است یا پریست FL Studio نیست.';
  }

  @override
  String get scoreImportTitle => 'وارد کردن نت';

  @override
  String scoreErrUnreadable(String name) {
    return '«$name» خوانده نشد؛ یا خراب است یا فایل نت FL Studio نیست.';
  }

  @override
  String importErrEmptyZip(String name) {
    return 'در «$name» نه پروژه‌ای از برنامه‌های دیگر هست و نه افزونه‌ای. اگر پروژهٔ Edner records 6 در آن است، اول فایل ZIP را باز کنید.';
  }

  @override
  String get browserAddPreset => 'افزودن به پروژه';

  @override
  String get browserImportScore => 'وارد کردن نت';

  @override
  String get browserOpenArchive => 'باز کردن';

  @override
  String get browserBringOver => 'چطور بیاورمش؟';

  @override
  String get browserKindPreset => 'پریست FL Studio: برای افزودن به پروژه دوبار کلیک کنید';

  @override
  String get browserKindScore => 'فایل نت FL Studio: برای وارد کردن دوبار کلیک کنید';

  @override
  String get browserKindArchive => 'فایل ZIP: برای باز کردن پروژه یا افزونهٔ داخلش دوبار کلیک کنید';

  @override
  String browserKindClosed(String program) {
    return 'پروژهٔ $program: دوبار کلیک کنید تا روش آوردنش را ببینید';
  }

  @override
  String fileDropScore(String name) {
    return 'رها کنید تا نت «$name» وارد شود';
  }

  @override
  String fileDropPreset(String name) {
    return 'رها کنید تا پریست «$name» اضافه شود';
  }

  @override
  String fileDropClosed(String program, String name) {
    return '«$name» را فقط $program می‌خواند. رها کنید تا روش آوردن آهنگ را ببینید';
  }

  @override
  String closedTitle(String program) {
    return 'آهنگ‌های $program';
  }

  @override
  String closedIntro(String program) {
    return '$program پروژه‌هایش را در قالبی بسته ذخیره می‌کند و هیچ برنامهٔ دیگری نمی‌تواند آن‌ها را بخواند. با این حال آهنگ به اینجا می‌رسد؛ از راه فایلی که خود $program برای برنامه‌های دیگر می‌سازد:';
  }

  @override
  String get closedCubase =>
      'آهنگ را در Cubase باز کنید و File › Export › DAWproject را بزنید. همهٔ نسخه‌های Cubase 15 این گزینه را دارند؛ Cubase Pro و Artist هم از نسخهٔ 14.0.20.';

  @override
  String get closedStudioOne =>
      'در Studio One اول Song › Copy External Files و بعد File › Convert To › DAWproject File را بزنید. نسخهٔ Professional از 6.5 این گزینه را دارد.';

  @override
  String get closedDaw =>
      'فایل ‎.dawproject را اینجا باز کنید. ترک‌ها، نت‌ها، صداها، سطح‌ها و تنظیمات بیشتر افزونه‌ها همراهش می‌آیند.';

  @override
  String get closedOlder =>
      'در نسخه‌های قدیمی‌تر، از نت‌ها خروجی MIDI و از هر ترک خروجی WAV بگیرید. فایل MIDI را روی همین پنجره و فایل‌های WAV را روی پلی‌لیست رها کنید.';

  @override
  String get closedGarageAudio =>
      'خود GarageBand فقط صدا می‌نویسد: Share › Export Song to Disk را بزنید. برای گرفتن ترک‌ها به‌صورت جدا، هر بار یکی را Solo کنید.';

  @override
  String get closedGarageNotes =>
      'برای نت‌ها، پروژه را در Logic Pro باز کنید که پروژه‌های GarageBand را می‌خواند، و از آنجا خروجی MIDI بگیرید.';

  @override
  String get closedLogicNotes =>
      'در Logic Pro همه چیز را انتخاب کنید و File › Export › Selection as MIDI File را بزنید: این‌ها نت‌ها هستند.';

  @override
  String get closedLogicAudio => 'File › Export › All Tracks as Audio Files را بزنید: این هم صدا.';

  @override
  String get closedProTools =>
      'در Pro Tools از نت‌ها خروجی MIDI و از هر ترک یک فایل صوتی جدا بگیرید؛ همه از ابتدای جلسه.';

  @override
  String get closedDrop => 'فایل MIDI را روی همین پنجره و فایل‌های صوتی را روی پلی‌لیست رها کنید؛ همه در ابتدای آهنگ.';

  @override
  String get closedChoose => 'باز کردن فایل خروجی…';

  @override
  String get formatsTitle => 'فایل‌های برنامه‌های دیگر';

  @override
  String get formatsMenu => 'فرمت‌های پشتیبانی‌شده';

  @override
  String get formatsOpen => 'به‌صورت پروژه باز می‌شوند';

  @override
  String get formatsAdd => 'به پروژهٔ باز اضافه می‌شوند';

  @override
  String get formatsExport => 'خروجی گرفتن از برنامهٔ خودشان لازم است';

  @override
  String get formatsDaw => 'Cubase، Studio One، Bitwig Studio';

  @override
  String get formatsPreset => 'پریست‌های FL Studio';

  @override
  String get formatsScore => 'فایل‌های نت FL Studio';

  @override
  String get formatsMidi => 'فایل‌های MIDI';

  @override
  String get formatsZip => 'همهٔ این‌ها می‌توانند همراه صداهایشان داخل یک فایل ZIP هم باشند.';

  @override
  String get formatsNote =>
      'از فایل › باز کردن استفاده کنید یا فایل را روی همین پنجره رها کنید. افزونه‌ها اگر اینجا نصب باشند کار می‌کنند. سازها و افکت‌هایی که فقط در آن برنامه‌اند با نزدیک‌ترین معادل جایگزین می‌شوند و فهرستی می‌گوید چه چیزی عوض شده است. فایل اصلی دست نمی‌خورد.';

  @override
  String formatsHow(String program) {
    return 'روش آوردن آهنگ از $program را نشان می‌دهد.';
  }

  @override
  String get guideProjects => 'پروژه‌های خودتان را بیاورید';

  @override
  String get guideProjectsText =>
      'آهنگ‌های FL Studio، FL Studio Mobile، Ableton Live، REAPER و LMMS همین‌جا باز می‌شوند و آهنگ‌های Cubase، Studio One و Bitwig از راه DAWproject.';

  @override
  String get tourMenu => 'تور آشنایی';

  @override
  String get tourTitle => 'تور آشنایی';

  @override
  String get tourSkip => 'رد کردن تور';

  @override
  String get tourSkipHint => 'تور را تمام می‌کند. همیشه از منوی راهنما در دسترس است.';

  @override
  String get tourBack => 'قبلی';

  @override
  String get tourNext => 'بعدی';

  @override
  String get tourBegin => 'شروع تور';

  @override
  String get tourFinish => 'شروع آهنگ‌سازی';

  @override
  String get tourHide => 'دیگر نشان نده';

  @override
  String get tourHideHint => 'تور هنگام شروع برنامه باز نمی‌شود. همیشه از منوی راهنما در دسترس است.';

  @override
  String tourStep(String step, String count) {
    return 'گام $step از $count';
  }

  @override
  String get tourWelcome => 'به Edner records 6 خوش آمدید';

  @override
  String get tourWelcomeText =>
      'یک استودیوی کامل: ساز، گام‌نواز، پیانو رول، پلی‌لیست و میکسر. این تور کوتاه نشان می‌دهد هر چیز کجاست و آهنگ‌هایی را که در برنامهٔ دیگری شروع کرده‌اید چطور بیاورید.';

  @override
  String get tourWelcomeKeys => 'با کلیدهای جهت‌دار جلو و عقب بروید؛ Esc تور را تمام می‌کند.';

  @override
  String get tourTransport => 'پخش، توقف، ضبط';

  @override
  String get tourTransportText =>
      'نوار بالا همیشه جلوی چشم است. «الگو» همان الگویی را پخش می‌کند که رویش کار می‌کنید و «آهنگ» کل آهنگ را. کنارشان تمپو و جای پخش است: برای تغییر هر عدد آن را بکشید.';

  @override
  String get tourRack => 'ضرب از اینجا شروع می‌شود';

  @override
  String get tourRackText =>
      'هر سطر یک صدا و هر خانه یک گام است. خانه‌ها را با کلیک روشن و پخش کنید: ضرب آماده است. دکمهٔ «کانال» سینث، درام‌ماشین، افزونه و سمپل اضافه می‌کند.';

  @override
  String get tourBrowser => 'صداها و فایل‌های شما';

  @override
  String get tourBrowserText =>
      'صداهای آماده، پوشه‌های خودتان، ضبط‌ها و پروژه‌ها. با کلیک بشنوید و بعد به ردیف کانال‌ها یا پلی‌لیست بکشید.';

  @override
  String get tourPiano => 'ملودی و آکورد';

  @override
  String get tourPianoText =>
      'نت‌های کانالی که در ردیف کانال‌ها انتخاب شده است. کلیک نت اضافه می‌کند، لبهٔ راست طولش را تعیین می‌کند و کلیک راست حذفش می‌کند.';

  @override
  String get tourPlaylist => 'از الگو تا آهنگ';

  @override
  String get tourPlaylistText =>
      'زمان به سمت راست می‌رود. الگوها، فایل‌های صوتی و اتوماسیون را روی ترک‌ها بگذارید، جابه‌جا و تکرارشان کنید تا آهنگ کامل شود.';

  @override
  String get tourMixer => 'سطح، فضا، افکت';

  @override
  String get tourMixerText =>
      'هر کانال به یک اینسرت میکسر می‌رود؛ شمارهٔ کوچک کنارش در ردیف کانال‌ها می‌گوید کدام. آنجا سطح صدا، پن و تا ده افکت می‌گیرد.';

  @override
  String get tourNarration => 'صدایی که حرف می‌زند';

  @override
  String get tourNarrationText =>
      'متن بنویسید، صدا را انتخاب و تولید کنید. برداشت‌ها به ترک خودشان می‌روند و هنگام حرف زدن، صدای موسیقی خودش کم می‌شود.';

  @override
  String get tourAssistant => 'کمک بخواهید';

  @override
  String get tourAssistantText =>
      'کلید یک سرویس هوش مصنوعی را در تنظیمات وارد کنید و بنویسید چه می‌خواهید: ضرب، خط باس یا میکس. هر چه بسازد قابل تغییر و برگشت است.';

  @override
  String get tourProjects => 'پروژه‌های خودتان را بیاورید';

  @override
  String get tourEnd => 'آماده‌اید';

  @override
  String get tourEndText =>
      'این نوار هر چیزی را که نشانگر ماوس رویش باشد توضیح می‌دهد. راهنمای سریع و همین تور در منوی راهنما هستند.';

  @override
  String get tourOpenProject => 'باز کردن پروژه…';

  @override
  String get tourOpenProjectHint => 'پروژهٔ خودتان، از همین برنامه یا برنامه‌ای دیگر';

  @override
  String get tourKeyPanel => 'نمایش یا پنهان کردن این پنل';

  @override
  String get syncTitle => 'دستگاه‌ها و همگام‌سازی';

  @override
  String get syncMenu => 'دستگاه‌ها و همگام‌سازی…';

  @override
  String get syncIntro =>
      'آهنگ‌ها و فایل‌ها روی دستگاه‌های شما یکسان می‌مانند، تا وقتی برنامه روی هر دو باز است. مستقیم و رمزگذاری‌شده از شبکهٔ خودتان رد می‌شوند: نه حساب کاربری لازم است، نه فضای ابری.';

  @override
  String get syncThisDevice => 'این دستگاه';

  @override
  String get syncPower => 'همگام‌سازی';

  @override
  String get syncOff => 'خاموش';

  @override
  String get syncOn => 'روشن';

  @override
  String get syncName => 'نام';

  @override
  String get syncNameHint => 'نامی که دستگاه‌های دیگر شما این دستگاه را با آن می‌شناسند';

  @override
  String get syncStarting => 'در حال شروع…';

  @override
  String get syncFailed => 'همگام‌سازی شروع نشد: شبکه اجازه نداد. دلیلش در گزارش خطاهاست.';

  @override
  String get syncNoNetwork => 'این دستگاه به شبکه‌ای وصل نیست.';

  @override
  String syncReady(String address) {
    return 'آماده در $address';
  }

  @override
  String get syncDevices => 'دستگاه‌های من';

  @override
  String get syncNoDevices => 'هنوز دستگاهی نیست. پایین همین صفحه اضافه کنید.';

  @override
  String get syncNow => 'همگام کن';

  @override
  String get syncStop => 'توقف';

  @override
  String get syncForget => 'فراموش کن';

  @override
  String get syncForgetTitle => 'این دستگاه فراموش شود؟';

  @override
  String syncForgetText(String name) {
    return '«$name» و این دستگاه دیگر یکسان نگه داشته نمی‌شوند. فایل‌ها روی هر دو می‌مانند.';
  }

  @override
  String get syncStConnecting => 'در حال اتصال…';

  @override
  String get syncStComparing => 'در حال مقایسهٔ فایل‌ها…';

  @override
  String syncStReceiving(String file) {
    return 'دریافت $file';
  }

  @override
  String syncStSending(String file) {
    return 'فرستادن $file';
  }

  @override
  String syncStSame(String when) {
    return 'همه‌چیز یکسان است · $when';
  }

  @override
  String get syncStNear => 'وصل';

  @override
  String get syncStAway => 'در این شبکه پیدا نشد';

  @override
  String syncStAwaySince(String when) {
    return 'در این شبکه پیدا نشد · آخرین همگامی $when';
  }

  @override
  String get syncErrUnreachable =>
      'جوابی نیامد. آیا برنامه آنجا باز است، همگام‌سازی روشن است و هر دو روی یک وای‌فای هستند؟ فایروال هم می‌تواند مانع باشد.';

  @override
  String get syncErrStranger => 'در آن نشانی دستگاه دیگری جواب داد؛ برای همین چیزی فرستاده نشد.';

  @override
  String get syncErrSelf => 'این کدِ همین دستگاه است. کد روی صفحهٔ دستگاه دیگر را اسکن کنید.';

  @override
  String get syncErrUnpaired => 'این دستگاه را فراموش کرده است. اینجا هم فراموشش کنید و دوباره اضافه کنید.';

  @override
  String get syncErrBusy => 'همین حالا مشغول است. چند لحظهٔ دیگر خودش ادامه می‌دهد.';

  @override
  String get syncErrVersion => 'نسخهٔ برنامه روی آن فرق دارد. هر دو را به‌روز کنید.';

  @override
  String get syncErrRefused =>
      'نپذیرفت، یا کد قدیمی است. هر کد برای یک دستگاه است: کدی را که الان روی صفحه است به کار ببرید.';

  @override
  String get syncErrClosed =>
      'اول «دستگاه‌ها و همگام‌سازی» را روی دستگاه دیگر باز کنید؛ فقط آن وقت می‌شود از آن درخواست کرد.';

  @override
  String get syncErrFailed => 'نیمه‌کاره ماند. آنچه رسیده می‌ماند و دفعهٔ بعد از همان‌جا ادامه می‌دهد.';

  @override
  String syncProblems(String count) {
    return 'کپی نشد: $count';
  }

  @override
  String get syncPrHeld => 'روی دستگاه دیگر باز است';

  @override
  String get syncPrChanged => 'در این فاصله عوض شد؛ دفعهٔ بعد';

  @override
  String get syncPrDamaged => 'خراب رسید؛ دفعهٔ بعد';

  @override
  String syncPrFailed(String detail) {
    return 'نوشته نشد ($detail)';
  }

  @override
  String get syncPrPath => 'پوشه‌اش آنجا خاموش است';

  @override
  String syncMore(String count) {
    return 'و $count مورد دیگر';
  }

  @override
  String syncSkipped(String folder) {
    return 'دست‌نخورده ماند: پوشهٔ «$folder» روی یکی از دو دستگاه نیست. شاید درایوی وصل نیست؟';
  }

  @override
  String syncKeptBoth(String files) {
    return 'روی هر دو عوض شده بود؛ هر دو نسخه نگه داشته شد: $files';
  }

  @override
  String syncNewer(String name) {
    return 'از آهنگ باز «$name» نسخهٔ تازه‌تری روی دستگاه دیگر هست.';
  }

  @override
  String get syncNewerLoad => 'باز کردن نسخهٔ تازه';

  @override
  String get syncNewerUnsaved =>
      'این آهنگ تغییرهای ذخیره‌نشده دارد. باز کردن نسخهٔ تازه‌تر آن‌ها را از بین می‌برد. اگر اول ذخیره کنید، هر دو نسخه می‌ماند.';

  @override
  String get syncNewerSave => 'ذخیره و نگه داشتن هر دو';

  @override
  String get syncNewerDrop => 'تغییرهای من دور ریخته شود';

  @override
  String get syncAdd => 'افزودن دستگاه';

  @override
  String get syncAddText =>
      'روی دستگاه دیگر هم «دستگاه‌ها و همگام‌سازی» را باز و روشن کنید. گوشی این کد را اسکن می‌کند؛ کامپیوتر زیر «نزدیک» پیدا می‌شود.';

  @override
  String get syncAddTextPhone =>
      'روی کامپیوتر «دستگاه‌ها و همگام‌سازی» را باز و روشن کنید و کد روی صفحه‌اش را اسکن کنید.';

  @override
  String get syncAddOff => 'برای افزودن دستگاه، همگام‌سازی را روشن کنید.';

  @override
  String get syncCode => 'کد QR برای جفت کردن دستگاه دیگر با این دستگاه';

  @override
  String get syncShowCode => 'نمایش کد من';

  @override
  String get syncHideCode => 'پنهان کردن کد من';

  @override
  String get syncScan => 'اسکن کد';

  @override
  String get syncByAddress => 'با نشانی…';

  @override
  String get syncAddressTitle => 'نشانی دستگاه دیگر';

  @override
  String get syncAddressBad => 'مثل 192.168.1.20، همان که دستگاه دیگر نشان می‌دهد.';

  @override
  String get syncNearby => 'نزدیک';

  @override
  String get syncLooking => 'در حال گشتن این شبکه…';

  @override
  String get syncConnect => 'اتصال';

  @override
  String get syncAsking => 'در حال درخواست…';

  @override
  String get syncCompareTitle => 'عدد یکی است؟';

  @override
  String syncCompareText(String name) {
    return 'به صفحهٔ «$name» نگاه کنید. فقط وقتی همین عدد را نشان می‌دهد وصل کنید.';
  }

  @override
  String get syncCompareYes => 'یکی است';

  @override
  String get syncCompareNo => 'نه';

  @override
  String get syncConnectTitle => 'به این دستگاه وصل شود؟';

  @override
  String syncConnectText(String name) {
    return 'این پیوند مال «$name» است. از آن به بعد آهنگ‌ها و فایل‌های هر دو یکسان نگه داشته می‌شوند. فقط اگر دستگاه خودتان است این کار را بکنید.';
  }

  @override
  String get syncFailedTitle => 'وصل نشد';

  @override
  String get syncWhat => 'چه چیزهایی یکسان بماند';

  @override
  String get syncFoProjects => 'پروژه‌ها';

  @override
  String get syncFoExports => 'آهنگ‌های خروجی';

  @override
  String get syncFoRecordings => 'ضبط‌ها';

  @override
  String get syncFoShared => 'فایل‌های مشترک (هر نوع)';

  @override
  String get syncFoTemplates => 'الگوها';

  @override
  String get syncFoNarration => 'برداشت‌های گفتار';

  @override
  String get syncFoNarrationHint => 'پروژه‌ها کپی برداشت‌هایشان را دارند؛ این به‌ندرت لازم می‌شود.';

  @override
  String get syncRemoves => 'آنچه روی دستگاه دیگر حذف شد اینجا هم حذف شود';

  @override
  String get syncRemovesHint =>
      'فایل‌های حذف‌شده ۳۰ روز در «نسخه‌های قبلی» می‌مانند. اگر خاموش باشد، فایل سر جایش می‌ماند.';

  @override
  String get syncAddFiles => 'افزودن فایل…';

  @override
  String get syncAddFilesHint => 'هر فایلی را در پوشهٔ مشترک کپی می‌کند تا به همهٔ دستگاه‌های شما برود.';

  @override
  String get syncAnyFile => 'هر فایلی';

  @override
  String syncAdded(String count) {
    return 'فایل اضافه شد: $count';
  }

  @override
  String get syncOpenShared => 'پوشهٔ مشترک';

  @override
  String get syncOlder => 'نسخه‌های قبلی…';

  @override
  String get syncOlderTitle => 'نسخه‌های قبلی';

  @override
  String get syncOlderText => 'آنچه دستگاه دیگری اینجا جایگزین یا حذف کرده، تا ۳۰ روز.';

  @override
  String get syncOlderNone => 'هنوز چیزی نیست.';

  @override
  String get syncRestore => 'برگردان';

  @override
  String get syncRestoreLabel => 'بازگردانده';

  @override
  String syncRestored(String name) {
    return 'با نام «$name» برگشت.';
  }

  @override
  String syncRestoreFailed(String detail) {
    return 'برگردانده نشد: $detail';
  }

  @override
  String syncElsewhere(String count) {
    return 'آهنگ‌های شما در پوشه‌های دیگر که همگام نمی‌شوند: $count';
  }

  @override
  String get syncBring => 'کپی در پروژه‌ها';

  @override
  String get syncBringHint =>
      'آن‌ها را در پوشهٔ پروژه‌ها کپی می‌کند. از آن به بعد «پروژه‌های اخیر» کپی‌ها را باز می‌کند؛ اصل‌ها سر جایشان می‌مانند.';

  @override
  String get syncWeb => 'گوشی بدون برنامه';

  @override
  String get syncWebText =>
      'صفحه‌ای در مرورگر هر گوشی باز می‌کند، آیفون هم: گوش دادن به آهنگ‌ها، ذخیره کردنشان و فرستادن فایل به اینجا. هر کس کد را داشته باشد می‌تواند، و آنچه از این صفحه رد می‌شود رمزگذاری نشده است: روی وای‌فای خودتان به کار ببرید و بعد خاموشش کنید.';

  @override
  String get syncWebPage => 'صفحه';

  @override
  String get syncWebCode => 'کد QR برای باز کردن صفحه';

  @override
  String get syncWebCopy => 'کپی نشانی';

  @override
  String get syncWebCopied => 'نشانی کپی شد.';

  @override
  String syncWebFailed(String detail) {
    return 'صفحه باز نشد: $detail';
  }

  @override
  String get syncFirewall =>
      'وقتی ویندوز می‌پرسد برنامه اجازهٔ استفاده از شبکه را دارد یا نه، برای شبکه‌های خصوصی اجازه بدهید.';

  @override
  String syncNewsDone(String name, String received, String sent) {
    return '$name: $received دریافت، $sent ارسال.';
  }

  @override
  String syncNewsPaired(String name) {
    return 'به $name وصل شد.';
  }

  @override
  String syncNewsUpload(String file) {
    return '$file از صفحهٔ مرورگر رسید.';
  }

  @override
  String get syncBarOn => 'همگام';

  @override
  String get syncBarHint => 'دستگاه‌ها و همگام‌سازی: برای دیدن فهرست دستگاه‌ها کلیک کنید';

  @override
  String get syncBarWeb => 'صفحه';

  @override
  String webIntro(String name) {
    return 'از $name. گوش بدهید، ذخیره کنید یا چیزی بفرستید.';
  }

  @override
  String get webSongs => 'آهنگ‌ها';

  @override
  String get webEmpty => 'هنوز چیزی اینجا نیست.';

  @override
  String get webSave => 'ذخیره';

  @override
  String get webSend => 'فرستادن فایل';

  @override
  String get webSendHint => 'ضبط، آهنگ، متن ترانه: هر چیزی.';

  @override
  String get webSending => 'در حال فرستادن';

  @override
  String get webSent => 'فرستاده شد.';

  @override
  String get webFailed => 'نشد. آیا صفحه هنوز روی کامپیوتر روشن است؟';

  @override
  String get scanTitle => 'اسکن کد';

  @override
  String get scanText => 'دوربین را رو به کد روی صفحهٔ دیگر بگیرید.';

  @override
  String get scanOther => 'این کد از Edner records 6 نیست.';

  @override
  String get scanNoCamera => 'دوربین باز نشد. در تنظیمات گوشی اجازه بدهید، یا از «نزدیک» وصل شوید.';

  @override
  String get phoneSongs => 'آهنگ‌ها';

  @override
  String get phoneDevices => 'دستگاه‌ها';

  @override
  String get phoneOptions => 'تنظیمات';

  @override
  String get phoneEmpty =>
      'هنوز آهنگی نیست. در «دستگاه‌ها» کامپیوترتان را وصل کنید تا هر چه آنجا ساخته‌اید بیاید. یا در استودیو یکی بسازید.';

  @override
  String get phoneConnect => 'اتصال دستگاه';

  @override
  String get phoneProjects => 'پروژه‌ها';

  @override
  String get phoneAudio => 'صدا';

  @override
  String get phoneOther => 'فایل‌های دیگر';

  @override
  String phonePlay(String name) {
    return 'پخش $name';
  }

  @override
  String get phonePause => 'مکث';

  @override
  String get phoneStudio => 'استودیو';

  @override
  String get phoneNew => 'آهنگ تازه';

  @override
  String get phoneOpenStudio => 'باز کردن در استودیو';

  @override
  String get phoneStudioNote =>
      'استودیو برای صفحهٔ بزرگ و ماوس ساخته شده است. روی گوشی کوچک است: برای یک تغییر خوب است، نه برای یک آهنگ کامل.';

  @override
  String get phoneShare => 'اشتراک‌گذاری…';

  @override
  String get phoneShareFailed => 'هیچ برنامه‌ای اینجا این فایل را نمی‌گیرد.';

  @override
  String get phoneDelete => 'حذف';

  @override
  String phoneDeleteText(String name) {
    return '«$name» ۳۰ روز به «نسخه‌های قبلی» همین دستگاه می‌رود. روی دستگاه‌های دیگر می‌ماند، مگر آنجا هم‌حذف روشن باشد.';
  }

  @override
  String phonePlayFailed(String detail) {
    return 'پخش نشد: $detail';
  }

  @override
  String get phoneLibrary => 'کتابخانه';

  @override
  String get phoneSaveName => 'نام آهنگ';

  @override
  String phoneMoreFor(String name) {
    return 'بیشتر برای $name';
  }

  @override
  String get phoneSearch => 'جستجو';

  @override
  String get histDuplicateSection => 'تکثیر بخش';

  @override
  String get histCopySection => 'کپی بخش';

  @override
  String get histMoveSection => 'جابه‌جایی بخش';

  @override
  String get histDeleteSection => 'حذف بخش';

  @override
  String get histAddChord => 'افزودن آکورد';

  @override
  String get histSetChords => 'تنظیم آکوردها';

  @override
  String get histEditChord => 'ویرایش آکورد';

  @override
  String get histDeleteChord => 'حذف آکورد';

  @override
  String get histAddLyric => 'افزودن متن ترانه';

  @override
  String get histEditLyric => 'ویرایش متن ترانه';

  @override
  String get histDeleteLyric => 'حذف متن ترانه';

  @override
  String get histAddComment => 'افزودن کامنت';

  @override
  String get histEditComment => 'ویرایش کامنت';

  @override
  String get histDeleteComment => 'حذف کامنت';

  @override
  String get plSectionDuplicate => 'تکثیر بخش';

  @override
  String get plSectionCopyToEnd => 'کپی بخش به انتهای آهنگ';

  @override
  String get plSectionMoveBefore => 'انتقال بخش به پیش از';

  @override
  String get plSectionMoveToEnd => 'انتقال بخش به انتهای آهنگ';

  @override
  String get plSectionCopyBefore => 'کپی بخش به پیش از';

  @override
  String get plSectionDelete => 'حذف بخش';

  @override
  String get plSectionLoop => 'تکرار پخش این بخش';

  @override
  String get plSectionMenuHint =>
      'هر بخش از نشانگر خودش تا نشانگر بعدی است. جابه‌جایی یا کپی آن همهٔ ترک‌ها، اتوماسیون، آکوردها، متن ترانه و کامنت‌های داخلش را می‌برد.';

  @override
  String get plLanes => 'لایه‌ها';

  @override
  String get plLanesHint => 'نمایش یا پنهان‌کردن ترک آکورد، ترک متن ترانه و کامنت‌ها';

  @override
  String get laneChords => 'آکوردها';

  @override
  String get laneLyrics => 'متن ترانه';

  @override
  String get laneComments => 'کامنت‌ها';

  @override
  String get laneHint => 'دوبار کلیک برای افزودن، کشیدن برای جابه‌جایی، کلیک راست برای گزینه‌های بیشتر';

  @override
  String get chordAddTitle => 'آکورد';

  @override
  String get chordAddHelp => 'نماد آکورد، مثلاً Am7، F#، Bbmaj7، Dsus4 یا C/E';

  @override
  String chordInvalid(String text) {
    return '«$text» آکوردی نیست که برنامه بشناسد.';
  }

  @override
  String get chordEdit => 'تغییر آکورد…';

  @override
  String get chordDelete => 'حذف آکورد';

  @override
  String get chordClear => 'پاک‌کردن ترک آکورد';

  @override
  String get lyricAddTitle => 'متن ترانه';

  @override
  String get lyricEdit => 'ویرایش متن ترانه…';

  @override
  String get lyricDelete => 'حذف متن ترانه';

  @override
  String get commentAddTitle => 'کامنت';

  @override
  String get commentEdit => 'ویرایش کامنت…';

  @override
  String get commentReply => 'پاسخ…';

  @override
  String get commentResolve => 'علامت انجام‌شده';

  @override
  String get commentReopen => 'بازکردن دوباره';

  @override
  String get commentDelete => 'حذف کامنت';

  @override
  String commentBy(String author, String text) {
    return '$author: $text';
  }

  @override
  String get laneAddChordHere => 'افزودن آکورد در اینجا…';

  @override
  String get laneAddLyricHere => 'افزودن متن ترانه در اینجا…';

  @override
  String get laneAddCommentHere => 'افزودن کامنت در اینجا…';

  @override
  String get histRestoreVersion => 'بازگرداندن نسخه';

  @override
  String get versionRestored =>
      'نسخه بازگردانده شد. Undo این تغییر را برمی‌گرداند و نسخه‌های بعدی در تاریخچه می‌مانند.';

  @override
  String get versionSuffix => '(نسخهٔ قدیمی)';

  @override
  String get versionTitle => 'تاریخچهٔ نسخه‌ها';

  @override
  String get menuVersionHistory => 'تاریخچهٔ نسخه‌ها…';

  @override
  String get versionIntro =>
      'در هر ذخیره، و هر چند دقیقه هنگام کار، یک نسخه نگه داشته می‌شود. می‌توانید به هر نسخه گوش دهید، آن را بازگردانید یا به‌عنوان پروژهٔ جدید ذخیره کنید. هیچ نسخهٔ بعدی پاک نمی‌شود.';

  @override
  String get versionUnreadable => 'این نسخه خوانده نشد.';

  @override
  String versionToday(String time) {
    return 'امروز $time';
  }

  @override
  String versionYesterday(String time) {
    return 'دیروز $time';
  }

  @override
  String get versionKindSaved => 'ذخیره‌شده';

  @override
  String get versionKindAuto => 'خودکار';

  @override
  String get versionKindRestored => 'بازگردانده';

  @override
  String get versionListen => 'گوش‌دادن';

  @override
  String get versionStop => 'توقف';

  @override
  String get versionRestore => 'بازگرداندن';

  @override
  String get versionSaveAs => 'ذخیره به‌عنوان پروژهٔ جدید…';

  @override
  String get versionNone => 'هنوز نسخه‌ای نیست.';

  @override
  String versionSummary(int bars, int tracks, int channels) {
    return '$bars میزان · $tracks ترک · $channels کانال';
  }

  @override
  String get menuSetlists => 'ست‌لیست‌ها…';

  @override
  String get menuNextSong => 'آهنگ بعدی ست‌لیست';

  @override
  String get menuPreviousSong => 'آهنگ قبلی ست‌لیست';

  @override
  String get setlistTitle => 'ست‌لیست‌ها';

  @override
  String get setlistIntro =>
      'آهنگ‌ها به ترتیب اجرا، برای تمرین یا اجرای زنده. آهنگ را از اینجا باز کنید؛ «فایل › آهنگ بعدی» ادامهٔ فهرست را باز می‌کند.';

  @override
  String get setlistNew => 'ست‌لیست جدید';

  @override
  String get setlistDefaultName => 'ست‌لیست من';

  @override
  String get setlistRename => 'تغییر نام';

  @override
  String get setlistDelete => 'حذف';

  @override
  String setlistDeleteMessage(String name) {
    return 'ست‌لیست «$name» حذف شود؟ خود آهنگ‌ها می‌مانند.';
  }

  @override
  String get setlistNone => 'هنوز ست‌لیستی نیست.';

  @override
  String get setlistEmpty => 'پروژهٔ آهنگ‌هایتان را اضافه کنید.';

  @override
  String get setlistAddSongs => 'افزودن آهنگ…';

  @override
  String get setlistRemoveSong => 'برداشتن';

  @override
  String get setlistUp => 'بالا';

  @override
  String get setlistDown => 'پایین';

  @override
  String get setlistNotes => 'یادداشت…';

  @override
  String get setlistOpenSong => 'بازکردن آهنگ';

  @override
  String get setlistExport => 'خروجی ست‌لیست…';

  @override
  String get setlistMissing => 'فایل پیدا نشد.';

  @override
  String setlistSummary(int count, String time) {
    return '$count آهنگ · $time';
  }

  @override
  String setlistExporting(int n, int count, String title) {
    return 'در حال خروجی $n از $count: $title';
  }

  @override
  String setlistExported(int count) {
    return '$count آهنگ خروجی گرفته شد، هر کدام یک فایل.';
  }

  @override
  String setlistExportedAll(int count, String combined) {
    return '$count آهنگ خروجی گرفته شد، هر کدام یک فایل و همه با هم در $combined.';
  }

  @override
  String setlistExportFailed(String names) {
    return 'از این آهنگ‌ها خروجی گرفته نشد: $names';
  }

  @override
  String get menuExportDawProject => 'خروجی برای برنامه‌های دیگر (DAWproject)…';

  @override
  String get dawExporting => 'در حال نوشتن فایل DAWproject…';

  @override
  String get dawExportFailed => 'فایل DAWproject نوشته نشد';

  @override
  String dawExported(String name) {
    return '$name آماده است';
  }

  @override
  String get dawExportedBody =>
      'آن را در Bitwig Studio، Studio One، Cubase یا هر برنامه‌ای که DAWproject می‌خواند باز کنید. نت‌ها، کلیپ‌های صوتی، مارکرها، تمپو، سطح صدا و پن منتقل می‌شوند.';

  @override
  String get dawNoteInstruments =>
      'سازهای Edner records 6 همین‌جا می‌مانند: ترک‌ها با نت‌هایشان می‌رسند و ساز را در برنامهٔ دیگر انتخاب می‌کنید. برای حفظ صدا، Stems هم خروجی بگیرید.';

  @override
  String get dawNoteEffects => 'افکت‌های میکسر در فایل نیستند.';

  @override
  String get dawNoteAutomation => 'کلیپ‌های اتوماسیون در فایل نیستند.';

  @override
  String get dawNotePattern => 'چیزی روی پلی‌لیست نیست: الگوها را آنجا بگذارید تا منتقل شوند.';

  @override
  String dawNoteBuiltin(String name) {
    return 'صدای داخلی «$name» روی پلی‌لیست منتقل نشد (فقط فایل‌ها منتقل می‌شوند).';
  }

  @override
  String dawNotePitch(String name) {
    return '«$name»: تغییر پیچ منتقل نشد.';
  }

  @override
  String dawNoteGain(String name) {
    return '«$name»: گین کلیپ منتقل نشد.';
  }

  @override
  String dawNoteMissing(String names) {
    return 'صداهایی که پیدا نشدند: $names';
  }

  @override
  String get histComp => 'Comping برداشت‌ها';

  @override
  String get plTrackTakes => 'برداشت‌ها و Comping…';

  @override
  String compTitle(String track) {
    return 'برداشت‌ها: $track';
  }

  @override
  String get compIntro =>
      'هر بار ضبط روی این ترک یک لایه است. روی یک لایه بکشید تا آن برداشت در همان بخش پخش شود؛ با کلیک، آن لایه برای بخش زیر موس انتخاب می‌شود. ردیف بالا نشان می‌دهد چه چیزی پخش می‌شود.';

  @override
  String get compNone =>
      'این ترک هنوز ضبطی ندارد. اینسرت آن را در میکسر Arm کنید و در حالت آهنگ ضبط کنید؛ هر بار ضبط یک برداشت می‌شود.';

  @override
  String get compResult => 'نتیجه';

  @override
  String get compPlay => 'پخش';

  @override
  String get compStop => 'توقف';

  @override
  String get presetCatBass => 'بیس';

  @override
  String get presetCatLead => 'لید';

  @override
  String get presetCatPad => 'پد';

  @override
  String get presetCatKeys => 'کلاویه';

  @override
  String get presetCatPluck => 'زخمه‌ای';

  @override
  String get presetCatBrass => 'بادی برنجی';

  @override
  String get presetCatStrings => 'زهی';

  @override
  String get presetCatBells => 'زنگ';

  @override
  String get presetCatOrganMenu => 'ارگ';

  @override
  String get presetCatArp => 'آرپژ';

  @override
  String get presetCatPercussion => 'کوبه‌ای';

  @override
  String get presetCatFx => 'افکت صوتی';

  @override
  String get presetInit => 'خام (بدون تنظیم)';

  @override
  String get genMenu => 'ساخت قطعه یا نمونه…';

  @override
  String get genTitle => 'ساختن';

  @override
  String get genModePart => 'قطعه';

  @override
  String get genModeSample => 'نمونه';

  @override
  String get genIntroPart =>
      'یک قطعه‌ی درام، بیس، آکورد، ملودی یا پد در کلید، تمپو و آکوردهای آهنگ می‌نویسد. روی همین رایانه ساخته می‌شود و مدلی لازم ندارد.';

  @override
  String get genIntroSample =>
      'از روی توصیف، یک تک‌ضرب یا لوپ در کلید و تمپوی آهنگ با سینت‌ها و درام‌های خود برنامه می‌سازد. فایل MIDI هم کنارش ذخیره می‌شود.';

  @override
  String get genPromptHint => 'توصیف کنید: بیس فانک شلوغ، ریتم هیپ‌هاپ آرام…';

  @override
  String get genPromptRead => 'از روی توصیف';

  @override
  String get genRole => 'ساز';

  @override
  String get genRoleDrums => 'درام';

  @override
  String get genRoleBass => 'بیس';

  @override
  String get genRoleChords => 'آکورد';

  @override
  String get genRoleMelody => 'ملودی';

  @override
  String get genRolePad => 'پد';

  @override
  String get genStyle => 'سبک';

  @override
  String get genMatch => 'هماهنگ با آهنگ';

  @override
  String get genMatchHint => 'سازی که آهنگ ندارد، سبکی مناسب تمپو، و کلید و انرژی آهنگ را انتخاب می‌کند.';

  @override
  String get genKey => 'کلید';

  @override
  String genKeyDetected(String key) {
    return 'از آهنگ پیدا شد: $key';
  }

  @override
  String get genKeyGuess => 'آهنگ هنوز نتی ندارد: کلید را انتخاب کنید.';

  @override
  String get genEnergy => 'انرژی';

  @override
  String get genCalm => 'آرام';

  @override
  String get genMedium => 'متوسط';

  @override
  String get genBusy => 'شلوغ';

  @override
  String get genRegister => 'محدوده';

  @override
  String get genLow => 'بم';

  @override
  String get genMid => 'میانه';

  @override
  String get genHigh => 'زیر';

  @override
  String get genRange => 'کجا';

  @override
  String get genRangeLoop => 'محدوده‌ی تکرار';

  @override
  String genRangeSection(String name) {
    return 'بخش: $name';
  }

  @override
  String get genRangeSong => 'کل آهنگ';

  @override
  String genRangeBars(int n) {
    return '$n میزان از محل پخش';
  }

  @override
  String get genTarget => 'روی';

  @override
  String get genTargetNew => 'یک ترک تازه';

  @override
  String genTargetReplace(String track) {
    return 'جایگزینی روی $track';
  }

  @override
  String get genOutput => 'به‌صورت';

  @override
  String get genOutputNotes => 'نت (MIDI)';

  @override
  String get genOutputAudio => 'صدا';

  @override
  String get genWriteChords => 'آکوردها را در ترک آکورد بنویس';

  @override
  String get genGenerate => 'بساز';

  @override
  String get genAgain => 'نسخه‌ی دیگر';

  @override
  String get genWorking => 'در حال ساخت…';

  @override
  String genDonePart(String name, int bars) {
    return 'اضافه شد: $name، $bars میزان. با واگرد برمی‌گردد.';
  }

  @override
  String get genNothing => 'در این محدوده چیزی برای نواختن نیست.';

  @override
  String genFailed(String error) {
    return 'ساخته نشد: $error';
  }

  @override
  String get genKind => 'نوع';

  @override
  String get genOneShot => 'تک‌ضرب';

  @override
  String get genLoop => 'لوپ';

  @override
  String get genBars => 'میزان';

  @override
  String genSound(String name) {
    return 'صدا: $name';
  }

  @override
  String get genMakeSample => 'ساخت نمونه';

  @override
  String get genListen => 'شنیدن';

  @override
  String get genAddToSong => 'افزودن به آهنگ';

  @override
  String get genShowFile => 'نمایش فایل';

  @override
  String genSampleSaved(String name) {
    return '$name ذخیره شد (WAV و MIDI).';
  }

  @override
  String genTempoNote(String bpm) {
    return 'تمپو $bpm از آهنگ.';
  }

  @override
  String get histGenerate => 'ساختن';

  @override
  String get menuTools => 'ابزارها';

  @override
  String get mixMenu => 'میکس و مسترینگ…';

  @override
  String get mixTitle => 'میکس و مسترینگ';

  @override
  String get mixIntro =>
      'میکس خودکار به هر بخش یک اینسرت، اکولایزر، کمپرسور، فضا و سطح صدای اندازه‌گیری‌شده می‌دهد. مسترینگ یک زنجیره‌ی پایانی روی مستر می‌گذارد و آن را به بلندی هدف می‌رساند. هر دو با یک واگرد برمی‌گردند و افکت‌ها قابل ویرایش می‌مانند.';

  @override
  String get mixAuto => 'میکس خودکار';

  @override
  String get mixStyle => 'سبک';

  @override
  String get mixRun => 'میکس کن';

  @override
  String get mixReverbBus => 'ریورب خودکار';

  @override
  String get mixDelayBus => 'دیلی خودکار';

  @override
  String mixDone(int count) {
    return '$count اینسرت میکس شد.';
  }

  @override
  String get mixNotMeasured =>
      'سطح‌ها اندازه‌گیری نشد (موتور صدا در دسترس نیست)؛ مسیر، اکولایزر، کمپرسور و ارسال‌ها تنظیم شد.';

  @override
  String mixLine(String name, String role, String measured, String target) {
    return '$name ($role): $measured ← $target LUFS';
  }

  @override
  String get mixRoleKick => 'کیک';

  @override
  String get mixRoleSnare => 'اسنیر';

  @override
  String get mixRoleHats => 'هت';

  @override
  String get mixRolePerc => 'کوبه‌ای';

  @override
  String get mixRoleDrums => 'درام';

  @override
  String get mixRoleBass => 'بیس';

  @override
  String get mixRoleKeys => 'کلاویه';

  @override
  String get mixRolePad => 'پد';

  @override
  String get mixRoleLead => 'لید';

  @override
  String get mixRoleVocal => 'وکال';

  @override
  String get mixRoleAudio => 'صدا';

  @override
  String get masterTitle => 'مسترینگ با یک کلیک';

  @override
  String get masterStyle => 'رنگ صدا';

  @override
  String get masterTarget => 'بلندی';

  @override
  String get masterTargetStreaming => 'پخش آنلاین (−۱۴ LUFS)';

  @override
  String get masterTargetLoud => 'بلند (−۱۰ LUFS)';

  @override
  String get masterTargetClub => 'کلاب (−۸ LUFS)';

  @override
  String get masterTargetPodcast => 'پادکست (−۱۶ LUFS)';

  @override
  String get masterTargetDynamic => 'پویا (−۱۸ LUFS)';

  @override
  String get masterRun => 'مستر کن';

  @override
  String masterDone(String lufs, String peak) {
    return 'مستر شد: $lufs LUFS، اوج واقعی $peak dBTP.';
  }

  @override
  String get masterNoRoom => 'مستر به چهار جای افکت خالی پشت سر هم نیاز دارد.';

  @override
  String get masterSilent => 'آهنگ بی‌صداست: چیزی برای مستر کردن نیست.';

  @override
  String get mixWorking => 'در حال رندر و اندازه‌گیری…';

  @override
  String get histAutoMix => 'میکس خودکار';

  @override
  String get histMaster => 'مسترینگ';

  @override
  String get autoMixNothing => 'هنوز چیزی برای میکس نیست: هیچ کانالی نت و هیچ ترکی صدا ندارد.';

  @override
  String get toolsMenu => 'ابزارهای صدا…';

  @override
  String get toolsTitle => 'ابزارهای صدا';

  @override
  String get toolsWorking => 'در حال کار…';

  @override
  String get toolsAnalyzing => 'در حال شنیدن تمپو، کلید و آکوردها…';

  @override
  String get toolsListening => 'در حال نوشتن نت‌ها…';

  @override
  String get toolsSeparating => 'در حال جداسازی…';

  @override
  String get toolsAnalysis => 'چه چیزی در آن هست';

  @override
  String get toolsTempo => 'تمپو';

  @override
  String get toolsNoPulse => 'ضرب ثابتی ندارد';

  @override
  String toolsOrKey(String key) {
    return 'یا $key';
  }

  @override
  String get toolsChords => 'آکوردها';

  @override
  String get toolsLoudness => 'بلندی';

  @override
  String get toolsPeak => 'اوج';

  @override
  String get toolsTruePeak => 'اوج واقعی';

  @override
  String get toolsClipping => 'کلیپ شدن';

  @override
  String get toolsNoClipping => 'پیدا نشد';

  @override
  String toolsClipped(String samples, int regions) {
    return '$samples نمونه‌ی کلیپ‌شده در $regions جا';
  }

  @override
  String get toolsUseTempo => 'این تمپو برای آهنگ';

  @override
  String get toolsWriteChords => 'آکوردها را در ترک آکورد بنویس';

  @override
  String get toolsRepair => 'ترمیم کلیپ';

  @override
  String toolsTempoSet(String bpm) {
    return 'تمپوی آهنگ اکنون $bpm است.';
  }

  @override
  String get toolsNoChords => 'در این کلیپ آکوردی شنیده نشد.';

  @override
  String toolsChordsWritten(int count) {
    return '$count آکورد نوشته شد.';
  }

  @override
  String toolsRepaired(int regions, String peak) {
    return '$regions جا ترمیم شد؛ اوج $peak دسی‌بل است. کلیپ نسخه‌ی ترمیم‌شده را پخش می‌کند (با واگرد برمی‌گردد).';
  }

  @override
  String get toolsToMidi => 'صدا به MIDI';

  @override
  String get toolsMidiMelody => 'ملودی (تک‌صدا)';

  @override
  String get toolsMidiChords => 'آکورد (چندصدا)';

  @override
  String get toolsMidiDrums => 'درام';

  @override
  String get toolsNoNotes => 'نتی شنیده نشد.';

  @override
  String toolsMidiDone(int count) {
    return '$count نت روی یک کانال و ترک تازه.';
  }

  @override
  String get toolsStems => 'جداسازی به استم';

  @override
  String get toolsStemsNote =>
      'روی همین رایانه و بدون مدل، بر اساس نوع صدا، محدوده و پن کار می‌کند: درام و بیس خوب جدا می‌شوند، وکال و سازها تقریبی. هر استم روی ترک خودش قرار می‌گیرد (سولو و میوت مثل همیشه)؛ کلیپ اصلی میوت می‌شود.';

  @override
  String get toolsSeparate => 'جدا کن';

  @override
  String get toolsCancel => 'توقف';

  @override
  String toolsStemsDone(int count) {
    return '$count استم روی ترک‌های تازه.';
  }

  @override
  String get stemVocals => 'وکال';

  @override
  String get stemDrums => 'درام';

  @override
  String get stemBass => 'بیس';

  @override
  String get stemOther => 'بقیه';

  @override
  String get stemKick => 'کیک';

  @override
  String get stemSnare => 'اسنیر';

  @override
  String get stemHats => 'های‌هت';

  @override
  String get histDetectChords => 'آکورد از صدا';

  @override
  String get histAudioToMidi => 'صدا به MIDI';

  @override
  String get histSeparate => 'جداسازی استم';

  @override
  String get clipCheckTitle => 'کلیپ شدن';

  @override
  String get clipCheckRun => 'بررسی آهنگ';

  @override
  String get clipCheckRepair => 'ترمیم فایل‌های کلیپ‌شده';

  @override
  String get clipCheckNoMix => 'میکس رندر نشد (موتور صدا در دسترس نیست).';

  @override
  String clipCheckMixClips(String peak) {
    return 'میکس از ۰ دسی‌بل بالاتر می‌رود (اوج واقعی $peak dBTP): مستر را پایین بیاورید یا آهنگ را مستر کنید.';
  }

  @override
  String clipCheckMixOk(String peak) {
    return 'میکس زیر ۰ دسی‌بل می‌ماند (اوج واقعی $peak dBTP).';
  }

  @override
  String get clipCheckFilesOk => 'هیچ فایل صوتی در آهنگ کلیپ نشده است.';

  @override
  String clipCheckFiles(int count) {
    return '$count کلیپ صدای کلیپ‌شده پخش می‌کنند (نمونه‌های کلیپ‌شده):';
  }

  @override
  String clipCheckRepaired(int count) {
    return '$count فایل ترمیم شد؛ کلیپ‌ها نسخه‌ی ترمیم‌شده را پخش می‌کنند.';
  }

  @override
  String get histRepairClipping => 'ترمیم کلیپ';

  @override
  String get toolsMenuSelected => 'ابزارهای صدا برای کلیپ انتخاب‌شده…';

  @override
  String get toolsSelectClip => 'اول یک کلیپ صوتی را در پلی‌لیست انتخاب کنید.';

  @override
  String get aiToolGeneratePart => 'نوشتن یک بخش';

  @override
  String get aiToolMakeSample => 'ساختن نمونه';

  @override
  String get aiToolAutoMix => 'میکس آهنگ';

  @override
  String get aiToolMaster => 'مسترینگ آهنگ';

  @override
  String get aiToolAnalyze => 'گوش دادن به کلیپ صوتی';

  @override
  String get aiToolToMidi => 'نوشتن نت از صدا';

  @override
  String get aiToolStems => 'جدا کردن استم‌ها';

  @override
  String get aiToolHelp => 'خواندن راهنما';

  @override
  String get aiBuiltin => 'داخلی';

  @override
  String get aiLocal => 'مدل محلی';

  @override
  String get aiBuiltinDoes => 'بدون مدل و اینترنت';

  @override
  String get aiLocalDoes => 'روی همین کامپیوتر';

  @override
  String get aiBuiltinNote =>
      'همیشه در دسترس است. درخواست‌های ساده را به فارسی و انگلیسی می‌فهمد، بخش می‌نویسد، نمونه می‌سازد، میکس و مستر می‌کند، صدا را تحلیل می‌کند و طرز کار برنامه را توضیح می‌دهد؛ بعد قدم بعدی را پیشنهاد می‌کند و منتظر «بله» می‌ماند. چیزی از این کامپیوتر بیرون نمی‌رود.';

  @override
  String get aiBuiltinOn => 'همیشه روشن';

  @override
  String get aiLocalNote =>
      'نشانی یک سرور سازگار با OpenAI روی همین کامپیوتر، مثل Ollama، llama.cpp یا LM Studio. برنامه هیچ‌وقت خودش سرور نصب نمی‌کند یا مدلی دانلود نمی‌کند؛ آنچه می‌نویسی روی همین کامپیوتر می‌ماند.';

  @override
  String aiLocalAddressOf(String name) {
    return 'نشانی سرور $name';
  }

  @override
  String get aiLocalGet => 'دریافت Ollama';

  @override
  String get aiLocalNone => 'بدون نشانی';

  @override
  String get aiBuiltinWelcome =>
      'دستیار داخلی پاسخ می‌دهد: بدون مدل و اینترنت کار می‌کند و درخواست‌های کوتاه را می‌فهمد. برای گفتگوی آزاد، یک مدل محلی یا کلید یک سرویس اضافه کنید.';

  @override
  String get aiBuiltinExample1 => 'درام و یک بیس فانک اضافه کن';

  @override
  String get aiBuiltinExample2 => 'میکس لوفای کن، بعد برای استریم مستر کن';

  @override
  String get aiBuiltinExample3 => 'کامپینگ چطور کار می‌کند؟';

  @override
  String get aiAddModel => 'افزودن مدل';

  @override
  String get kilnBuiltin => 'آمپ داخلی. برای صدای یک آمپ یا پدال ضبط‌شده، یک مدل ‎.nam‎ بارگذاری کنید.';

  @override
  String kilnLoading(String name) {
    return 'در حال بارگذاری $name…';
  }

  @override
  String kilnModel(String name, String kind, String rate) {
    return '$name · $kind · $rate کیلوهرتز';
  }

  @override
  String get kilnResampled => 'تبدیل‌شده به نرخ موتور';

  @override
  String kilnProblem(String name, String problem) {
    return '$name بارگذاری نشد: $problem';
  }

  @override
  String get kilnLoadModel => 'بارگذاری مدل…';

  @override
  String get kilnClearModel => 'آمپ داخلی';

  @override
  String get kilnFileKind => 'مدل‌های آمپ';

  @override
  String get kilnTone => 'رنگ صدا';

  @override
  String get kilnToneHint => 'کلین، گرم، متال سفت، کرانچ روشن…';

  @override
  String get kilnToneApply => 'اعمال';

  @override
  String get kilnToneUnknown => 'کلمه‌ای برای رنگ صدا پیدا نشد. مثلاً کلین، کرانچ، متال، گرم، روشن، تاریک، سفت یا چاق.';

  @override
  String kilnToneDone(String words) {
    return 'تنظیم شد از روی: $words';
  }

  @override
  String get kilnNoRoom => 'آمپ تنظیم شد؛ این اینسرت بعد از آن جای خالی برای اکولایزر ندارد.';

  @override
  String get kilnMatch => 'تطبیق با مرجع…';

  @override
  String get kilnMatching => 'در حال شنیدن هر دو…';

  @override
  String get kilnMatchDone => 'اکولایزر بعد از آمپ اکنون از مرجع پیروی می‌کند.';

  @override
  String get kilnMatchNothing => 'چیزی برای مقایسه نیست: ترک یا مرجع بی‌صداست.';

  @override
  String kilnMatchFailed(String problem) {
    return 'تطبیق انجام نشد: $problem';
  }

  @override
  String get histAmpModel => 'مدل آمپ';

  @override
  String get histAmpTone => 'رنگ صدای آمپ';
}
