import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fa.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of L10n
/// returned by `L10n.of(context)`.
///
/// Applications need to include `L10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: L10n.localizationsDelegates,
///   supportedLocales: L10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the L10n.supportedLocales
/// property.
abstract class L10n {
  L10n(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static L10n of(BuildContext context) {
    return Localizations.of<L10n>(context, L10n)!;
  }

  static const LocalizationsDelegate<L10n> delegate = _L10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('fa')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Music Maker 6'**
  String get appTitle;

  /// No description provided for @menuFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get menuFile;

  /// No description provided for @menuEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get menuEdit;

  /// No description provided for @menuView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get menuView;

  /// No description provided for @menuOptions.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get menuOptions;

  /// No description provided for @menuHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get menuHelp;

  /// No description provided for @menuSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings…'**
  String get menuSettings;

  /// No description provided for @menuAbout.
  ///
  /// In en, this message translates to:
  /// **'About Music Maker 6'**
  String get menuAbout;

  /// No description provided for @menuDesignBoard.
  ///
  /// In en, this message translates to:
  /// **'Design board (debug)'**
  String get menuDesignBoard;

  /// No description provided for @menuExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get menuExit;

  /// No description provided for @menuResetLayout.
  ///
  /// In en, this message translates to:
  /// **'Reset panel layout'**
  String get menuResetLayout;

  /// No description provided for @panelChannelRack.
  ///
  /// In en, this message translates to:
  /// **'Channel Rack'**
  String get panelChannelRack;

  /// No description provided for @panelPianoRoll.
  ///
  /// In en, this message translates to:
  /// **'Piano Roll'**
  String get panelPianoRoll;

  /// No description provided for @panelPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get panelPlaylist;

  /// No description provided for @panelMixer.
  ///
  /// In en, this message translates to:
  /// **'Mixer'**
  String get panelMixer;

  /// No description provided for @panelBrowser.
  ///
  /// In en, this message translates to:
  /// **'Browser'**
  String get panelBrowser;

  /// No description provided for @panelBuiltInStage.
  ///
  /// In en, this message translates to:
  /// **'This editor is built in stage {stage} of the roadmap.'**
  String panelBuiltInStage(String stage);

  /// No description provided for @panelMaximize.
  ///
  /// In en, this message translates to:
  /// **'Maximize'**
  String get panelMaximize;

  /// No description provided for @panelRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get panelRestore;

  /// No description provided for @panelFloat.
  ///
  /// In en, this message translates to:
  /// **'Float as window'**
  String get panelFloat;

  /// No description provided for @panelDock.
  ///
  /// In en, this message translates to:
  /// **'Dock back'**
  String get panelDock;

  /// No description provided for @panelClose.
  ///
  /// In en, this message translates to:
  /// **'Close panel'**
  String get panelClose;

  /// No description provided for @panelToggleHint.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the {panel} ({key})'**
  String panelToggleHint(String panel, String key);

  /// No description provided for @transportPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get transportPlay;

  /// No description provided for @transportStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get transportStop;

  /// No description provided for @transportRecord.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get transportRecord;

  /// No description provided for @transportPattern.
  ///
  /// In en, this message translates to:
  /// **'PAT'**
  String get transportPattern;

  /// No description provided for @transportSong.
  ///
  /// In en, this message translates to:
  /// **'SONG'**
  String get transportSong;

  /// No description provided for @transportModeHint.
  ///
  /// In en, this message translates to:
  /// **'Pattern mode plays the current pattern; Song mode plays the playlist.'**
  String get transportModeHint;

  /// No description provided for @transportPlayHint.
  ///
  /// In en, this message translates to:
  /// **'Start or pause playback (Space).'**
  String get transportPlayHint;

  /// No description provided for @transportStopHint.
  ///
  /// In en, this message translates to:
  /// **'Stop and return to the start.'**
  String get transportStopHint;

  /// No description provided for @transportRecordHint.
  ///
  /// In en, this message translates to:
  /// **'Arm recording. Playback then captures notes, automation and audio.'**
  String get transportRecordHint;

  /// No description provided for @transportTempo.
  ///
  /// In en, this message translates to:
  /// **'Tempo'**
  String get transportTempo;

  /// No description provided for @transportTempoHint.
  ///
  /// In en, this message translates to:
  /// **'Tempo in BPM, 20–400. Drag vertically, Shift for fine steps, double-click for 130.'**
  String get transportTempoHint;

  /// No description provided for @transportTap.
  ///
  /// In en, this message translates to:
  /// **'TAP'**
  String get transportTap;

  /// No description provided for @transportTapHint.
  ///
  /// In en, this message translates to:
  /// **'Tap at least twice in time to set the tempo.'**
  String get transportTapHint;

  /// No description provided for @transportTimeHint.
  ///
  /// In en, this message translates to:
  /// **'Song position. Click to switch between bar:beat:tick and minutes:seconds.'**
  String get transportTimeHint;

  /// No description provided for @transportSignature.
  ///
  /// In en, this message translates to:
  /// **'Time signature'**
  String get transportSignature;

  /// No description provided for @transportSignatureHint.
  ///
  /// In en, this message translates to:
  /// **'Time signature. Click the top or bottom number to change it.'**
  String get transportSignatureHint;

  /// No description provided for @transportMetronome.
  ///
  /// In en, this message translates to:
  /// **'Metronome'**
  String get transportMetronome;

  /// No description provided for @transportMetronomeHint.
  ///
  /// In en, this message translates to:
  /// **'Metronome click during playback and recording.'**
  String get transportMetronomeHint;

  /// No description provided for @transportCountIn.
  ///
  /// In en, this message translates to:
  /// **'Count-in'**
  String get transportCountIn;

  /// No description provided for @transportCountInHint.
  ///
  /// In en, this message translates to:
  /// **'Count one bar in before recording starts.'**
  String get transportCountInHint;

  /// No description provided for @transportLoop.
  ///
  /// In en, this message translates to:
  /// **'Loop'**
  String get transportLoop;

  /// No description provided for @transportLoopHint.
  ///
  /// In en, this message translates to:
  /// **'Loop the selected range.'**
  String get transportLoopHint;

  /// No description provided for @transportCpu.
  ///
  /// In en, this message translates to:
  /// **'CPU'**
  String get transportCpu;

  /// No description provided for @transportCpuHint.
  ///
  /// In en, this message translates to:
  /// **'Share of the audio deadline the engine uses. Available once the engine runs (stage 1).'**
  String get transportCpuHint;

  /// No description provided for @transportMemory.
  ///
  /// In en, this message translates to:
  /// **'MEM'**
  String get transportMemory;

  /// No description provided for @transportMemoryHint.
  ///
  /// In en, this message translates to:
  /// **'Memory used by Music Maker 6.'**
  String get transportMemoryHint;

  /// No description provided for @transportThemeHint.
  ///
  /// In en, this message translates to:
  /// **'Switch between dark and light theme.'**
  String get transportThemeHint;

  /// No description provided for @transportSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Open settings.'**
  String get transportSettingsHint;

  /// No description provided for @hintIdle.
  ///
  /// In en, this message translates to:
  /// **'Point at any control to see what it does.'**
  String get hintIdle;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSectionGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsSectionGeneral;

  /// No description provided for @settingsSectionAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsSectionAppearance;

  /// No description provided for @settingsSectionAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get settingsSectionAudio;

  /// No description provided for @settingsSectionNarration.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio'**
  String get settingsSectionNarration;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Interface language. Changes apply immediately.'**
  String get settingsLanguageHint;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'Match system'**
  String get settingsThemeSystem;

  /// No description provided for @settingsScale.
  ///
  /// In en, this message translates to:
  /// **'Interface scale'**
  String get settingsScale;

  /// No description provided for @settingsScaleHint.
  ///
  /// In en, this message translates to:
  /// **'Scales the whole interface from 80% to 150%.'**
  String get settingsScaleHint;

  /// No description provided for @settingsDisplayDigits.
  ///
  /// In en, this message translates to:
  /// **'Digits in time displays'**
  String get settingsDisplayDigits;

  /// No description provided for @settingsDisplayDigitsHint.
  ///
  /// In en, this message translates to:
  /// **'Persian interface only: show transport and time readouts with Persian or Latin digits.'**
  String get settingsDisplayDigitsHint;

  /// No description provided for @settingsDigitsPersian.
  ///
  /// In en, this message translates to:
  /// **'Persian'**
  String get settingsDigitsPersian;

  /// No description provided for @settingsDigitsLatin.
  ///
  /// In en, this message translates to:
  /// **'Latin'**
  String get settingsDigitsLatin;

  /// No description provided for @settingsAudioLater.
  ///
  /// In en, this message translates to:
  /// **'Audio device selection arrives with the engine in stage 1.'**
  String get settingsAudioLater;

  /// No description provided for @settingsNarrationLater.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio integration arrives in stage 7.'**
  String get settingsNarrationLater;

  /// No description provided for @settingsClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get settingsClose;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @aboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String aboutVersion(String version);

  /// No description provided for @aboutDeveloper.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get aboutDeveloper;

  /// No description provided for @aboutEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get aboutEmail;

  /// No description provided for @aboutWebsite.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get aboutWebsite;

  /// No description provided for @aboutEngine.
  ///
  /// In en, this message translates to:
  /// **'Audio engine'**
  String get aboutEngine;

  /// No description provided for @aboutEngineValue.
  ///
  /// In en, this message translates to:
  /// **'{name} {version} · {ppq} PPQ'**
  String aboutEngineValue(String name, String version, String ppq);

  /// No description provided for @aboutEngineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not loaded'**
  String get aboutEngineUnavailable;

  /// No description provided for @aboutLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open-source licenses'**
  String get aboutLicenses;

  /// No description provided for @aboutVoiceStudioCredit.
  ///
  /// In en, this message translates to:
  /// **'Narration can use VoiceStudio, a separate open-source project by its own authors. Music Maker 6 is not affiliated with or endorsed by it.'**
  String get aboutVoiceStudioCredit;

  /// No description provided for @aboutVoiceStudioLink.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio on GitHub'**
  String get aboutVoiceStudioLink;

  /// No description provided for @aboutCopyright.
  ///
  /// In en, this message translates to:
  /// **'© 2026 6arshid. All rights reserved.'**
  String get aboutCopyright;

  /// No description provided for @boardTitle.
  ///
  /// In en, this message translates to:
  /// **'Design board'**
  String get boardTitle;

  /// No description provided for @boardColors.
  ///
  /// In en, this message translates to:
  /// **'Colour tokens'**
  String get boardColors;

  /// No description provided for @boardType.
  ///
  /// In en, this message translates to:
  /// **'Typography'**
  String get boardType;

  /// No description provided for @boardControls.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get boardControls;

  /// No description provided for @boardIcons.
  ///
  /// In en, this message translates to:
  /// **'Icons'**
  String get boardIcons;

  /// No description provided for @boardMeters.
  ///
  /// In en, this message translates to:
  /// **'Meters and displays'**
  String get boardMeters;

  /// No description provided for @boardPalette.
  ///
  /// In en, this message translates to:
  /// **'Channel palette'**
  String get boardPalette;

  /// No description provided for @boardSample.
  ///
  /// In en, this message translates to:
  /// **'Tempo, mixer and pattern'**
  String get boardSample;

  /// No description provided for @langEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get langEnglish;

  /// No description provided for @langPersian.
  ///
  /// In en, this message translates to:
  /// **'فارسی'**
  String get langPersian;
}

class _L10nDelegate extends LocalizationsDelegate<L10n> {
  const _L10nDelegate();

  @override
  Future<L10n> load(Locale locale) {
    return SynchronousFuture<L10n>(lookupL10n(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'fa'].contains(locale.languageCode);

  @override
  bool shouldReload(_L10nDelegate old) => false;
}

L10n lookupL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return L10nEn();
    case 'fa':
      return L10nFa();
  }

  throw FlutterError(
    'L10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
