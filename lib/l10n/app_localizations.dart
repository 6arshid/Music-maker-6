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
  /// **'Edner records 6'**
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
  /// **'About Edner records 6'**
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
  /// **'Show or hide the {panel}.'**
  String panelToggleHint(String panel);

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
  /// **'Start or pause playback.'**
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
  /// **'Share of the audio deadline the engine uses. Above 100% the sound drops out.'**
  String get transportCpuHint;

  /// No description provided for @transportMemory.
  ///
  /// In en, this message translates to:
  /// **'MEM'**
  String get transportMemory;

  /// No description provided for @transportMemoryHint.
  ///
  /// In en, this message translates to:
  /// **'Memory used by Edner records 6.'**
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
  /// **'Narration'**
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

  /// No description provided for @aboutThanks.
  ///
  /// In en, this message translates to:
  /// **'Special thanks to Edner Magby for supporting this software.'**
  String get aboutThanks;

  /// No description provided for @aboutContribute.
  ///
  /// In en, this message translates to:
  /// **'Edner records 6 is open source. If you would like to help develop it, you are welcome to work with us in this repository:'**
  String get aboutContribute;

  /// No description provided for @aboutVoiceStudioCredit.
  ///
  /// In en, this message translates to:
  /// **'Narration can use VoiceStudio, a separate open-source project by its own authors. Edner records 6 is not affiliated with or endorsed by it.'**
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

  /// No description provided for @menuNewProject.
  ///
  /// In en, this message translates to:
  /// **'New project'**
  String get menuNewProject;

  /// No description provided for @menuUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get menuUndo;

  /// No description provided for @menuRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get menuRedo;

  /// No description provided for @menuUndoWhat.
  ///
  /// In en, this message translates to:
  /// **'Undo {what}'**
  String menuUndoWhat(String what);

  /// No description provided for @menuRedoWhat.
  ///
  /// In en, this message translates to:
  /// **'Redo {what}'**
  String menuRedoWhat(String what);

  /// No description provided for @dialogOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get dialogOk;

  /// No description provided for @dialogCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get dialogCancel;

  /// No description provided for @transportMasterMeterHint.
  ///
  /// In en, this message translates to:
  /// **'Master output level (peak, RMS and peak hold).'**
  String get transportMasterMeterHint;

  /// No description provided for @audioDevice.
  ///
  /// In en, this message translates to:
  /// **'Output device'**
  String get audioDevice;

  /// No description provided for @audioDeviceHint.
  ///
  /// In en, this message translates to:
  /// **'Sound card or output the engine plays through (WASAPI).'**
  String get audioDeviceHint;

  /// No description provided for @audioSystemDefault.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get audioSystemDefault;

  /// No description provided for @audioBufferSize.
  ///
  /// In en, this message translates to:
  /// **'Buffer size'**
  String get audioBufferSize;

  /// No description provided for @audioBufferSizeHint.
  ///
  /// In en, this message translates to:
  /// **'Smaller buffers lower latency but need more CPU headroom.'**
  String get audioBufferSizeHint;

  /// No description provided for @audioBufferDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get audioBufferDefault;

  /// No description provided for @audioStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get audioStatus;

  /// No description provided for @audioStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get audioStarting;

  /// No description provided for @audioEngineMissing.
  ///
  /// In en, this message translates to:
  /// **'Audio engine not loaded'**
  String get audioEngineMissing;

  /// No description provided for @audioRunning.
  ///
  /// In en, this message translates to:
  /// **'{device} · {rate} Hz · {latency}'**
  String audioRunning(String device, String rate, String latency);

  /// No description provided for @audioStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get audioStopped;

  /// No description provided for @audioRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get audioRestart;

  /// No description provided for @audioStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get audioStart;

  /// No description provided for @audioError.
  ///
  /// In en, this message translates to:
  /// **'Device error: {error}'**
  String audioError(String error);

  /// No description provided for @patternName.
  ///
  /// In en, this message translates to:
  /// **'Pattern {n}'**
  String patternName(int n);

  /// No description provided for @patternCopyName.
  ///
  /// In en, this message translates to:
  /// **'{name} copy'**
  String patternCopyName(String name);

  /// No description provided for @channelCopyName.
  ///
  /// In en, this message translates to:
  /// **'{name} copy'**
  String channelCopyName(String name);

  /// No description provided for @histSteps.
  ///
  /// In en, this message translates to:
  /// **'Edit steps'**
  String get histSteps;

  /// No description provided for @histStepGraph.
  ///
  /// In en, this message translates to:
  /// **'Edit step values'**
  String get histStepGraph;

  /// No description provided for @histChannelParam.
  ///
  /// In en, this message translates to:
  /// **'Change channel settings'**
  String get histChannelParam;

  /// No description provided for @histRenameChannel.
  ///
  /// In en, this message translates to:
  /// **'Rename channel'**
  String get histRenameChannel;

  /// No description provided for @histChannelColor.
  ///
  /// In en, this message translates to:
  /// **'Change channel color'**
  String get histChannelColor;

  /// No description provided for @histChannelGroup.
  ///
  /// In en, this message translates to:
  /// **'Change channel group'**
  String get histChannelGroup;

  /// No description provided for @histChannelSample.
  ///
  /// In en, this message translates to:
  /// **'Change sample'**
  String get histChannelSample;

  /// No description provided for @histAddChannel.
  ///
  /// In en, this message translates to:
  /// **'Add channel'**
  String get histAddChannel;

  /// No description provided for @histCloneChannel.
  ///
  /// In en, this message translates to:
  /// **'Clone channel'**
  String get histCloneChannel;

  /// No description provided for @histDeleteChannel.
  ///
  /// In en, this message translates to:
  /// **'Delete channel'**
  String get histDeleteChannel;

  /// No description provided for @histMoveChannel.
  ///
  /// In en, this message translates to:
  /// **'Move channel'**
  String get histMoveChannel;

  /// No description provided for @histFill.
  ///
  /// In en, this message translates to:
  /// **'Fill steps'**
  String get histFill;

  /// No description provided for @histClear.
  ///
  /// In en, this message translates to:
  /// **'Clear steps'**
  String get histClear;

  /// No description provided for @histShift.
  ///
  /// In en, this message translates to:
  /// **'Shift steps'**
  String get histShift;

  /// No description provided for @histAddPattern.
  ///
  /// In en, this message translates to:
  /// **'Add pattern'**
  String get histAddPattern;

  /// No description provided for @histClonePattern.
  ///
  /// In en, this message translates to:
  /// **'Clone pattern'**
  String get histClonePattern;

  /// No description provided for @histDeletePattern.
  ///
  /// In en, this message translates to:
  /// **'Delete pattern'**
  String get histDeletePattern;

  /// No description provided for @histRenamePattern.
  ///
  /// In en, this message translates to:
  /// **'Rename pattern'**
  String get histRenamePattern;

  /// No description provided for @histPatternLength.
  ///
  /// In en, this message translates to:
  /// **'Change pattern length'**
  String get histPatternLength;

  /// No description provided for @histSwing.
  ///
  /// In en, this message translates to:
  /// **'Change swing'**
  String get histSwing;

  /// No description provided for @soundKick.
  ///
  /// In en, this message translates to:
  /// **'Kick'**
  String get soundKick;

  /// No description provided for @soundKickPunch.
  ///
  /// In en, this message translates to:
  /// **'Kick Punch'**
  String get soundKickPunch;

  /// No description provided for @soundSnare.
  ///
  /// In en, this message translates to:
  /// **'Snare'**
  String get soundSnare;

  /// No description provided for @soundClap.
  ///
  /// In en, this message translates to:
  /// **'Clap'**
  String get soundClap;

  /// No description provided for @soundRim.
  ///
  /// In en, this message translates to:
  /// **'Rim'**
  String get soundRim;

  /// No description provided for @soundHatClosed.
  ///
  /// In en, this message translates to:
  /// **'Hat Closed'**
  String get soundHatClosed;

  /// No description provided for @soundHatOpen.
  ///
  /// In en, this message translates to:
  /// **'Hat Open'**
  String get soundHatOpen;

  /// No description provided for @soundShaker.
  ///
  /// In en, this message translates to:
  /// **'Shaker'**
  String get soundShaker;

  /// No description provided for @soundTomLow.
  ///
  /// In en, this message translates to:
  /// **'Tom Low'**
  String get soundTomLow;

  /// No description provided for @soundTomMid.
  ///
  /// In en, this message translates to:
  /// **'Tom Mid'**
  String get soundTomMid;

  /// No description provided for @soundTomHigh.
  ///
  /// In en, this message translates to:
  /// **'Tom High'**
  String get soundTomHigh;

  /// No description provided for @soundCowbell.
  ///
  /// In en, this message translates to:
  /// **'Cowbell'**
  String get soundCowbell;

  /// No description provided for @soundCrash.
  ///
  /// In en, this message translates to:
  /// **'Crash'**
  String get soundCrash;

  /// No description provided for @soundSubBass.
  ///
  /// In en, this message translates to:
  /// **'Sub Bass'**
  String get soundSubBass;

  /// No description provided for @soundPluck.
  ///
  /// In en, this message translates to:
  /// **'Pluck'**
  String get soundPluck;

  /// No description provided for @rackEmpty.
  ///
  /// In en, this message translates to:
  /// **'No channels yet. Add one with “+ Channel”.'**
  String get rackEmpty;

  /// No description provided for @rackPatternHint.
  ///
  /// In en, this message translates to:
  /// **'Current pattern. The Channel Rack edits and plays this pattern.'**
  String get rackPatternHint;

  /// No description provided for @rackPrevPattern.
  ///
  /// In en, this message translates to:
  /// **'Previous pattern'**
  String get rackPrevPattern;

  /// No description provided for @rackNextPattern.
  ///
  /// In en, this message translates to:
  /// **'Next pattern'**
  String get rackNextPattern;

  /// No description provided for @rackAddPattern.
  ///
  /// In en, this message translates to:
  /// **'New pattern'**
  String get rackAddPattern;

  /// No description provided for @rackPatternMenu.
  ///
  /// In en, this message translates to:
  /// **'Pattern options'**
  String get rackPatternMenu;

  /// No description provided for @rackRenamePattern.
  ///
  /// In en, this message translates to:
  /// **'Rename pattern…'**
  String get rackRenamePattern;

  /// No description provided for @rackClonePattern.
  ///
  /// In en, this message translates to:
  /// **'Clone pattern'**
  String get rackClonePattern;

  /// No description provided for @rackDeletePattern.
  ///
  /// In en, this message translates to:
  /// **'Delete pattern'**
  String get rackDeletePattern;

  /// No description provided for @rackSteps.
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get rackSteps;

  /// No description provided for @rackStepsHint.
  ///
  /// In en, this message translates to:
  /// **'Pattern length in 16th-note steps (scroll or use − / +).'**
  String get rackStepsHint;

  /// No description provided for @rackSwing.
  ///
  /// In en, this message translates to:
  /// **'Swing'**
  String get rackSwing;

  /// No description provided for @rackSwingHint.
  ///
  /// In en, this message translates to:
  /// **'Delays every second 16th for a shuffled groove.'**
  String get rackSwingHint;

  /// No description provided for @rackGraphVelocity.
  ///
  /// In en, this message translates to:
  /// **'VEL'**
  String get rackGraphVelocity;

  /// No description provided for @rackGraphPan.
  ///
  /// In en, this message translates to:
  /// **'PAN'**
  String get rackGraphPan;

  /// No description provided for @rackGraphPitch.
  ///
  /// In en, this message translates to:
  /// **'PITCH'**
  String get rackGraphPitch;

  /// No description provided for @rackGraphHint.
  ///
  /// In en, this message translates to:
  /// **'Open the step graph to draw velocity, pan or pitch per step.'**
  String get rackGraphHint;

  /// No description provided for @rackGroupAll.
  ///
  /// In en, this message translates to:
  /// **'All channels'**
  String get rackGroupAll;

  /// No description provided for @rackGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Show only the channels of one group.'**
  String get rackGroupHint;

  /// No description provided for @rackAddChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel'**
  String get rackAddChannel;

  /// No description provided for @rackAddChannelHint.
  ///
  /// In en, this message translates to:
  /// **'Add a channel with a built-in sound or an audio file.'**
  String get rackAddChannelHint;

  /// No description provided for @rackLoadFile.
  ///
  /// In en, this message translates to:
  /// **'Load audio file…'**
  String get rackLoadFile;

  /// No description provided for @rackBuiltinSounds.
  ///
  /// In en, this message translates to:
  /// **'Built-in sounds'**
  String get rackBuiltinSounds;

  /// No description provided for @rackMuteHint.
  ///
  /// In en, this message translates to:
  /// **'Click to mute, right-click to solo.'**
  String get rackMuteHint;

  /// No description provided for @rackPanHint.
  ///
  /// In en, this message translates to:
  /// **'Channel pan. Drag, Shift for fine, double-click to center.'**
  String get rackPanHint;

  /// No description provided for @rackVolumeHint.
  ///
  /// In en, this message translates to:
  /// **'Channel volume. Drag, Shift for fine, double-click to reset.'**
  String get rackVolumeHint;

  /// No description provided for @rackInsertHint.
  ///
  /// In en, this message translates to:
  /// **'Mixer insert this channel feeds. Drag or scroll; — is the master.'**
  String get rackInsertHint;

  /// No description provided for @rackNameHint.
  ///
  /// In en, this message translates to:
  /// **'Press to hear and select. Ctrl-click adds to the selection, double-click opens settings, right-click for options.'**
  String get rackNameHint;

  /// No description provided for @rackStepsGridHint.
  ///
  /// In en, this message translates to:
  /// **'Click to toggle a step, drag to paint, right-drag to erase.'**
  String get rackStepsGridHint;

  /// No description provided for @rackLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load “{file}”: {error}'**
  String rackLoadFailed(String file, String error);

  /// No description provided for @chSettings.
  ///
  /// In en, this message translates to:
  /// **'Channel settings…'**
  String get chSettings;

  /// No description provided for @chRename.
  ///
  /// In en, this message translates to:
  /// **'Rename…'**
  String get chRename;

  /// No description provided for @chColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get chColor;

  /// No description provided for @chGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get chGroup;

  /// No description provided for @chGroupNone.
  ///
  /// In en, this message translates to:
  /// **'No group'**
  String get chGroupNone;

  /// No description provided for @chGroupNew.
  ///
  /// In en, this message translates to:
  /// **'New group…'**
  String get chGroupNew;

  /// No description provided for @chFill.
  ///
  /// In en, this message translates to:
  /// **'Fill steps'**
  String get chFill;

  /// No description provided for @chShiftLeft.
  ///
  /// In en, this message translates to:
  /// **'Shift steps left'**
  String get chShiftLeft;

  /// No description provided for @chShiftRight.
  ///
  /// In en, this message translates to:
  /// **'Shift steps right'**
  String get chShiftRight;

  /// No description provided for @chClear.
  ///
  /// In en, this message translates to:
  /// **'Clear steps'**
  String get chClear;

  /// No description provided for @chReplaceSample.
  ///
  /// In en, this message translates to:
  /// **'Replace sample'**
  String get chReplaceSample;

  /// No description provided for @chAddAfter.
  ///
  /// In en, this message translates to:
  /// **'Insert channel below'**
  String get chAddAfter;

  /// No description provided for @chClone.
  ///
  /// In en, this message translates to:
  /// **'Clone'**
  String get chClone;

  /// No description provided for @chMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get chMoveUp;

  /// No description provided for @chMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get chMoveDown;

  /// No description provided for @chDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get chDelete;

  /// No description provided for @chColorN.
  ///
  /// In en, this message translates to:
  /// **'Color {n}'**
  String chColorN(int n);

  /// No description provided for @chFillEvery.
  ///
  /// In en, this message translates to:
  /// **'Every {n} steps'**
  String chFillEvery(int n);

  /// No description provided for @chDeleteN.
  ///
  /// In en, this message translates to:
  /// **'Delete {n} channels'**
  String chDeleteN(int n);

  /// No description provided for @csSample.
  ///
  /// In en, this message translates to:
  /// **'Sample'**
  String get csSample;

  /// No description provided for @csPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback & envelope'**
  String get csPlayback;

  /// No description provided for @csFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get csFilter;

  /// No description provided for @csMix.
  ///
  /// In en, this message translates to:
  /// **'Mix'**
  String get csMix;

  /// No description provided for @csOneShot.
  ///
  /// In en, this message translates to:
  /// **'One-shot'**
  String get csOneShot;

  /// No description provided for @csOneShotHint.
  ///
  /// In en, this message translates to:
  /// **'Play the whole sample regardless of note length (drums).'**
  String get csOneShotHint;

  /// No description provided for @csLoop.
  ///
  /// In en, this message translates to:
  /// **'Loop'**
  String get csLoop;

  /// No description provided for @csLoopHint.
  ///
  /// In en, this message translates to:
  /// **'Loop the sample while the note is held.'**
  String get csLoopHint;

  /// No description provided for @csReverse.
  ///
  /// In en, this message translates to:
  /// **'Reverse'**
  String get csReverse;

  /// No description provided for @csRootKey.
  ///
  /// In en, this message translates to:
  /// **'Root key'**
  String get csRootKey;

  /// No description provided for @csRootKeyHint.
  ///
  /// In en, this message translates to:
  /// **'The key at which the sample plays at its original pitch.'**
  String get csRootKeyHint;

  /// No description provided for @csPitch.
  ///
  /// In en, this message translates to:
  /// **'Pitch'**
  String get csPitch;

  /// No description provided for @csAttack.
  ///
  /// In en, this message translates to:
  /// **'Attack'**
  String get csAttack;

  /// No description provided for @csDecay.
  ///
  /// In en, this message translates to:
  /// **'Decay'**
  String get csDecay;

  /// No description provided for @csSustain.
  ///
  /// In en, this message translates to:
  /// **'Sustain'**
  String get csSustain;

  /// No description provided for @csRelease.
  ///
  /// In en, this message translates to:
  /// **'Release'**
  String get csRelease;

  /// No description provided for @csCutoff.
  ///
  /// In en, this message translates to:
  /// **'Cutoff'**
  String get csCutoff;

  /// No description provided for @csResonance.
  ///
  /// In en, this message translates to:
  /// **'Resonance'**
  String get csResonance;

  /// No description provided for @csVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get csVolume;

  /// No description provided for @csPan.
  ///
  /// In en, this message translates to:
  /// **'Pan'**
  String get csPan;

  /// No description provided for @csInsert.
  ///
  /// In en, this message translates to:
  /// **'Insert'**
  String get csInsert;

  /// No description provided for @csNoSample.
  ///
  /// In en, this message translates to:
  /// **'No sample'**
  String get csNoSample;

  /// No description provided for @filterOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get filterOff;

  /// No description provided for @filterLp.
  ///
  /// In en, this message translates to:
  /// **'LP'**
  String get filterLp;

  /// No description provided for @filterHp.
  ///
  /// In en, this message translates to:
  /// **'HP'**
  String get filterHp;

  /// No description provided for @filterBp.
  ///
  /// In en, this message translates to:
  /// **'BP'**
  String get filterBp;

  /// No description provided for @filterNotch.
  ///
  /// In en, this message translates to:
  /// **'Notch'**
  String get filterNotch;

  /// No description provided for @graphVelocity.
  ///
  /// In en, this message translates to:
  /// **'Velocity'**
  String get graphVelocity;

  /// No description provided for @graphPan.
  ///
  /// In en, this message translates to:
  /// **'Pan'**
  String get graphPan;

  /// No description provided for @graphPitch.
  ///
  /// In en, this message translates to:
  /// **'Pitch'**
  String get graphPitch;

  /// No description provided for @graphHint.
  ///
  /// In en, this message translates to:
  /// **'Drag across the bars to draw values.'**
  String get graphHint;

  /// No description provided for @csMissing.
  ///
  /// In en, this message translates to:
  /// **'Sample not found: {id}'**
  String csMissing(String id);

  /// No description provided for @csSampleInfo.
  ///
  /// In en, this message translates to:
  /// **'{rate} Hz · {channels} ch · {seconds} s'**
  String csSampleInfo(String rate, String channels, String seconds);

  /// No description provided for @hintAudioOff.
  ///
  /// In en, this message translates to:
  /// **'Audio off — open settings'**
  String get hintAudioOff;

  /// No description provided for @hintAudioStatus.
  ///
  /// In en, this message translates to:
  /// **'Audio engine and output device. Click to open audio settings.'**
  String get hintAudioStatus;

  /// No description provided for @chPianoRoll.
  ///
  /// In en, this message translates to:
  /// **'Piano roll'**
  String get chPianoRoll;

  /// No description provided for @histInstrument.
  ///
  /// In en, this message translates to:
  /// **'Change instrument'**
  String get histInstrument;

  /// No description provided for @histNotes.
  ///
  /// In en, this message translates to:
  /// **'Edit notes'**
  String get histNotes;

  /// No description provided for @histRecord.
  ///
  /// In en, this message translates to:
  /// **'Record notes'**
  String get histRecord;

  /// No description provided for @instEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get instEdited;

  /// No description provided for @instSampler.
  ///
  /// In en, this message translates to:
  /// **'Sampler'**
  String get instSampler;

  /// No description provided for @instTrio.
  ///
  /// In en, this message translates to:
  /// **'Trio synth'**
  String get instTrio;

  /// No description provided for @instOrbit.
  ///
  /// In en, this message translates to:
  /// **'Orbit FM'**
  String get instOrbit;

  /// No description provided for @instKit.
  ///
  /// In en, this message translates to:
  /// **'Kitbox drums'**
  String get instKit;

  /// No description provided for @instSoundFont.
  ///
  /// In en, this message translates to:
  /// **'SoundFont player'**
  String get instSoundFont;

  /// No description provided for @instSoundFontLoad.
  ///
  /// In en, this message translates to:
  /// **'SoundFont player…'**
  String get instSoundFontLoad;

  /// No description provided for @instPreset.
  ///
  /// In en, this message translates to:
  /// **'Preset'**
  String get instPreset;

  /// No description provided for @instPresetHint.
  ///
  /// In en, this message translates to:
  /// **'Factory sounds. Turning any knob makes the patch your own.'**
  String get instPresetHint;

  /// No description provided for @kitChoke.
  ///
  /// In en, this message translates to:
  /// **'Choke group'**
  String get kitChoke;

  /// No description provided for @kitChokeHint.
  ///
  /// In en, this message translates to:
  /// **'Pads in the same group cut each other (closed hat stops the open hat).'**
  String get kitChokeHint;

  /// No description provided for @kitChokeNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get kitChokeNone;

  /// No description provided for @kitClearPad.
  ///
  /// In en, this message translates to:
  /// **'Empty pad'**
  String get kitClearPad;

  /// No description provided for @kitEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get kitEmpty;

  /// No description provided for @kitSoundHint.
  ///
  /// In en, this message translates to:
  /// **'Sound of the selected pad.'**
  String get kitSoundHint;

  /// No description provided for @kitPad.
  ///
  /// In en, this message translates to:
  /// **'Pad {number} · {key}'**
  String kitPad(String number, String key);

  /// No description provided for @lfoOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get lfoOff;

  /// No description provided for @lfoPitch.
  ///
  /// In en, this message translates to:
  /// **'Pitch'**
  String get lfoPitch;

  /// No description provided for @lfoCutoff.
  ///
  /// In en, this message translates to:
  /// **'Cutoff'**
  String get lfoCutoff;

  /// No description provided for @lfoAmp.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get lfoAmp;

  /// No description provided for @lfoPan.
  ///
  /// In en, this message translates to:
  /// **'Pan'**
  String get lfoPan;

  /// No description provided for @orbitAlgorithm.
  ///
  /// In en, this message translates to:
  /// **'Algorithm'**
  String get orbitAlgorithm;

  /// No description provided for @orbitFeedback.
  ///
  /// In en, this message translates to:
  /// **'Feedback'**
  String get orbitFeedback;

  /// No description provided for @orbitRatio.
  ///
  /// In en, this message translates to:
  /// **'Ratio'**
  String get orbitRatio;

  /// No description provided for @orbitCarrier.
  ///
  /// In en, this message translates to:
  /// **'Operator {n} · carrier'**
  String orbitCarrier(int n);

  /// No description provided for @orbitModulator.
  ///
  /// In en, this message translates to:
  /// **'Operator {n} · modulator'**
  String orbitModulator(int n);

  /// No description provided for @paramAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get paramAmount;

  /// No description provided for @paramDetune.
  ///
  /// In en, this message translates to:
  /// **'Detune'**
  String get paramDetune;

  /// No description provided for @paramEnvAmount.
  ///
  /// In en, this message translates to:
  /// **'Env amt'**
  String get paramEnvAmount;

  /// No description provided for @paramFine.
  ///
  /// In en, this message translates to:
  /// **'Fine'**
  String get paramFine;

  /// No description provided for @paramGain.
  ///
  /// In en, this message translates to:
  /// **'Gain'**
  String get paramGain;

  /// No description provided for @paramGlide.
  ///
  /// In en, this message translates to:
  /// **'Glide'**
  String get paramGlide;

  /// No description provided for @paramKeyTrack.
  ///
  /// In en, this message translates to:
  /// **'Key track'**
  String get paramKeyTrack;

  /// No description provided for @paramLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get paramLevel;

  /// No description provided for @paramOctave.
  ///
  /// In en, this message translates to:
  /// **'Octave'**
  String get paramOctave;

  /// No description provided for @paramPulseWidth.
  ///
  /// In en, this message translates to:
  /// **'Pulse width'**
  String get paramPulseWidth;

  /// No description provided for @paramRate.
  ///
  /// In en, this message translates to:
  /// **'Rate'**
  String get paramRate;

  /// No description provided for @paramSemi.
  ///
  /// In en, this message translates to:
  /// **'Semi'**
  String get paramSemi;

  /// No description provided for @paramSpread.
  ///
  /// In en, this message translates to:
  /// **'Spread'**
  String get paramSpread;

  /// No description provided for @paramTune.
  ///
  /// In en, this message translates to:
  /// **'Tune'**
  String get paramTune;

  /// No description provided for @paramVelocity.
  ///
  /// In en, this message translates to:
  /// **'Velocity'**
  String get paramVelocity;

  /// No description provided for @paramVoices.
  ///
  /// In en, this message translates to:
  /// **'Voices'**
  String get paramVoices;

  /// No description provided for @trioOsc.
  ///
  /// In en, this message translates to:
  /// **'Oscillator {n}'**
  String trioOsc(int n);

  /// No description provided for @trioLfo.
  ///
  /// In en, this message translates to:
  /// **'LFO {n}'**
  String trioLfo(int n);

  /// No description provided for @trioUnison.
  ///
  /// In en, this message translates to:
  /// **'Unison'**
  String get trioUnison;

  /// No description provided for @trioFilterEnv.
  ///
  /// In en, this message translates to:
  /// **'Filter envelope'**
  String get trioFilterEnv;

  /// No description provided for @trioAmpEnv.
  ///
  /// In en, this message translates to:
  /// **'Amp envelope'**
  String get trioAmpEnv;

  /// No description provided for @trioOutput.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get trioOutput;

  /// No description provided for @waveSine.
  ///
  /// In en, this message translates to:
  /// **'Sine'**
  String get waveSine;

  /// No description provided for @waveSaw.
  ///
  /// In en, this message translates to:
  /// **'Saw'**
  String get waveSaw;

  /// No description provided for @waveSquare.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get waveSquare;

  /// No description provided for @waveTriangle.
  ///
  /// In en, this message translates to:
  /// **'Triangle'**
  String get waveTriangle;

  /// No description provided for @waveNoise.
  ///
  /// In en, this message translates to:
  /// **'Noise'**
  String get waveNoise;

  /// No description provided for @waveSampleHold.
  ///
  /// In en, this message translates to:
  /// **'S&H'**
  String get waveSampleHold;

  /// No description provided for @prNoChannel.
  ///
  /// In en, this message translates to:
  /// **'Add a channel to write notes.'**
  String get prNoChannel;

  /// No description provided for @prTargetHint.
  ///
  /// In en, this message translates to:
  /// **'Channel being edited. MIDI and computer keys play it too.'**
  String get prTargetHint;

  /// No description provided for @prToolDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get prToolDraw;

  /// No description provided for @prToolPaint.
  ///
  /// In en, this message translates to:
  /// **'Paint'**
  String get prToolPaint;

  /// No description provided for @prToolSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get prToolSelect;

  /// No description provided for @prToolErase.
  ///
  /// In en, this message translates to:
  /// **'Erase'**
  String get prToolErase;

  /// No description provided for @prToolHint.
  ///
  /// In en, this message translates to:
  /// **'Draw: click adds, drag moves, right edge resizes. Right-click deletes. Ctrl-drag selects.'**
  String get prToolHint;

  /// No description provided for @prSnapHint.
  ///
  /// In en, this message translates to:
  /// **'Grid for drawing and moving notes.'**
  String get prSnapHint;

  /// No description provided for @prSlide.
  ///
  /// In en, this message translates to:
  /// **'Slide'**
  String get prSlide;

  /// No description provided for @prSlideHint.
  ///
  /// In en, this message translates to:
  /// **'New notes glide the sounding note to their pitch instead of starting a new one.'**
  String get prSlideHint;

  /// No description provided for @prChordHint.
  ///
  /// In en, this message translates to:
  /// **'Chord stamp: each click writes a whole chord.'**
  String get prChordHint;

  /// No description provided for @prChordOff.
  ///
  /// In en, this message translates to:
  /// **'Single'**
  String get prChordOff;

  /// No description provided for @prScaleHint.
  ///
  /// In en, this message translates to:
  /// **'Highlights the notes of a scale.'**
  String get prScaleHint;

  /// No description provided for @prGhosts.
  ///
  /// In en, this message translates to:
  /// **'Ghosts'**
  String get prGhosts;

  /// No description provided for @prGhostsHint.
  ///
  /// In en, this message translates to:
  /// **'Shows other channels’ notes of this pattern faintly.'**
  String get prGhostsHint;

  /// No description provided for @prTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get prTools;

  /// No description provided for @prToolsHint.
  ///
  /// In en, this message translates to:
  /// **'Work on the selected notes (or all notes).'**
  String get prToolsHint;

  /// No description provided for @prZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in (Ctrl+wheel)'**
  String get prZoomIn;

  /// No description provided for @prZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out (Ctrl+wheel)'**
  String get prZoomOut;

  /// No description provided for @prTypingKeys.
  ///
  /// In en, this message translates to:
  /// **'Typing keys'**
  String get prTypingKeys;

  /// No description provided for @prTypingKeysHint.
  ///
  /// In en, this message translates to:
  /// **'Play the channel with the computer keyboard: Z–M and Q–U rows, [ and ] change octave.'**
  String get prTypingKeysHint;

  /// No description provided for @prOctave.
  ///
  /// In en, this message translates to:
  /// **'Oct {n}'**
  String prOctave(int n);

  /// No description provided for @prQuantize.
  ///
  /// In en, this message translates to:
  /// **'Quantize'**
  String get prQuantize;

  /// No description provided for @prQuantizeEnds.
  ///
  /// In en, this message translates to:
  /// **'Quantize starts and lengths'**
  String get prQuantizeEnds;

  /// No description provided for @prQuantizeHalf.
  ///
  /// In en, this message translates to:
  /// **'Quantize 50%'**
  String get prQuantizeHalf;

  /// No description provided for @prHumanize.
  ///
  /// In en, this message translates to:
  /// **'Humanize'**
  String get prHumanize;

  /// No description provided for @prStrumUp.
  ///
  /// In en, this message translates to:
  /// **'Strum up'**
  String get prStrumUp;

  /// No description provided for @prStrumDown.
  ///
  /// In en, this message translates to:
  /// **'Strum down'**
  String get prStrumDown;

  /// No description provided for @prArpeggiate.
  ///
  /// In en, this message translates to:
  /// **'Arpeggiate'**
  String get prArpeggiate;

  /// No description provided for @prArpUp.
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get prArpUp;

  /// No description provided for @prArpDown.
  ///
  /// In en, this message translates to:
  /// **'Down'**
  String get prArpDown;

  /// No description provided for @prArpUpDown.
  ///
  /// In en, this message translates to:
  /// **'Up and down'**
  String get prArpUpDown;

  /// No description provided for @prArpRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get prArpRandom;

  /// No description provided for @prLegato.
  ///
  /// In en, this message translates to:
  /// **'Legato'**
  String get prLegato;

  /// No description provided for @prOctaveUp.
  ///
  /// In en, this message translates to:
  /// **'Octave up'**
  String get prOctaveUp;

  /// No description provided for @prOctaveDown.
  ///
  /// In en, this message translates to:
  /// **'Octave down'**
  String get prOctaveDown;

  /// No description provided for @prTranspose.
  ///
  /// In en, this message translates to:
  /// **'Transpose notes'**
  String get prTranspose;

  /// No description provided for @prToggleSlide.
  ///
  /// In en, this message translates to:
  /// **'Toggle slide'**
  String get prToggleSlide;

  /// No description provided for @prSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get prSelectAll;

  /// No description provided for @prDeleteSelection.
  ///
  /// In en, this message translates to:
  /// **'Delete selected'**
  String get prDeleteSelection;

  /// No description provided for @prDeleteNotes.
  ///
  /// In en, this message translates to:
  /// **'Delete notes'**
  String get prDeleteNotes;

  /// No description provided for @prDrawNotes.
  ///
  /// In en, this message translates to:
  /// **'Draw notes'**
  String get prDrawNotes;

  /// No description provided for @prMoveNotes.
  ///
  /// In en, this message translates to:
  /// **'Move notes'**
  String get prMoveNotes;

  /// No description provided for @prResizeNotes.
  ///
  /// In en, this message translates to:
  /// **'Resize notes'**
  String get prResizeNotes;

  /// No description provided for @prDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate notes'**
  String get prDuplicate;

  /// No description provided for @prEditLane.
  ///
  /// In en, this message translates to:
  /// **'Edit note values'**
  String get prEditLane;

  /// No description provided for @prLaneVelocity.
  ///
  /// In en, this message translates to:
  /// **'Vel'**
  String get prLaneVelocity;

  /// No description provided for @prLanePan.
  ///
  /// In en, this message translates to:
  /// **'Pan'**
  String get prLanePan;

  /// No description provided for @rackMiniRollHint.
  ///
  /// In en, this message translates to:
  /// **'Notes from the piano roll. Click to edit them.'**
  String get rackMiniRollHint;

  /// No description provided for @scaleChromatic.
  ///
  /// In en, this message translates to:
  /// **'No scale'**
  String get scaleChromatic;

  /// No description provided for @scaleMajor.
  ///
  /// In en, this message translates to:
  /// **'Major'**
  String get scaleMajor;

  /// No description provided for @scaleMinor.
  ///
  /// In en, this message translates to:
  /// **'Minor'**
  String get scaleMinor;

  /// No description provided for @scaleHarmonicMinor.
  ///
  /// In en, this message translates to:
  /// **'Harmonic minor'**
  String get scaleHarmonicMinor;

  /// No description provided for @scaleDorian.
  ///
  /// In en, this message translates to:
  /// **'Dorian'**
  String get scaleDorian;

  /// No description provided for @scalePhrygian.
  ///
  /// In en, this message translates to:
  /// **'Phrygian'**
  String get scalePhrygian;

  /// No description provided for @scaleLydian.
  ///
  /// In en, this message translates to:
  /// **'Lydian'**
  String get scaleLydian;

  /// No description provided for @scaleMixolydian.
  ///
  /// In en, this message translates to:
  /// **'Mixolydian'**
  String get scaleMixolydian;

  /// No description provided for @scaleMajorPenta.
  ///
  /// In en, this message translates to:
  /// **'Major pentatonic'**
  String get scaleMajorPenta;

  /// No description provided for @scaleMinorPenta.
  ///
  /// In en, this message translates to:
  /// **'Minor pentatonic'**
  String get scaleMinorPenta;

  /// No description provided for @scaleBlues.
  ///
  /// In en, this message translates to:
  /// **'Blues'**
  String get scaleBlues;

  /// No description provided for @sfLoad.
  ///
  /// In en, this message translates to:
  /// **'Load SoundFont…'**
  String get sfLoad;

  /// No description provided for @sfLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load “{file}”: {error}'**
  String sfLoadFailed(String file, String error);

  /// No description provided for @sfNone.
  ///
  /// In en, this message translates to:
  /// **'No SoundFont loaded'**
  String get sfNone;

  /// No description provided for @sfPresets.
  ///
  /// In en, this message translates to:
  /// **'Presets ({count})'**
  String sfPresets(String count);

  /// No description provided for @sfLicenseNote.
  ///
  /// In en, this message translates to:
  /// **'SoundFonts are your own files; check each font’s license before publishing music made with it.'**
  String get sfLicenseNote;

  /// No description provided for @snapNone.
  ///
  /// In en, this message translates to:
  /// **'No snap'**
  String get snapNone;

  /// No description provided for @snapBar.
  ///
  /// In en, this message translates to:
  /// **'Bar'**
  String get snapBar;

  /// No description provided for @snapBeat.
  ///
  /// In en, this message translates to:
  /// **'Beat'**
  String get snapBeat;

  /// No description provided for @snapHalfBeat.
  ///
  /// In en, this message translates to:
  /// **'1/2 beat'**
  String get snapHalfBeat;

  /// No description provided for @snapStep.
  ///
  /// In en, this message translates to:
  /// **'Step'**
  String get snapStep;

  /// No description provided for @snapHalfStep.
  ///
  /// In en, this message translates to:
  /// **'1/2 step'**
  String get snapHalfStep;

  /// No description provided for @snapTripletBeat.
  ///
  /// In en, this message translates to:
  /// **'1/3 beat'**
  String get snapTripletBeat;

  /// No description provided for @snapTripletStep.
  ///
  /// In en, this message translates to:
  /// **'1/6 beat'**
  String get snapTripletStep;

  /// No description provided for @midiInput.
  ///
  /// In en, this message translates to:
  /// **'MIDI input'**
  String get midiInput;

  /// No description provided for @midiInputHint.
  ///
  /// In en, this message translates to:
  /// **'Notes play on the channel selected in the rack and record while recording.'**
  String get midiInputHint;

  /// No description provided for @midiNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get midiNone;

  /// No description provided for @midiRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get midiRefresh;

  /// No description provided for @midiOpen.
  ///
  /// In en, this message translates to:
  /// **'Listening to {name}'**
  String midiOpen(String name);

  /// No description provided for @midiClosed.
  ///
  /// In en, this message translates to:
  /// **'No input open'**
  String get midiClosed;

  /// No description provided for @midiNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No MIDI devices found'**
  String get midiNoDevices;

  /// No description provided for @midiError.
  ///
  /// In en, this message translates to:
  /// **'MIDI error: {error}'**
  String midiError(String error);

  /// No description provided for @histAddTrack.
  ///
  /// In en, this message translates to:
  /// **'Add track'**
  String get histAddTrack;

  /// No description provided for @histDeleteTrack.
  ///
  /// In en, this message translates to:
  /// **'Delete track'**
  String get histDeleteTrack;

  /// No description provided for @histRenameTrack.
  ///
  /// In en, this message translates to:
  /// **'Rename track'**
  String get histRenameTrack;

  /// No description provided for @histTrackColor.
  ///
  /// In en, this message translates to:
  /// **'Change track color'**
  String get histTrackColor;

  /// No description provided for @histTrackSettings.
  ///
  /// In en, this message translates to:
  /// **'Change track settings'**
  String get histTrackSettings;

  /// No description provided for @histMoveTrack.
  ///
  /// In en, this message translates to:
  /// **'Move track'**
  String get histMoveTrack;

  /// No description provided for @histAddClips.
  ///
  /// In en, this message translates to:
  /// **'Add clips'**
  String get histAddClips;

  /// No description provided for @histPaintClips.
  ///
  /// In en, this message translates to:
  /// **'Paint clips'**
  String get histPaintClips;

  /// No description provided for @histMoveClips.
  ///
  /// In en, this message translates to:
  /// **'Move clips'**
  String get histMoveClips;

  /// No description provided for @histCopyClips.
  ///
  /// In en, this message translates to:
  /// **'Copy clips'**
  String get histCopyClips;

  /// No description provided for @histResizeClips.
  ///
  /// In en, this message translates to:
  /// **'Resize clips'**
  String get histResizeClips;

  /// No description provided for @histStretchClips.
  ///
  /// In en, this message translates to:
  /// **'Stretch audio'**
  String get histStretchClips;

  /// No description provided for @histFadeClips.
  ///
  /// In en, this message translates to:
  /// **'Change fades'**
  String get histFadeClips;

  /// No description provided for @histDeleteClips.
  ///
  /// In en, this message translates to:
  /// **'Delete clips'**
  String get histDeleteClips;

  /// No description provided for @histSplitClips.
  ///
  /// In en, this message translates to:
  /// **'Split clips'**
  String get histSplitClips;

  /// No description provided for @histDuplicateClips.
  ///
  /// In en, this message translates to:
  /// **'Duplicate clips'**
  String get histDuplicateClips;

  /// No description provided for @histMakeUnique.
  ///
  /// In en, this message translates to:
  /// **'Make clip unique'**
  String get histMakeUnique;

  /// No description provided for @histClipColor.
  ///
  /// In en, this message translates to:
  /// **'Change clip color'**
  String get histClipColor;

  /// No description provided for @histMuteClips.
  ///
  /// In en, this message translates to:
  /// **'Mute clips'**
  String get histMuteClips;

  /// No description provided for @histClipSettings.
  ///
  /// In en, this message translates to:
  /// **'Change clip settings'**
  String get histClipSettings;

  /// No description provided for @histAddMarker.
  ///
  /// In en, this message translates to:
  /// **'Add marker'**
  String get histAddMarker;

  /// No description provided for @histRenameMarker.
  ///
  /// In en, this message translates to:
  /// **'Rename marker'**
  String get histRenameMarker;

  /// No description provided for @histMoveMarker.
  ///
  /// In en, this message translates to:
  /// **'Move marker'**
  String get histMoveMarker;

  /// No description provided for @histDeleteMarker.
  ///
  /// In en, this message translates to:
  /// **'Delete marker'**
  String get histDeleteMarker;

  /// No description provided for @histLoopRange.
  ///
  /// In en, this message translates to:
  /// **'Set loop range'**
  String get histLoopRange;

  /// No description provided for @trackName.
  ///
  /// In en, this message translates to:
  /// **'Track {n}'**
  String trackName(int n);

  /// No description provided for @markerName.
  ///
  /// In en, this message translates to:
  /// **'Marker {n}'**
  String markerName(int n);

  /// No description provided for @plToolDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get plToolDraw;

  /// No description provided for @plToolPaint.
  ///
  /// In en, this message translates to:
  /// **'Paint'**
  String get plToolPaint;

  /// No description provided for @plToolSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get plToolSelect;

  /// No description provided for @plToolSlice.
  ///
  /// In en, this message translates to:
  /// **'Slice'**
  String get plToolSlice;

  /// No description provided for @plToolErase.
  ///
  /// In en, this message translates to:
  /// **'Erase'**
  String get plToolErase;

  /// No description provided for @plToolHint.
  ///
  /// In en, this message translates to:
  /// **'Draw: click places the source, drag moves (Shift copies), edges resize, Alt + right edge stretches audio. Paint: drag to repeat. Slice: click cuts. Right-click opens the clip menu.'**
  String get plToolHint;

  /// No description provided for @plSnapHint.
  ///
  /// In en, this message translates to:
  /// **'Grid for placing, moving and cutting clips.'**
  String get plSnapHint;

  /// No description provided for @plSourceHint.
  ///
  /// In en, this message translates to:
  /// **'What a click on a track places: a pattern or an audio file.'**
  String get plSourceHint;

  /// No description provided for @plSourcePatterns.
  ///
  /// In en, this message translates to:
  /// **'Patterns'**
  String get plSourcePatterns;

  /// No description provided for @plSourceAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio files'**
  String get plSourceAudio;

  /// No description provided for @plImportAudio.
  ///
  /// In en, this message translates to:
  /// **'Import audio file…'**
  String get plImportAudio;

  /// No description provided for @plAddTrack.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get plAddTrack;

  /// No description provided for @plAddTrackHint.
  ///
  /// In en, this message translates to:
  /// **'Add a track at the bottom of the playlist.'**
  String get plAddTrackHint;

  /// No description provided for @plAddMarker.
  ///
  /// In en, this message translates to:
  /// **'Marker'**
  String get plAddMarker;

  /// No description provided for @plAddMarkerHint.
  ///
  /// In en, this message translates to:
  /// **'Add a marker at the play position.'**
  String get plAddMarkerHint;

  /// No description provided for @plFollow.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get plFollow;

  /// No description provided for @plFollowHint.
  ///
  /// In en, this message translates to:
  /// **'Scroll the view with the play position.'**
  String get plFollowHint;

  /// No description provided for @plRulerHint.
  ///
  /// In en, this message translates to:
  /// **'Click: play from here in song mode. Drag: set the loop range. Right-click: markers and loop.'**
  String get plRulerHint;

  /// No description provided for @plClearLoop.
  ///
  /// In en, this message translates to:
  /// **'Clear loop range'**
  String get plClearLoop;

  /// No description provided for @plLoopSelection.
  ///
  /// In en, this message translates to:
  /// **'Loop the selected clips'**
  String get plLoopSelection;

  /// No description provided for @plMarkerHere.
  ///
  /// In en, this message translates to:
  /// **'Add marker here'**
  String get plMarkerHere;

  /// No description provided for @plMarkerRename.
  ///
  /// In en, this message translates to:
  /// **'Rename marker…'**
  String get plMarkerRename;

  /// No description provided for @plMarkerDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete marker'**
  String get plMarkerDelete;

  /// No description provided for @plTrackMuteHint.
  ///
  /// In en, this message translates to:
  /// **'Mute this track.'**
  String get plTrackMuteHint;

  /// No description provided for @plTrackSoloHint.
  ///
  /// In en, this message translates to:
  /// **'Solo this track (other tracks go silent).'**
  String get plTrackSoloHint;

  /// No description provided for @plTrackHint.
  ///
  /// In en, this message translates to:
  /// **'Double-click to rename, right-click for options.'**
  String get plTrackHint;

  /// No description provided for @plTrackRename.
  ///
  /// In en, this message translates to:
  /// **'Rename track…'**
  String get plTrackRename;

  /// No description provided for @plTrackColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get plTrackColor;

  /// No description provided for @plTrackInsert.
  ///
  /// In en, this message translates to:
  /// **'Mixer insert (audio clips)'**
  String get plTrackInsert;

  /// No description provided for @plInsertMaster.
  ///
  /// In en, this message translates to:
  /// **'Master'**
  String get plInsertMaster;

  /// No description provided for @plTrackAddBelow.
  ///
  /// In en, this message translates to:
  /// **'Add track below'**
  String get plTrackAddBelow;

  /// No description provided for @plTrackMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get plTrackMoveUp;

  /// No description provided for @plTrackMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get plTrackMoveDown;

  /// No description provided for @plTrackDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete track'**
  String get plTrackDelete;

  /// No description provided for @plTrackDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}” and its {count} clips?'**
  String plTrackDeleteConfirm(String name, String count);

  /// No description provided for @plDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get plDelete;

  /// No description provided for @plClipProperties.
  ///
  /// In en, this message translates to:
  /// **'Properties…'**
  String get plClipProperties;

  /// No description provided for @plClipOpenPattern.
  ///
  /// In en, this message translates to:
  /// **'Edit pattern'**
  String get plClipOpenPattern;

  /// No description provided for @plClipMakeUnique.
  ///
  /// In en, this message translates to:
  /// **'Make unique'**
  String get plClipMakeUnique;

  /// No description provided for @plClipSplit.
  ///
  /// In en, this message translates to:
  /// **'Split here'**
  String get plClipSplit;

  /// No description provided for @plClipMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get plClipMute;

  /// No description provided for @plClipUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get plClipUnmute;

  /// No description provided for @plClipColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get plClipColor;

  /// No description provided for @plClipTrackColor.
  ///
  /// In en, this message translates to:
  /// **'Track color'**
  String get plClipTrackColor;

  /// No description provided for @plClipDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get plClipDuplicate;

  /// No description provided for @plClipDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get plClipDelete;

  /// No description provided for @plSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get plSelectAll;

  /// No description provided for @plEmpty.
  ///
  /// In en, this message translates to:
  /// **'Choose a pattern or an audio file in the toolbar, then click a track to place it, or drag a sound here from the browser.'**
  String get plEmpty;

  /// No description provided for @plAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio clip'**
  String get plAudioTitle;

  /// No description provided for @plAudioFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get plAudioFile;

  /// No description provided for @plAudioMissing.
  ///
  /// In en, this message translates to:
  /// **'The audio file is missing.'**
  String get plAudioMissing;

  /// No description provided for @plAudioGain.
  ///
  /// In en, this message translates to:
  /// **'Gain'**
  String get plAudioGain;

  /// No description provided for @plAudioFadeIn.
  ///
  /// In en, this message translates to:
  /// **'Fade in'**
  String get plAudioFadeIn;

  /// No description provided for @plAudioFadeOut.
  ///
  /// In en, this message translates to:
  /// **'Fade out'**
  String get plAudioFadeOut;

  /// No description provided for @plAudioPitch.
  ///
  /// In en, this message translates to:
  /// **'Pitch'**
  String get plAudioPitch;

  /// No description provided for @plAudioMode.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get plAudioMode;

  /// No description provided for @plModeOff.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get plModeOff;

  /// No description provided for @plModeResample.
  ///
  /// In en, this message translates to:
  /// **'Varispeed'**
  String get plModeResample;

  /// No description provided for @plModeStretch.
  ///
  /// In en, this message translates to:
  /// **'Stretch'**
  String get plModeStretch;

  /// No description provided for @plModeHint.
  ///
  /// In en, this message translates to:
  /// **'Original: plays at the recorded speed; pitch changes keep the timing. Varispeed: speed and pitch change together. Stretch: the time ratio changes the length, not the pitch.'**
  String get plModeHint;

  /// No description provided for @plAudioRatio.
  ///
  /// In en, this message translates to:
  /// **'Time ratio'**
  String get plAudioRatio;

  /// No description provided for @plAudioTempoLock.
  ///
  /// In en, this message translates to:
  /// **'Follow tempo'**
  String get plAudioTempoLock;

  /// No description provided for @plAudioTempoLockHint.
  ///
  /// In en, this message translates to:
  /// **'Stretches the clip when the project tempo changes. Enter the tempo the audio was recorded at.'**
  String get plAudioTempoLockHint;

  /// No description provided for @plAudioSourceBpm.
  ///
  /// In en, this message translates to:
  /// **'Recorded at'**
  String get plAudioSourceBpm;

  /// No description provided for @plAudioNaturalLength.
  ///
  /// In en, this message translates to:
  /// **'Fit length'**
  String get plAudioNaturalLength;

  /// No description provided for @plAudioNaturalLengthHint.
  ///
  /// In en, this message translates to:
  /// **'Sets the clip length to the rest of the recording.'**
  String get plAudioNaturalLengthHint;

  /// No description provided for @plAudioReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get plAudioReset;

  /// No description provided for @plAudioRendering.
  ///
  /// In en, this message translates to:
  /// **'Preparing the stretched audio…'**
  String get plAudioRendering;

  /// No description provided for @plAudioInfo.
  ///
  /// In en, this message translates to:
  /// **'{rate} Hz · {channels} ch · {secs} s'**
  String plAudioInfo(String rate, String channels, String secs);

  /// No description provided for @plUnitDb.
  ///
  /// In en, this message translates to:
  /// **'dB'**
  String get plUnitDb;

  /// No description provided for @plUnitSemitones.
  ///
  /// In en, this message translates to:
  /// **'st'**
  String get plUnitSemitones;

  /// No description provided for @plUnitMs.
  ///
  /// In en, this message translates to:
  /// **'ms'**
  String get plUnitMs;

  /// No description provided for @plUnitBpm.
  ///
  /// In en, this message translates to:
  /// **'BPM'**
  String get plUnitBpm;

  /// No description provided for @histMixerLevel.
  ///
  /// In en, this message translates to:
  /// **'Change mixer level'**
  String get histMixerLevel;

  /// No description provided for @histMixerSwitch.
  ///
  /// In en, this message translates to:
  /// **'Change mixer switch'**
  String get histMixerSwitch;

  /// No description provided for @histMixerRename.
  ///
  /// In en, this message translates to:
  /// **'Rename insert'**
  String get histMixerRename;

  /// No description provided for @histMixerColor.
  ///
  /// In en, this message translates to:
  /// **'Change insert color'**
  String get histMixerColor;

  /// No description provided for @histRouting.
  ///
  /// In en, this message translates to:
  /// **'Change routing'**
  String get histRouting;

  /// No description provided for @histAddEffect.
  ///
  /// In en, this message translates to:
  /// **'Add effect'**
  String get histAddEffect;

  /// No description provided for @histRemoveEffect.
  ///
  /// In en, this message translates to:
  /// **'Remove effect'**
  String get histRemoveEffect;

  /// No description provided for @histMoveEffect.
  ///
  /// In en, this message translates to:
  /// **'Move effect'**
  String get histMoveEffect;

  /// No description provided for @histEffectParam.
  ///
  /// In en, this message translates to:
  /// **'Change effect setting'**
  String get histEffectParam;

  /// No description provided for @histEffectBypass.
  ///
  /// In en, this message translates to:
  /// **'Turn effect on or off'**
  String get histEffectBypass;

  /// No description provided for @mixMaster.
  ///
  /// In en, this message translates to:
  /// **'Master'**
  String get mixMaster;

  /// No description provided for @mixInsertN.
  ///
  /// In en, this message translates to:
  /// **'Insert {n}'**
  String mixInsertN(String n);

  /// A run of consecutive inserts in a list, e.g. Inserts 1–32.
  ///
  /// In en, this message translates to:
  /// **'Inserts {from}–{to}'**
  String mixInsertRange(String from, String to);

  /// No description provided for @mixFaderHint.
  ///
  /// In en, this message translates to:
  /// **'Fader. Drag or scroll; Shift for fine steps; double-click for 0 dB.'**
  String get mixFaderHint;

  /// No description provided for @mixPan.
  ///
  /// In en, this message translates to:
  /// **'Pan'**
  String get mixPan;

  /// No description provided for @mixWidth.
  ///
  /// In en, this message translates to:
  /// **'Stereo width'**
  String get mixWidth;

  /// No description provided for @mixMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get mixMute;

  /// No description provided for @mixSolo.
  ///
  /// In en, this message translates to:
  /// **'Solo. Ctrl-click adds to the solo group.'**
  String get mixSolo;

  /// No description provided for @mixInvert.
  ///
  /// In en, this message translates to:
  /// **'Invert polarity'**
  String get mixInvert;

  /// No description provided for @mixSelectHint.
  ///
  /// In en, this message translates to:
  /// **'Click to select. Double-click to rename. Right-click for more.'**
  String get mixSelectHint;

  /// No description provided for @mixRouteHint.
  ///
  /// In en, this message translates to:
  /// **'Route {source} to {target}. Right-click: sidechain, route only.'**
  String mixRouteHint(String source, String target);

  /// No description provided for @mixRouteBlocked.
  ///
  /// In en, this message translates to:
  /// **'{target} already feeds {source}: this route would make a loop.'**
  String mixRouteBlocked(String source, String target);

  /// No description provided for @mixSendLevel.
  ///
  /// In en, this message translates to:
  /// **'Send level'**
  String get mixSendLevel;

  /// No description provided for @mixSidechainTo.
  ///
  /// In en, this message translates to:
  /// **'Sidechain to this insert'**
  String get mixSidechainTo;

  /// No description provided for @mixAudioTo.
  ///
  /// In en, this message translates to:
  /// **'Send audio to this insert'**
  String get mixAudioTo;

  /// No description provided for @mixRouteOnly.
  ///
  /// In en, this message translates to:
  /// **'Route to this insert only'**
  String get mixRouteOnly;

  /// No description provided for @mixRemoveRoute.
  ///
  /// In en, this message translates to:
  /// **'Remove route'**
  String get mixRemoveRoute;

  /// No description provided for @mixRename.
  ///
  /// In en, this message translates to:
  /// **'Rename…'**
  String get mixRename;

  /// No description provided for @mixRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename insert'**
  String get mixRenameTitle;

  /// No description provided for @mixColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get mixColor;

  /// No description provided for @mixNoColor.
  ///
  /// In en, this message translates to:
  /// **'No color'**
  String get mixNoColor;

  /// No description provided for @mixEffects.
  ///
  /// In en, this message translates to:
  /// **'Effects'**
  String get mixEffects;

  /// No description provided for @mixSlotEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get mixSlotEmpty;

  /// No description provided for @mixSlotHint.
  ///
  /// In en, this message translates to:
  /// **'Effect slot {n}. Click an empty slot to add an effect; click an effect to open it.'**
  String mixSlotHint(String n);

  /// No description provided for @mixAddEffect.
  ///
  /// In en, this message translates to:
  /// **'Add effect'**
  String get mixAddEffect;

  /// No description provided for @mixReplaceEffect.
  ///
  /// In en, this message translates to:
  /// **'Replace with'**
  String get mixReplaceEffect;

  /// No description provided for @mixRemoveEffect.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get mixRemoveEffect;

  /// No description provided for @mixMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get mixMoveUp;

  /// No description provided for @mixMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get mixMoveDown;

  /// No description provided for @mixOpenEditor.
  ///
  /// In en, this message translates to:
  /// **'Open editor'**
  String get mixOpenEditor;

  /// No description provided for @mixResetEffect.
  ///
  /// In en, this message translates to:
  /// **'Reset to defaults'**
  String get mixResetEffect;

  /// No description provided for @mixEffectPower.
  ///
  /// In en, this message translates to:
  /// **'On / bypass'**
  String get mixEffectPower;

  /// No description provided for @mixSlotMix.
  ///
  /// In en, this message translates to:
  /// **'Slot mix (dry/wet)'**
  String get mixSlotMix;

  /// No description provided for @mixRouting.
  ///
  /// In en, this message translates to:
  /// **'Routing'**
  String get mixRouting;

  /// No description provided for @mixSendsTo.
  ///
  /// In en, this message translates to:
  /// **'Sends to'**
  String get mixSendsTo;

  /// No description provided for @mixReceivesFrom.
  ///
  /// In en, this message translates to:
  /// **'Receives from'**
  String get mixReceivesFrom;

  /// No description provided for @mixNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing'**
  String get mixNothing;

  /// No description provided for @mixNotRouted.
  ///
  /// In en, this message translates to:
  /// **'Not routed: this insert is silent.'**
  String get mixNotRouted;

  /// No description provided for @mixAddRoute.
  ///
  /// In en, this message translates to:
  /// **'Add route'**
  String get mixAddRoute;

  /// No description provided for @mixSidechainTag.
  ///
  /// In en, this message translates to:
  /// **'SC'**
  String get mixSidechainTag;

  /// No description provided for @mixSidechainShort.
  ///
  /// In en, this message translates to:
  /// **'sidechain'**
  String get mixSidechainShort;

  /// No description provided for @mixMasterNoRoutes.
  ///
  /// In en, this message translates to:
  /// **'The master goes to the audio output.'**
  String get mixMasterNoRoutes;

  /// No description provided for @fxCatEqFilter.
  ///
  /// In en, this message translates to:
  /// **'EQ and filter'**
  String get fxCatEqFilter;

  /// No description provided for @fxCatDynamics.
  ///
  /// In en, this message translates to:
  /// **'Dynamics'**
  String get fxCatDynamics;

  /// No description provided for @fxCatSpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get fxCatSpace;

  /// No description provided for @fxCatModulation.
  ///
  /// In en, this message translates to:
  /// **'Modulation'**
  String get fxCatModulation;

  /// No description provided for @fxCatColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get fxCatColor;

  /// No description provided for @fxCatStereo.
  ///
  /// In en, this message translates to:
  /// **'Stereo'**
  String get fxCatStereo;

  /// No description provided for @fxCatAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Analysis'**
  String get fxCatAnalysis;

  /// No description provided for @fxOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get fxOn;

  /// No description provided for @fxOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get fxOff;

  /// No description provided for @fxIn.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get fxIn;

  /// No description provided for @fxOut.
  ///
  /// In en, this message translates to:
  /// **'Out'**
  String get fxOut;

  /// No description provided for @fxKey.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get fxKey;

  /// No description provided for @fxGateOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get fxGateOpen;

  /// No description provided for @fxGateClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get fxGateClosed;

  /// No description provided for @fxEqHint.
  ///
  /// In en, this message translates to:
  /// **'Drag a point to set frequency and gain; wheel sets Q; double-click turns the band on or off.'**
  String get fxEqHint;

  /// No description provided for @fxBandN.
  ///
  /// In en, this message translates to:
  /// **'Band {n}'**
  String fxBandN(String n);

  /// No description provided for @fxNoSidechain.
  ///
  /// In en, this message translates to:
  /// **'No sidechain input. Right-click another insert\'s route button and choose \"Sidechain to this insert\".'**
  String get fxNoSidechain;

  /// No description provided for @fxSidechainFrom.
  ///
  /// In en, this message translates to:
  /// **'Sidechain from {names}'**
  String fxSidechainFrom(String names);

  /// No description provided for @fxTunerNoPitch.
  ///
  /// In en, this message translates to:
  /// **'No clear pitch'**
  String get fxTunerNoPitch;

  /// No description provided for @fxTunerCents.
  ///
  /// In en, this message translates to:
  /// **'{cents} cents'**
  String fxTunerCents(String cents);

  /// No description provided for @fxLatency.
  ///
  /// In en, this message translates to:
  /// **'Adds {n} samples of latency (oversampled).'**
  String fxLatency(String n);

  /// No description provided for @fxWindowHint.
  ///
  /// In en, this message translates to:
  /// **'{effect} on {insert}'**
  String fxWindowHint(String effect, String insert);

  /// No description provided for @histAddAutomation.
  ///
  /// In en, this message translates to:
  /// **'Create automation clip'**
  String get histAddAutomation;

  /// No description provided for @histRecordAutomation.
  ///
  /// In en, this message translates to:
  /// **'Record automation'**
  String get histRecordAutomation;

  /// No description provided for @histEditAutomation.
  ///
  /// In en, this message translates to:
  /// **'Edit automation'**
  String get histEditAutomation;

  /// No description provided for @histMidiControl.
  ///
  /// In en, this message translates to:
  /// **'MIDI control'**
  String get histMidiControl;

  /// No description provided for @histMidiLearn.
  ///
  /// In en, this message translates to:
  /// **'Link MIDI controller'**
  String get histMidiLearn;

  /// No description provided for @histMidiForget.
  ///
  /// In en, this message translates to:
  /// **'Remove MIDI link'**
  String get histMidiForget;

  /// No description provided for @autoCreateClip.
  ///
  /// In en, this message translates to:
  /// **'Create automation clip'**
  String get autoCreateClip;

  /// No description provided for @autoMidiLearn.
  ///
  /// In en, this message translates to:
  /// **'MIDI learn'**
  String get autoMidiLearn;

  /// No description provided for @autoMidiForget.
  ///
  /// In en, this message translates to:
  /// **'Forget MIDI link ({source})'**
  String autoMidiForget(String source);

  /// No description provided for @autoMidiCc.
  ///
  /// In en, this message translates to:
  /// **'CC {number}'**
  String autoMidiCc(String number);

  /// No description provided for @autoMidiPitchBend.
  ///
  /// In en, this message translates to:
  /// **'Pitch bend'**
  String get autoMidiPitchBend;

  /// No description provided for @autoMidiLearning.
  ///
  /// In en, this message translates to:
  /// **'MIDI learn: move a knob, fader or wheel on your MIDI device to control {name}.'**
  String autoMidiLearning(String name);

  /// No description provided for @autoMidiCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get autoMidiCancel;

  /// No description provided for @autoEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Automation · {name}'**
  String autoEditorTitle(String name);

  /// No description provided for @autoEditorHint.
  ///
  /// In en, this message translates to:
  /// **'Double-click adds a point. Drag points to move them; right-click a point to change its curve or delete it.'**
  String get autoEditorHint;

  /// No description provided for @autoCurveLinear.
  ///
  /// In en, this message translates to:
  /// **'Linear'**
  String get autoCurveLinear;

  /// No description provided for @autoCurveStep.
  ///
  /// In en, this message translates to:
  /// **'Step'**
  String get autoCurveStep;

  /// No description provided for @autoCurveSmooth.
  ///
  /// In en, this message translates to:
  /// **'Smooth'**
  String get autoCurveSmooth;

  /// No description provided for @autoDeletePoint.
  ///
  /// In en, this message translates to:
  /// **'Delete point'**
  String get autoDeletePoint;

  /// No description provided for @autoTargetMissing.
  ///
  /// In en, this message translates to:
  /// **'The parameter this clip controlled no longer exists.'**
  String get autoTargetMissing;

  /// No description provided for @playlistEditAutomation.
  ///
  /// In en, this message translates to:
  /// **'Edit automation…'**
  String get playlistEditAutomation;

  /// No description provided for @recFilterHint.
  ///
  /// In en, this message translates to:
  /// **'What recording captures, and punch in/out.'**
  String get recFilterHint;

  /// No description provided for @recNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes (pattern mode)'**
  String get recNotes;

  /// No description provided for @recAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation (song mode)'**
  String get recAutomation;

  /// No description provided for @recAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio (song mode)'**
  String get recAudio;

  /// No description provided for @recPunch.
  ///
  /// In en, this message translates to:
  /// **'Punch in/out at the loop range'**
  String get recPunch;

  /// No description provided for @histRecordAudio.
  ///
  /// In en, this message translates to:
  /// **'Record audio'**
  String get histRecordAudio;

  /// No description provided for @recTakeName.
  ///
  /// In en, this message translates to:
  /// **'{insert} take {n}'**
  String recTakeName(String insert, String n);

  /// No description provided for @recNoArmed.
  ///
  /// In en, this message translates to:
  /// **'Arm a mixer insert that has an input to record audio.'**
  String get recNoArmed;

  /// No description provided for @recInputClosed.
  ///
  /// In en, this message translates to:
  /// **'No input device is open. Choose one in Settings › Recording.'**
  String get recInputClosed;

  /// No description provided for @recWriteError.
  ///
  /// In en, this message translates to:
  /// **'Could not save the recording: {error}'**
  String recWriteError(String error);

  /// No description provided for @recLostAudio.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms of the recording was lost because saving fell behind; that part is silent.'**
  String recLostAudio(String ms);

  /// No description provided for @mixInput.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get mixInput;

  /// No description provided for @mixInputHint.
  ///
  /// In en, this message translates to:
  /// **'Audio input this insert records and monitors.'**
  String get mixInputHint;

  /// No description provided for @mixInputNone.
  ///
  /// In en, this message translates to:
  /// **'No input'**
  String get mixInputNone;

  /// No description provided for @mixInputMono.
  ///
  /// In en, this message translates to:
  /// **'In {n}'**
  String mixInputMono(String n);

  /// No description provided for @mixInputStereo.
  ///
  /// In en, this message translates to:
  /// **'In {a}–{b}'**
  String mixInputStereo(String a, String b);

  /// No description provided for @mixArm.
  ///
  /// In en, this message translates to:
  /// **'Arm for recording'**
  String get mixArm;

  /// No description provided for @mixArmHint.
  ///
  /// In en, this message translates to:
  /// **'Record this insert\'s input into the playlist when recording in song mode.'**
  String get mixArmHint;

  /// No description provided for @mixMonitor.
  ///
  /// In en, this message translates to:
  /// **'Monitor input'**
  String get mixMonitor;

  /// No description provided for @mixMonitorHint.
  ///
  /// In en, this message translates to:
  /// **'Hear the input through this insert. Use headphones to avoid feedback.'**
  String get mixMonitorHint;

  /// No description provided for @setRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get setRecording;

  /// No description provided for @setInputDevice.
  ///
  /// In en, this message translates to:
  /// **'Input device'**
  String get setInputDevice;

  /// No description provided for @setInputDeviceHint.
  ///
  /// In en, this message translates to:
  /// **'Microphone or audio interface for recording and monitoring. It opens when an insert has an input.'**
  String get setInputDeviceHint;

  /// No description provided for @setInputNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get setInputNone;

  /// No description provided for @setInputStatus.
  ///
  /// In en, this message translates to:
  /// **'{name} · {rate} Hz · {channels} ch'**
  String setInputStatus(String name, String rate, String channels);

  /// No description provided for @setInputIdle.
  ///
  /// In en, this message translates to:
  /// **'Closed until an insert has an input.'**
  String get setInputIdle;

  /// No description provided for @setInputError.
  ///
  /// In en, this message translates to:
  /// **'Input error: {error}'**
  String setInputError(String error);

  /// No description provided for @setRecordingsFolder.
  ///
  /// In en, this message translates to:
  /// **'Recordings folder'**
  String get setRecordingsFolder;

  /// No description provided for @setChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get setChooseFolder;

  /// No description provided for @setLatency.
  ///
  /// In en, this message translates to:
  /// **'Latency compensation'**
  String get setLatency;

  /// No description provided for @setLatencyMeasured.
  ///
  /// In en, this message translates to:
  /// **'Measured: input {input} ms + output {output} ms'**
  String setLatencyMeasured(String input, String output);

  /// No description provided for @setLatencyUnknown.
  ///
  /// In en, this message translates to:
  /// **'Measured when the input is open.'**
  String get setLatencyUnknown;

  /// No description provided for @setLatencyOffset.
  ///
  /// In en, this message translates to:
  /// **'Manual offset'**
  String get setLatencyOffset;

  /// No description provided for @setLatencyOffsetHint.
  ///
  /// In en, this message translates to:
  /// **'Added to the measured latency. Raise it if recordings land late, lower it if early.'**
  String get setLatencyOffsetHint;

  /// No description provided for @fileKindAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio files'**
  String get fileKindAudio;

  /// No description provided for @fileKindSoundFont.
  ///
  /// In en, this message translates to:
  /// **'SoundFont'**
  String get fileKindSoundFont;

  /// No description provided for @fileKindProject.
  ///
  /// In en, this message translates to:
  /// **'Edner records 6 project'**
  String get fileKindProject;

  /// No description provided for @fileKindMidi.
  ///
  /// In en, this message translates to:
  /// **'MIDI file'**
  String get fileKindMidi;

  /// No description provided for @tplBasic.
  ///
  /// In en, this message translates to:
  /// **'Basic: four drum channels'**
  String get tplBasic;

  /// No description provided for @tplEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get tplEmpty;

  /// No description provided for @tplBeat.
  ///
  /// In en, this message translates to:
  /// **'Starter beat'**
  String get tplBeat;

  /// No description provided for @tplSynths.
  ///
  /// In en, this message translates to:
  /// **'Synths and drums'**
  String get tplSynths;

  /// No description provided for @tplVocal.
  ///
  /// In en, this message translates to:
  /// **'Vocal recording'**
  String get tplVocal;

  /// No description provided for @tplBass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get tplBass;

  /// No description provided for @tplKeys.
  ///
  /// In en, this message translates to:
  /// **'Keys'**
  String get tplKeys;

  /// No description provided for @tplPad.
  ///
  /// In en, this message translates to:
  /// **'Pad'**
  String get tplPad;

  /// No description provided for @tplLead.
  ///
  /// In en, this message translates to:
  /// **'Lead'**
  String get tplLead;

  /// No description provided for @tplVocalName.
  ///
  /// In en, this message translates to:
  /// **'Vocal'**
  String get tplVocalName;

  /// No description provided for @tplReverb.
  ///
  /// In en, this message translates to:
  /// **'Reverb'**
  String get tplReverb;

  /// No description provided for @tplSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save as template'**
  String get tplSaveTitle;

  /// No description provided for @tplSaved.
  ///
  /// In en, this message translates to:
  /// **'Template “{name}” saved.'**
  String tplSaved(String name);

  /// No description provided for @docUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get docUntitled;

  /// No description provided for @docUnsavedTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes'**
  String get docUnsavedTitle;

  /// No description provided for @docUnsavedMessage.
  ///
  /// In en, this message translates to:
  /// **'Save the changes to “{name}” first?'**
  String docUnsavedMessage(String name);

  /// No description provided for @docDontSave.
  ///
  /// In en, this message translates to:
  /// **'Don\'t save'**
  String get docDontSave;

  /// No description provided for @docSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get docSave;

  /// No description provided for @docOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening…'**
  String get docOpening;

  /// No description provided for @docSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get docSaving;

  /// No description provided for @docOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened “{name}”.'**
  String docOpened(String name);

  /// No description provided for @docSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved “{name}”.'**
  String docSaved(String name);

  /// No description provided for @docSavedMissing.
  ///
  /// In en, this message translates to:
  /// **'Saved “{name}”. {count} missing files are kept as references only.'**
  String docSavedMissing(String name, String count);

  /// No description provided for @docReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace file'**
  String get docReplaceTitle;

  /// No description provided for @docReplaceMessage.
  ///
  /// In en, this message translates to:
  /// **'“{name}” already exists. Replace it?'**
  String docReplaceMessage(String name);

  /// No description provided for @docReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get docReplace;

  /// No description provided for @docOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the project'**
  String get docOpenFailed;

  /// No description provided for @docSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the project'**
  String get docSaveFailed;

  /// No description provided for @docErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'The file was not found:\n{path}'**
  String docErrNotFound(String path);

  /// No description provided for @docErrUnreadable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is damaged or is not a Edner records 6 project.'**
  String docErrUnreadable(String name);

  /// No description provided for @docErrNotAProject.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is not a Edner records 6 project.'**
  String docErrNotAProject(String name);

  /// No description provided for @docErrNewer.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was saved by a newer version of Edner records 6. Update the app to open it.'**
  String docErrNewer(String name);

  /// No description provided for @docErrWrite.
  ///
  /// In en, this message translates to:
  /// **'{path} could not be written.\n{detail}'**
  String docErrWrite(String path, String detail);

  /// No description provided for @missingTitle.
  ///
  /// In en, this message translates to:
  /// **'Missing files'**
  String get missingTitle;

  /// No description provided for @missingMessage.
  ///
  /// In en, this message translates to:
  /// **'{count} files this project uses were not found. Channels and clips that use them stay silent until the files are found.'**
  String missingMessage(String count);

  /// No description provided for @missingNone.
  ///
  /// In en, this message translates to:
  /// **'All files were found.'**
  String get missingNone;

  /// No description provided for @missingSearch.
  ///
  /// In en, this message translates to:
  /// **'Search a folder…'**
  String get missingSearch;

  /// No description provided for @missingSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get missingSearching;

  /// No description provided for @missingFound.
  ///
  /// In en, this message translates to:
  /// **'Found {found} of {total}.'**
  String missingFound(String found, String total);

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get historyStart;

  /// No description provided for @historyOlder.
  ///
  /// In en, this message translates to:
  /// **'Older steps (not kept)'**
  String get historyOlder;

  /// No description provided for @histRelinkFiles.
  ///
  /// In en, this message translates to:
  /// **'Relink files'**
  String get histRelinkFiles;

  /// No description provided for @recoverTitle.
  ///
  /// In en, this message translates to:
  /// **'Recover unsaved work'**
  String get recoverTitle;

  /// No description provided for @recoverMessage.
  ///
  /// In en, this message translates to:
  /// **'Edner records 6 did not close normally. Unsaved changes to “{name}” from {time} can be recovered.'**
  String recoverMessage(String name, String time);

  /// No description provided for @recoverRecover.
  ///
  /// In en, this message translates to:
  /// **'Recover'**
  String get recoverRecover;

  /// No description provided for @recoverDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get recoverDiscard;

  /// No description provided for @recoverLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get recoverLater;

  /// No description provided for @recoverDone.
  ///
  /// In en, this message translates to:
  /// **'Recovered “{name}”. Save it to keep it.'**
  String recoverDone(String name);

  /// No description provided for @recoverFailed.
  ///
  /// In en, this message translates to:
  /// **'The recovered work could not be read: {error}'**
  String recoverFailed(String error);

  /// No description provided for @menuNewFromTemplate.
  ///
  /// In en, this message translates to:
  /// **'New from template'**
  String get menuNewFromTemplate;

  /// No description provided for @menuOpen.
  ///
  /// In en, this message translates to:
  /// **'Open…'**
  String get menuOpen;

  /// No description provided for @menuOpenRecent.
  ///
  /// In en, this message translates to:
  /// **'Open recent'**
  String get menuOpenRecent;

  /// No description provided for @menuRecentEmpty.
  ///
  /// In en, this message translates to:
  /// **'No recent projects'**
  String get menuRecentEmpty;

  /// No description provided for @menuRecentClear.
  ///
  /// In en, this message translates to:
  /// **'Clear list'**
  String get menuRecentClear;

  /// No description provided for @menuSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get menuSave;

  /// No description provided for @menuSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save as…'**
  String get menuSaveAs;

  /// No description provided for @menuSaveAsTemplate.
  ///
  /// In en, this message translates to:
  /// **'Save as template…'**
  String get menuSaveAsTemplate;

  /// No description provided for @menuDownloadProject.
  ///
  /// In en, this message translates to:
  /// **'Download project'**
  String get menuDownloadProject;

  /// No description provided for @webDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get webDownload;

  /// No description provided for @webUploadSounds.
  ///
  /// In en, this message translates to:
  /// **'Upload sounds…'**
  String get webUploadSounds;

  /// No description provided for @webUploadSoundsHint.
  ///
  /// In en, this message translates to:
  /// **'Put sounds and SoundFonts from this computer into the browser (under Uploads)'**
  String get webUploadSoundsHint;

  /// No description provided for @menuHistory.
  ///
  /// In en, this message translates to:
  /// **'History…'**
  String get menuHistory;

  /// No description provided for @settingsAutosave.
  ///
  /// In en, this message translates to:
  /// **'Autosave'**
  String get settingsAutosave;

  /// No description provided for @settingsAutosaveHint.
  ///
  /// In en, this message translates to:
  /// **'How often unsaved work is kept for recovery after a crash.'**
  String get settingsAutosaveHint;

  /// No description provided for @settingsAutosaveOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsAutosaveOff;

  /// No description provided for @settingsAutosaveMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n} min'**
  String settingsAutosaveMinutes(String n);

  /// No description provided for @histImportMidi.
  ///
  /// In en, this message translates to:
  /// **'Import MIDI'**
  String get histImportMidi;

  /// No description provided for @midiDrums.
  ///
  /// In en, this message translates to:
  /// **'Drums'**
  String get midiDrums;

  /// No description provided for @midiPartName.
  ///
  /// In en, this message translates to:
  /// **'MIDI channel {n}'**
  String midiPartName(String n);

  /// No description provided for @menuImportMidi.
  ///
  /// In en, this message translates to:
  /// **'Import MIDI…'**
  String get menuImportMidi;

  /// No description provided for @menuExportMidi.
  ///
  /// In en, this message translates to:
  /// **'Export MIDI…'**
  String get menuExportMidi;

  /// No description provided for @midiImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import MIDI'**
  String get midiImportTitle;

  /// No description provided for @midiImportSummary.
  ///
  /// In en, this message translates to:
  /// **'“{name}”: {parts} parts, {notes} notes, {bars} bars. Each part becomes a channel; all notes go into a new pattern, placed on the playlist.'**
  String midiImportSummary(String name, String parts, String notes, String bars);

  /// No description provided for @midiUseTempo.
  ///
  /// In en, this message translates to:
  /// **'Use the file\'s tempo ({tempo} BPM) and time signature'**
  String midiUseTempo(String tempo);

  /// No description provided for @midiImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get midiImport;

  /// No description provided for @midiImported.
  ///
  /// In en, this message translates to:
  /// **'Imported {parts} parts and {notes} notes from “{name}”.'**
  String midiImported(String parts, String notes, String name);

  /// No description provided for @midiReadFailed.
  ///
  /// In en, this message translates to:
  /// **'“{name}” could not be read as a MIDI file: {error}'**
  String midiReadFailed(String name, String error);

  /// No description provided for @midiNoNotes.
  ///
  /// In en, this message translates to:
  /// **'“{name}” has no notes.'**
  String midiNoNotes(String name);

  /// No description provided for @midiExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export MIDI'**
  String get midiExportTitle;

  /// No description provided for @midiExportWhat.
  ///
  /// In en, this message translates to:
  /// **'Export the whole song (the playlist) or only the current pattern?'**
  String get midiExportWhat;

  /// No description provided for @midiExportSong.
  ///
  /// In en, this message translates to:
  /// **'Whole song'**
  String get midiExportSong;

  /// No description provided for @midiExportPattern.
  ///
  /// In en, this message translates to:
  /// **'Pattern “{name}”'**
  String midiExportPattern(String name);

  /// No description provided for @midiExported.
  ///
  /// In en, this message translates to:
  /// **'MIDI file saved: “{name}”.'**
  String midiExported(String name);

  /// No description provided for @midiNothing.
  ///
  /// In en, this message translates to:
  /// **'There are no notes to export (muted channels and tracks are left out).'**
  String get midiNothing;

  /// No description provided for @midiWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'{path} could not be written: {error}'**
  String midiWriteFailed(String path, String error);

  /// No description provided for @menuExportAudio.
  ///
  /// In en, this message translates to:
  /// **'Export audio…'**
  String get menuExportAudio;

  /// No description provided for @exportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export audio'**
  String get exportTitle;

  /// No description provided for @exportSectionRange.
  ///
  /// In en, this message translates to:
  /// **'Range'**
  String get exportSectionRange;

  /// No description provided for @exportSectionFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get exportSectionFormat;

  /// No description provided for @exportSectionOptions.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get exportSectionOptions;

  /// No description provided for @exportSectionOutput.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get exportSectionOutput;

  /// No description provided for @exportWholeSong.
  ///
  /// In en, this message translates to:
  /// **'Whole song'**
  String get exportWholeSong;

  /// No description provided for @exportLoopRange.
  ///
  /// In en, this message translates to:
  /// **'Loop range'**
  String get exportLoopRange;

  /// No description provided for @exportPattern.
  ///
  /// In en, this message translates to:
  /// **'Pattern “{name}”'**
  String exportPattern(String name);

  /// No description provided for @exportEmptySong.
  ///
  /// In en, this message translates to:
  /// **'The playlist is empty, so only the pattern can be exported.'**
  String get exportEmptySong;

  /// No description provided for @exportRepeats.
  ///
  /// In en, this message translates to:
  /// **'Repeats'**
  String get exportRepeats;

  /// No description provided for @exportTimes.
  ///
  /// In en, this message translates to:
  /// **'×{n}'**
  String exportTimes(String n);

  /// No description provided for @exportLength.
  ///
  /// In en, this message translates to:
  /// **'Length {time}'**
  String exportLength(String time);

  /// No description provided for @exportLengthTail.
  ///
  /// In en, this message translates to:
  /// **'Length {time}, plus the tail'**
  String exportLengthTail(String time);

  /// No description provided for @exportBits.
  ///
  /// In en, this message translates to:
  /// **'{n}-bit'**
  String exportBits(String n);

  /// No description provided for @exportBitsFloat.
  ///
  /// In en, this message translates to:
  /// **'{n}-bit float'**
  String exportBitsFloat(String n);

  /// No description provided for @exportKbps.
  ///
  /// In en, this message translates to:
  /// **'{n} kbps'**
  String exportKbps(String n);

  /// No description provided for @exportKhz.
  ///
  /// In en, this message translates to:
  /// **'{n} kHz'**
  String exportKhz(String n);

  /// No description provided for @exportSampleRate.
  ///
  /// In en, this message translates to:
  /// **'Sample rate'**
  String get exportSampleRate;

  /// No description provided for @exportMp3Checking.
  ///
  /// In en, this message translates to:
  /// **'Looking for ffmpeg…'**
  String get exportMp3Checking;

  /// No description provided for @exportMp3Missing.
  ///
  /// In en, this message translates to:
  /// **'MP3 needs ffmpeg, which was not found on this computer.'**
  String get exportMp3Missing;

  /// No description provided for @exportNormalize.
  ///
  /// In en, this message translates to:
  /// **'Normalize'**
  String get exportNormalize;

  /// No description provided for @exportNormalizeHint.
  ///
  /// In en, this message translates to:
  /// **'Sets the level so the loudest peak sits at −0.1 dBFS (−1 dBFS for MP3).'**
  String get exportNormalizeHint;

  /// No description provided for @exportTail.
  ///
  /// In en, this message translates to:
  /// **'Keep the tail'**
  String get exportTail;

  /// No description provided for @exportTailHint.
  ///
  /// In en, this message translates to:
  /// **'Lets note releases, reverbs and delays ring out after the end.'**
  String get exportTailHint;

  /// No description provided for @exportStems.
  ///
  /// In en, this message translates to:
  /// **'Stems'**
  String get exportStems;

  /// No description provided for @exportStemsHint.
  ///
  /// In en, this message translates to:
  /// **'Also writes one file per mixer insert in use ({count}).'**
  String exportStemsHint(String count);

  /// No description provided for @exportFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get exportFolder;

  /// No description provided for @exportChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get exportChooseFolder;

  /// No description provided for @exportFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get exportFileName;

  /// No description provided for @exportFiles.
  ///
  /// In en, this message translates to:
  /// **'Files: {list}'**
  String exportFiles(String list);

  /// No description provided for @exportMoreFiles.
  ///
  /// In en, this message translates to:
  /// **'{list} and {count} more'**
  String exportMoreFiles(String list, String count);

  /// No description provided for @exportStart.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get exportStart;

  /// No description provided for @exportNoFormat.
  ///
  /// In en, this message translates to:
  /// **'Choose at least one format.'**
  String get exportNoFormat;

  /// No description provided for @exportNoName.
  ///
  /// In en, this message translates to:
  /// **'Enter a file name.'**
  String get exportNoName;

  /// No description provided for @exportRendering.
  ///
  /// In en, this message translates to:
  /// **'Rendering…'**
  String get exportRendering;

  /// No description provided for @exportRenderingTail.
  ///
  /// In en, this message translates to:
  /// **'Rendering the tail…'**
  String get exportRenderingTail;

  /// No description provided for @exportEncoding.
  ///
  /// In en, this message translates to:
  /// **'Writing files…'**
  String get exportEncoding;

  /// No description provided for @exportDone.
  ///
  /// In en, this message translates to:
  /// **'Export finished'**
  String get exportDone;

  /// No description provided for @exportDoneSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} files · {time} · peak {peak} dBFS'**
  String exportDoneSummary(String count, String time, String peak);

  /// No description provided for @exportGain.
  ///
  /// In en, this message translates to:
  /// **'Normalization gain {gain} dB.'**
  String exportGain(String gain);

  /// No description provided for @exportClipped.
  ///
  /// In en, this message translates to:
  /// **'The audio went over 0 dBFS and clipped. Turn on Normalize or lower the master.'**
  String get exportClipped;

  /// No description provided for @exportSilent.
  ///
  /// In en, this message translates to:
  /// **'The export is silent: nothing played in this range.'**
  String get exportSilent;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'The export failed: {error}'**
  String exportFailed(String error);

  /// No description provided for @exportCancelled.
  ///
  /// In en, this message translates to:
  /// **'The export was cancelled.'**
  String get exportCancelled;

  /// No description provided for @exportShowFolder.
  ///
  /// In en, this message translates to:
  /// **'Show in folder'**
  String get exportShowFolder;

  /// No description provided for @exportReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace files'**
  String get exportReplaceTitle;

  /// No description provided for @exportReplaceMessage.
  ///
  /// In en, this message translates to:
  /// **'These files already exist and will be replaced: {names}'**
  String exportReplaceMessage(String names);

  /// No description provided for @exportEngineMissing.
  ///
  /// In en, this message translates to:
  /// **'The audio engine is not loaded, so nothing can be exported.'**
  String get exportEngineMissing;

  /// No description provided for @exportClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get exportClose;

  /// No description provided for @exportNotice.
  ///
  /// In en, this message translates to:
  /// **'Exported “{name}”.'**
  String exportNotice(String name);

  /// No description provided for @browserSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get browserSearchHint;

  /// No description provided for @browserKeysHint.
  ///
  /// In en, this message translates to:
  /// **'Type to search · ↓ to the list · Enter adds · Space previews · drag onto the Channel Rack or the Playlist'**
  String get browserKeysHint;

  /// No description provided for @browserRootBuiltin.
  ///
  /// In en, this message translates to:
  /// **'Built-in sounds'**
  String get browserRootBuiltin;

  /// No description provided for @browserRootFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get browserRootFavorites;

  /// No description provided for @browserRootRecordings.
  ///
  /// In en, this message translates to:
  /// **'Recordings'**
  String get browserRootRecordings;

  /// No description provided for @browserRootProjects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get browserRootProjects;

  /// No description provided for @browserAddFolder.
  ///
  /// In en, this message translates to:
  /// **'Add folder…'**
  String get browserAddFolder;

  /// No description provided for @browserAddFolderHint.
  ///
  /// In en, this message translates to:
  /// **'Add a folder of sounds to the browser'**
  String get browserAddFolderHint;

  /// No description provided for @browserFolderExists.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is already in the browser'**
  String browserFolderExists(String name);

  /// No description provided for @browserRemoveFolder.
  ///
  /// In en, this message translates to:
  /// **'Remove from browser'**
  String get browserRemoveFolder;

  /// No description provided for @browserRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get browserRefresh;

  /// No description provided for @browserCollapseAll.
  ///
  /// In en, this message translates to:
  /// **'Collapse all'**
  String get browserCollapseAll;

  /// No description provided for @browserMore.
  ///
  /// In en, this message translates to:
  /// **'More browser commands'**
  String get browserMore;

  /// No description provided for @browserAutoPreview.
  ///
  /// In en, this message translates to:
  /// **'Auto preview'**
  String get browserAutoPreview;

  /// No description provided for @browserAutoPreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Auto preview: a click on a sound plays it'**
  String get browserAutoPreviewHint;

  /// No description provided for @browserPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get browserPreview;

  /// No description provided for @browserPreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Press play to hear it'**
  String get browserPreviewHint;

  /// No description provided for @browserStop.
  ///
  /// In en, this message translates to:
  /// **'Stop preview'**
  String get browserStop;

  /// No description provided for @browserVolume.
  ///
  /// In en, this message translates to:
  /// **'Preview volume'**
  String get browserVolume;

  /// No description provided for @browserAddToRack.
  ///
  /// In en, this message translates to:
  /// **'Add to Channel Rack'**
  String get browserAddToRack;

  /// No description provided for @browserReplaceSample.
  ///
  /// In en, this message translates to:
  /// **'Replace the sound of “{name}”'**
  String browserReplaceSample(String name);

  /// No description provided for @browserUseInPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Place in Playlist'**
  String get browserUseInPlaylist;

  /// No description provided for @browserUseInPlaylistNotice.
  ///
  /// In en, this message translates to:
  /// **'Click in the Playlist to place “{name}”'**
  String browserUseInPlaylistNotice(String name);

  /// No description provided for @browserAddFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get browserAddFavorite;

  /// No description provided for @browserRemoveFavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get browserRemoveFavorite;

  /// No description provided for @browserShowInFolder.
  ///
  /// In en, this message translates to:
  /// **'Show in folder'**
  String get browserShowInFolder;

  /// No description provided for @browserShowInTree.
  ///
  /// In en, this message translates to:
  /// **'Show in browser tree'**
  String get browserShowInTree;

  /// No description provided for @browserOpenProject.
  ///
  /// In en, this message translates to:
  /// **'Open project'**
  String get browserOpenProject;

  /// No description provided for @browserImportMidi.
  ///
  /// In en, this message translates to:
  /// **'Import MIDI'**
  String get browserImportMidi;

  /// No description provided for @browserEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing usable here'**
  String get browserEmpty;

  /// No description provided for @browserNoFavorites.
  ///
  /// In en, this message translates to:
  /// **'Star a file or folder to keep it here'**
  String get browserNoFavorites;

  /// No description provided for @browserLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading…'**
  String get browserLoading;

  /// No description provided for @browserFolderMissing.
  ///
  /// In en, this message translates to:
  /// **'Folder not found'**
  String get browserFolderMissing;

  /// No description provided for @browserFolderError.
  ///
  /// In en, this message translates to:
  /// **'Cannot read: {error}'**
  String browserFolderError(String error);

  /// No description provided for @browserSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get browserSearching;

  /// No description provided for @browserNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches “{query}”'**
  String browserNoResults(String query);

  /// No description provided for @browserResults.
  ///
  /// In en, this message translates to:
  /// **'{count} found'**
  String browserResults(String count);

  /// No description provided for @browserResultsCapped.
  ///
  /// In en, this message translates to:
  /// **'First {count} shown: type more to narrow it down'**
  String browserResultsCapped(String count);

  /// No description provided for @browserNothingSelected.
  ///
  /// In en, this message translates to:
  /// **'Click a sound to hear it'**
  String get browserNothingSelected;

  /// No description provided for @browserPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Cannot play: {error}'**
  String browserPreviewFailed(String error);

  /// No description provided for @browserPreviewCut.
  ///
  /// In en, this message translates to:
  /// **'first {duration}'**
  String browserPreviewCut(String duration);

  /// No description provided for @browserMono.
  ///
  /// In en, this message translates to:
  /// **'mono'**
  String get browserMono;

  /// No description provided for @browserStereo.
  ///
  /// In en, this message translates to:
  /// **'stereo'**
  String get browserStereo;

  /// No description provided for @browserKindProject.
  ///
  /// In en, this message translates to:
  /// **'Project: double-click to open'**
  String get browserKindProject;

  /// No description provided for @browserKindMidi.
  ///
  /// In en, this message translates to:
  /// **'MIDI file: double-click to import'**
  String get browserKindMidi;

  /// No description provided for @browserKindSoundFont.
  ///
  /// In en, this message translates to:
  /// **'SoundFont: double-click or drag to add a channel'**
  String get browserKindSoundFont;

  /// No description provided for @browserBuiltinHint.
  ///
  /// In en, this message translates to:
  /// **'Built-in sound, synthesized by the engine'**
  String get browserBuiltinHint;

  /// No description provided for @browserChannelAdded.
  ///
  /// In en, this message translates to:
  /// **'Added “{name}” to the Channel Rack'**
  String browserChannelAdded(String name);

  /// No description provided for @browserDropAdd.
  ///
  /// In en, this message translates to:
  /// **'Drop to add a channel'**
  String get browserDropAdd;

  /// No description provided for @browserDropReplace.
  ///
  /// In en, this message translates to:
  /// **'Drop to replace the sound of “{name}”'**
  String browserDropReplace(String name);

  /// No description provided for @browserDropPlace.
  ///
  /// In en, this message translates to:
  /// **'Drop to place it on the Playlist'**
  String get browserDropPlace;

  /// No description provided for @panelNarration.
  ///
  /// In en, this message translates to:
  /// **'Narration'**
  String get panelNarration;

  /// No description provided for @histNarrationSettings.
  ///
  /// In en, this message translates to:
  /// **'Narration settings'**
  String get histNarrationSettings;

  /// No description provided for @histNarrationAddLines.
  ///
  /// In en, this message translates to:
  /// **'Add narration lines'**
  String get histNarrationAddLines;

  /// No description provided for @histNarrationText.
  ///
  /// In en, this message translates to:
  /// **'Edit narration text'**
  String get histNarrationText;

  /// No description provided for @histNarrationDeleteLines.
  ///
  /// In en, this message translates to:
  /// **'Delete narration lines'**
  String get histNarrationDeleteLines;

  /// No description provided for @histNarrationMoveLine.
  ///
  /// In en, this message translates to:
  /// **'Move narration line'**
  String get histNarrationMoveLine;

  /// No description provided for @histNarrationTake.
  ///
  /// In en, this message translates to:
  /// **'New narration take'**
  String get histNarrationTake;

  /// No description provided for @histNarrationChooseTake.
  ///
  /// In en, this message translates to:
  /// **'Choose narration take'**
  String get histNarrationChooseTake;

  /// No description provided for @histNarrationDeleteTake.
  ///
  /// In en, this message translates to:
  /// **'Delete narration take'**
  String get histNarrationDeleteTake;

  /// No description provided for @histNarrationInsert.
  ///
  /// In en, this message translates to:
  /// **'Place narration'**
  String get histNarrationInsert;

  /// No description provided for @histNarrationDucking.
  ///
  /// In en, this message translates to:
  /// **'Narration ducking'**
  String get histNarrationDucking;

  /// No description provided for @narrTrackName.
  ///
  /// In en, this message translates to:
  /// **'Narrator'**
  String get narrTrackName;

  /// No description provided for @narrInsertName.
  ///
  /// In en, this message translates to:
  /// **'Narrator'**
  String get narrInsertName;

  /// No description provided for @narrMusicBusName.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get narrMusicBusName;

  /// No description provided for @narrEnable.
  ///
  /// In en, this message translates to:
  /// **'Narration panel'**
  String get narrEnable;

  /// No description provided for @narrEnableHint.
  ///
  /// In en, this message translates to:
  /// **'Speaks your text and places it on a Narrator track. Off: nothing about it shows in the app.'**
  String get narrEnableHint;

  /// No description provided for @narrOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get narrOff;

  /// No description provided for @narrOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get narrOn;

  /// No description provided for @narrChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get narrChecking;

  /// No description provided for @narrRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get narrRunning;

  /// No description provided for @narrInstalledOff.
  ///
  /// In en, this message translates to:
  /// **'Installed, not running'**
  String get narrInstalledOff;

  /// No description provided for @narrNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed on this computer'**
  String get narrNotInstalled;

  /// No description provided for @narrStartingUp.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get narrStartingUp;

  /// No description provided for @narrLaunching.
  ///
  /// In en, this message translates to:
  /// **'Starting VoiceStudio… {secs} s'**
  String narrLaunching(String secs);

  /// No description provided for @narrDenied.
  ///
  /// In en, this message translates to:
  /// **'Refuses the API key'**
  String get narrDenied;

  /// No description provided for @narrNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'No answer from {address}'**
  String narrNoAnswer(String address);

  /// No description provided for @narrStartFailed.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio did not get ready in time. Its own window may say why.'**
  String get narrStartFailed;

  /// No description provided for @narrStart.
  ///
  /// In en, this message translates to:
  /// **'Start VoiceStudio'**
  String get narrStart;

  /// No description provided for @narrStartShort.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get narrStartShort;

  /// No description provided for @narrStopWaiting.
  ///
  /// In en, this message translates to:
  /// **'Stop waiting'**
  String get narrStopWaiting;

  /// No description provided for @narrInstall.
  ///
  /// In en, this message translates to:
  /// **'Install VoiceStudio…'**
  String get narrInstall;

  /// No description provided for @narrInstallShort.
  ///
  /// In en, this message translates to:
  /// **'Install…'**
  String get narrInstallShort;

  /// No description provided for @narrCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get narrCheckAgain;

  /// No description provided for @narrProgram.
  ///
  /// In en, this message translates to:
  /// **'Program'**
  String get narrProgram;

  /// No description provided for @narrProgramHint.
  ///
  /// In en, this message translates to:
  /// **'What Start runs. Found from the installer\'s registry entry and the usual folders.'**
  String get narrProgramHint;

  /// No description provided for @narrProgramNone.
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get narrProgramNone;

  /// No description provided for @narrProgramChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get narrProgramChoose;

  /// No description provided for @narrProgramAuto.
  ///
  /// In en, this message translates to:
  /// **'Find automatically'**
  String get narrProgramAuto;

  /// No description provided for @narrProgramKind.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio program'**
  String get narrProgramKind;

  /// No description provided for @narrAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get narrAddress;

  /// No description provided for @narrAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Where VoiceStudio answers. Empty means this computer, port 3900.'**
  String get narrAddressHint;

  /// No description provided for @narrAddressBad.
  ///
  /// In en, this message translates to:
  /// **'Write an http or https address, for example {example}.'**
  String narrAddressBad(String example);

  /// No description provided for @narrApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get narrApply;

  /// No description provided for @narrThisComputer.
  ///
  /// In en, this message translates to:
  /// **'This computer'**
  String get narrThisComputer;

  /// No description provided for @narrApiKey.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get narrApiKey;

  /// No description provided for @narrApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Only needed when VoiceStudio runs on another computer. Kept in this app\'s settings, on Windows encrypted for your account.'**
  String get narrApiKeyHint;

  /// No description provided for @narrAboutService.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio is a separate program with its own license (AGPL-3.0). Edner records 6 contains none of it and only talks to it over HTTP.'**
  String get narrAboutService;

  /// No description provided for @narrCatalogInfo.
  ///
  /// In en, this message translates to:
  /// **'Voices: {voices} · effect presets: {presets}'**
  String narrCatalogInfo(String voices, String presets);

  /// No description provided for @narrCatalogFailed.
  ///
  /// In en, this message translates to:
  /// **'The voices could not be read: {error}'**
  String narrCatalogFailed(String error);

  /// No description provided for @narrInstTitle.
  ///
  /// In en, this message translates to:
  /// **'Install VoiceStudio'**
  String get narrInstTitle;

  /// No description provided for @narrInstIntro.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio is a separate program by its own authors. Nothing is downloaded or installed until you choose a way below; its own installer does the rest.'**
  String get narrInstIntro;

  /// No description provided for @narrInstSize.
  ///
  /// In en, this message translates to:
  /// **'Disk space'**
  String get narrInstSize;

  /// No description provided for @narrInstSizeValue.
  ///
  /// In en, this message translates to:
  /// **'About 5 GB; up to 9 GB with an NVIDIA GPU'**
  String get narrInstSizeValue;

  /// No description provided for @narrInstLicense.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get narrInstLicense;

  /// No description provided for @narrInstModel.
  ///
  /// In en, this message translates to:
  /// **'Voice model'**
  String get narrInstModel;

  /// No description provided for @narrInstModelValue.
  ///
  /// In en, this message translates to:
  /// **'The default model is for non-commercial use only. Check its license before you publish or sell speech made with it.'**
  String get narrInstModelValue;

  /// No description provided for @narrInstSource.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get narrInstSource;

  /// No description provided for @narrInstAgree.
  ///
  /// In en, this message translates to:
  /// **'I have read this and want to install it'**
  String get narrInstAgree;

  /// No description provided for @narrInstAgreeFirst.
  ///
  /// In en, this message translates to:
  /// **'First confirm what is written above.'**
  String get narrInstAgreeFirst;

  /// No description provided for @narrInstMethodInstaller.
  ///
  /// In en, this message translates to:
  /// **'Official installer'**
  String get narrInstMethodInstaller;

  /// No description provided for @narrInstAsking.
  ///
  /// In en, this message translates to:
  /// **'Asking GitHub for the latest release…'**
  String get narrInstAsking;

  /// No description provided for @narrInstReleaseInfo.
  ///
  /// In en, this message translates to:
  /// **'Version {version}, {size} MB. It is checked against the published SHA-256 before you open it.'**
  String narrInstReleaseInfo(String version, String size);

  /// No description provided for @narrInstReleaseFailed.
  ///
  /// In en, this message translates to:
  /// **'GitHub did not give the latest release: {error}'**
  String narrInstReleaseFailed(String error);

  /// No description provided for @narrInstDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get narrInstDownload;

  /// No description provided for @narrInstDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading: {done} of {total} MB'**
  String narrInstDownloading(String done, String total);

  /// No description provided for @narrInstDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded and checked:'**
  String get narrInstDownloaded;

  /// No description provided for @narrInstOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the installer'**
  String get narrInstOpen;

  /// No description provided for @narrInstOpened.
  ///
  /// In en, this message translates to:
  /// **'Follow the installer, then press “Check again”.'**
  String get narrInstOpened;

  /// No description provided for @narrInstErrNetwork.
  ///
  /// In en, this message translates to:
  /// **'The download stopped: {error}'**
  String narrInstErrNetwork(String error);

  /// No description provided for @narrInstErrChecksum.
  ///
  /// In en, this message translates to:
  /// **'The file does not match the published SHA-256, so it was deleted.'**
  String get narrInstErrChecksum;

  /// No description provided for @narrInstErrWrite.
  ///
  /// In en, this message translates to:
  /// **'The file could not be saved: {error}'**
  String narrInstErrWrite(String error);

  /// No description provided for @narrInstErrRun.
  ///
  /// In en, this message translates to:
  /// **'It could not be started: {error}'**
  String narrInstErrRun(String error);

  /// No description provided for @narrInstMethodScript.
  ///
  /// In en, this message translates to:
  /// **'Official script'**
  String get narrInstMethodScript;

  /// No description provided for @narrInstScriptInfo.
  ///
  /// In en, this message translates to:
  /// **'Runs in a PowerShell window you can see, without administrator rights.'**
  String get narrInstScriptInfo;

  /// No description provided for @narrInstScriptRun.
  ///
  /// In en, this message translates to:
  /// **'Run in PowerShell'**
  String get narrInstScriptRun;

  /// No description provided for @narrInstScriptAdmin.
  ///
  /// In en, this message translates to:
  /// **'Edner records 6 is running as administrator. Open it normally to run the script.'**
  String get narrInstScriptAdmin;

  /// No description provided for @narrInstMethodStore.
  ///
  /// In en, this message translates to:
  /// **'Microsoft Store'**
  String get narrInstMethodStore;

  /// No description provided for @narrInstStoreInfo.
  ///
  /// In en, this message translates to:
  /// **'The Store downloads and updates it.'**
  String get narrInstStoreInfo;

  /// No description provided for @narrInstStoreOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the Store page'**
  String get narrInstStoreOpen;

  /// No description provided for @narrInstMethodBrew.
  ///
  /// In en, this message translates to:
  /// **'Homebrew'**
  String get narrInstMethodBrew;

  /// No description provided for @narrInstCommands.
  ///
  /// In en, this message translates to:
  /// **'Run this in a terminal:'**
  String get narrInstCommands;

  /// No description provided for @narrInstCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get narrInstCopy;

  /// No description provided for @narrInstCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get narrInstCopied;

  /// No description provided for @narrInstFound.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio is already on this computer, so there is no need to install it again.'**
  String get narrInstFound;

  /// No description provided for @narrInstNotYet.
  ///
  /// In en, this message translates to:
  /// **'Not found yet.'**
  String get narrInstNotYet;

  /// No description provided for @narrVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get narrVoice;

  /// No description provided for @narrVoiceHint.
  ///
  /// In en, this message translates to:
  /// **'The voices of VoiceStudio, your own first. New ones are made there.'**
  String get narrVoiceHint;

  /// No description provided for @narrVoiceDefault.
  ///
  /// In en, this message translates to:
  /// **'Default voice'**
  String get narrVoiceDefault;

  /// No description provided for @narrVoiceSample.
  ///
  /// In en, this message translates to:
  /// **'{name} (sample)'**
  String narrVoiceSample(String name);

  /// No description provided for @narrVoiceMissing.
  ///
  /// In en, this message translates to:
  /// **'{name} (not in {service})'**
  String narrVoiceMissing(String service, String name);

  /// No description provided for @narrLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get narrLanguage;

  /// No description provided for @narrLangAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get narrLangAuto;

  /// No description provided for @narrLangUnknown.
  ///
  /// In en, this message translates to:
  /// **'{service} does not list {language} among its languages.'**
  String narrLangUnknown(String service, String language);

  /// No description provided for @narrEffect.
  ///
  /// In en, this message translates to:
  /// **'Effect'**
  String get narrEffect;

  /// No description provided for @narrEffectHint.
  ///
  /// In en, this message translates to:
  /// **'The effect chain VoiceStudio puts on the speech. The mixer chain of the Narrator insert comes on top.'**
  String get narrEffectHint;

  /// No description provided for @narrFxBroadcast.
  ///
  /// In en, this message translates to:
  /// **'Broadcast'**
  String get narrFxBroadcast;

  /// No description provided for @narrFxCinematic.
  ///
  /// In en, this message translates to:
  /// **'Cinematic'**
  String get narrFxCinematic;

  /// No description provided for @narrFxPodcast.
  ///
  /// In en, this message translates to:
  /// **'Podcast'**
  String get narrFxPodcast;

  /// No description provided for @narrFxRaw.
  ///
  /// In en, this message translates to:
  /// **'None (raw)'**
  String get narrFxRaw;

  /// No description provided for @narrFxWarm.
  ///
  /// In en, this message translates to:
  /// **'Warm'**
  String get narrFxWarm;

  /// No description provided for @narrFxBright.
  ///
  /// In en, this message translates to:
  /// **'Bright'**
  String get narrFxBright;

  /// No description provided for @narrSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get narrSpeed;

  /// No description provided for @narrQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get narrQuality;

  /// No description provided for @narrQualityHint.
  ///
  /// In en, this message translates to:
  /// **'Steps of the speech model: more is cleaner and slower. 32 is the usual value.'**
  String get narrQualityHint;

  /// No description provided for @narrSeed.
  ///
  /// In en, this message translates to:
  /// **'Seed'**
  String get narrSeed;

  /// No description provided for @narrSeedHint.
  ///
  /// In en, this message translates to:
  /// **'The same seed, text and settings give the same reading.'**
  String get narrSeedHint;

  /// No description provided for @narrSeedRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get narrSeedRandom;

  /// No description provided for @narrSeedFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get narrSeedFixed;

  /// No description provided for @narrUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{service} does not take this setting.'**
  String narrUnsupported(String service);

  /// No description provided for @narrScript.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get narrScript;

  /// No description provided for @narrScriptPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Write or paste what the narrator says…'**
  String get narrScriptPlaceholder;

  /// No description provided for @narrSplitLines.
  ///
  /// In en, this message translates to:
  /// **'Each line'**
  String get narrSplitLines;

  /// No description provided for @narrSplitSentences.
  ///
  /// In en, this message translates to:
  /// **'Each sentence'**
  String get narrSplitSentences;

  /// No description provided for @narrSplitWhole.
  ///
  /// In en, this message translates to:
  /// **'One piece'**
  String get narrSplitWhole;

  /// No description provided for @narrSplitHint.
  ///
  /// In en, this message translates to:
  /// **'What becomes a clip of its own.'**
  String get narrSplitHint;

  /// No description provided for @narrAddLines.
  ///
  /// In en, this message translates to:
  /// **'Add to the script'**
  String get narrAddLines;

  /// No description provided for @narrAddLinesHint.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+Enter adds it too.'**
  String get narrAddLinesHint;

  /// No description provided for @narrPieces.
  ///
  /// In en, this message translates to:
  /// **'Clips: {n}'**
  String narrPieces(String n);

  /// No description provided for @narrEmpty.
  ///
  /// In en, this message translates to:
  /// **'No lines yet. Add text above: every piece becomes one clip with takes of its own.'**
  String get narrEmpty;

  /// No description provided for @narrLineN.
  ///
  /// In en, this message translates to:
  /// **'Line {n}'**
  String narrLineN(String n);

  /// No description provided for @narrGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get narrGenerate;

  /// No description provided for @narrGenerateHint.
  ///
  /// In en, this message translates to:
  /// **'Speak this line with the settings above.'**
  String get narrGenerateHint;

  /// No description provided for @narrNewTake.
  ///
  /// In en, this message translates to:
  /// **'New take'**
  String get narrNewTake;

  /// No description provided for @narrNewTakeHint.
  ///
  /// In en, this message translates to:
  /// **'Speaks the line again; the earlier takes stay.'**
  String get narrNewTakeHint;

  /// No description provided for @narrPlay.
  ///
  /// In en, this message translates to:
  /// **'Play the take'**
  String get narrPlay;

  /// No description provided for @narrStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get narrStop;

  /// No description provided for @narrPlace.
  ///
  /// In en, this message translates to:
  /// **'Place on the playlist'**
  String get narrPlace;

  /// No description provided for @narrPlaceHint.
  ///
  /// In en, this message translates to:
  /// **'Puts the chosen take on the Narrator track, at the playhead or on the next free marker.'**
  String get narrPlaceHint;

  /// No description provided for @narrShowPlaced.
  ///
  /// In en, this message translates to:
  /// **'Show on the playlist'**
  String get narrShowPlaced;

  /// No description provided for @narrPlacedHint.
  ///
  /// In en, this message translates to:
  /// **'It is on the playlist: another take takes its place there. Click to show it.'**
  String get narrPlacedHint;

  /// No description provided for @narrTakeN.
  ///
  /// In en, this message translates to:
  /// **'Take {n}'**
  String narrTakeN(String n);

  /// No description provided for @narrSecs.
  ///
  /// In en, this message translates to:
  /// **'{n} s'**
  String narrSecs(String n);

  /// No description provided for @narrSeedN.
  ///
  /// In en, this message translates to:
  /// **'seed {n}'**
  String narrSeedN(String n);

  /// No description provided for @narrOutdated.
  ///
  /// In en, this message translates to:
  /// **'The text changed after this take.'**
  String get narrOutdated;

  /// No description provided for @narrTooLong.
  ///
  /// In en, this message translates to:
  /// **'Longer than {n} characters: {service} refuses it. Split it.'**
  String narrTooLong(String service, String n);

  /// No description provided for @narrLineMenu.
  ///
  /// In en, this message translates to:
  /// **'Line options'**
  String get narrLineMenu;

  /// No description provided for @narrMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get narrMoveUp;

  /// No description provided for @narrMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get narrMoveDown;

  /// No description provided for @narrDeleteLine.
  ///
  /// In en, this message translates to:
  /// **'Delete the line'**
  String get narrDeleteLine;

  /// No description provided for @narrUseSeed.
  ///
  /// In en, this message translates to:
  /// **'Use this take\'s seed'**
  String get narrUseSeed;

  /// No description provided for @narrDeleteTakeN.
  ///
  /// In en, this message translates to:
  /// **'Delete take {n}'**
  String narrDeleteTakeN(String n);

  /// No description provided for @narrQueued.
  ///
  /// In en, this message translates to:
  /// **'Waiting in line'**
  String get narrQueued;

  /// No description provided for @narrConnecting.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get narrConnecting;

  /// No description provided for @narrGenerating.
  ///
  /// In en, this message translates to:
  /// **'Speaking…'**
  String get narrGenerating;

  /// No description provided for @narrReceiving.
  ///
  /// In en, this message translates to:
  /// **'Receiving…'**
  String get narrReceiving;

  /// No description provided for @narrBusyRetry.
  ///
  /// In en, this message translates to:
  /// **'{service} is busy; attempt {n} in {secs} s'**
  String narrBusyRetry(String service, String n, String secs);

  /// No description provided for @narrRemaining.
  ///
  /// In en, this message translates to:
  /// **'about {secs} s left'**
  String narrRemaining(String secs);

  /// No description provided for @narrRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get narrRetry;

  /// No description provided for @narrDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get narrDismiss;

  /// No description provided for @narrErrOffline.
  ///
  /// In en, this message translates to:
  /// **'{service} does not answer.'**
  String narrErrOffline(String service);

  /// No description provided for @narrErrUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'{service} refuses the API key. Check it in the settings.'**
  String narrErrUnauthorized(String service);

  /// No description provided for @narrErrRejected.
  ///
  /// In en, this message translates to:
  /// **'{service} refused this line: {error}'**
  String narrErrRejected(String service, String error);

  /// No description provided for @narrErrBusy.
  ///
  /// In en, this message translates to:
  /// **'{service} stayed busy for too long.'**
  String narrErrBusy(String service);

  /// No description provided for @narrErrTimeout.
  ///
  /// In en, this message translates to:
  /// **'{service} did not finish in time.'**
  String narrErrTimeout(String service);

  /// No description provided for @narrErrBadAudio.
  ///
  /// In en, this message translates to:
  /// **'{service} sent something that is not a WAV file ({error}).'**
  String narrErrBadAudio(String service, String error);

  /// No description provided for @narrErrServer.
  ///
  /// In en, this message translates to:
  /// **'{service} reported an error: {error}'**
  String narrErrServer(String service, String error);

  /// No description provided for @narrErrSave.
  ///
  /// In en, this message translates to:
  /// **'The take could not be saved: {error}'**
  String narrErrSave(String error);

  /// No description provided for @narrGenerateAll.
  ///
  /// In en, this message translates to:
  /// **'Generate all ({n})'**
  String narrGenerateAll(String n);

  /// No description provided for @narrGenerateAllHint.
  ///
  /// In en, this message translates to:
  /// **'Speaks every line that has no take yet or whose text changed since.'**
  String get narrGenerateAllHint;

  /// No description provided for @narrPlaceAll.
  ///
  /// In en, this message translates to:
  /// **'Place all ({n})'**
  String narrPlaceAll(String n);

  /// No description provided for @narrPlaceAllHint.
  ///
  /// In en, this message translates to:
  /// **'Puts every finished line that is not on the playlist yet on the Narrator track.'**
  String get narrPlaceAllHint;

  /// No description provided for @narrCancelAll.
  ///
  /// In en, this message translates to:
  /// **'Cancel all ({n})'**
  String narrCancelAll(String n);

  /// No description provided for @narrAtPlayhead.
  ///
  /// In en, this message translates to:
  /// **'At the playhead'**
  String get narrAtPlayhead;

  /// No description provided for @narrAtMarkers.
  ///
  /// In en, this message translates to:
  /// **'On markers'**
  String get narrAtMarkers;

  /// No description provided for @narrPlacementHint.
  ///
  /// In en, this message translates to:
  /// **'Where lines go: one after another from the playhead, or one per marker.'**
  String get narrPlacementHint;

  /// No description provided for @narrGap.
  ///
  /// In en, this message translates to:
  /// **'Gap'**
  String get narrGap;

  /// No description provided for @narrGapHint.
  ///
  /// In en, this message translates to:
  /// **'Silence between lines placed one after another.'**
  String get narrGapHint;

  /// No description provided for @narrMore.
  ///
  /// In en, this message translates to:
  /// **'More narration commands'**
  String get narrMore;

  /// No description provided for @narrNewTakesAll.
  ///
  /// In en, this message translates to:
  /// **'New take for every line'**
  String get narrNewTakesAll;

  /// No description provided for @narrClearScript.
  ///
  /// In en, this message translates to:
  /// **'Delete all lines'**
  String get narrClearScript;

  /// No description provided for @narrOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Narration settings…'**
  String get narrOpenSettings;

  /// No description provided for @narrPlaced.
  ///
  /// In en, this message translates to:
  /// **'Placed {n} from {position}'**
  String narrPlaced(String n, String position);

  /// No description provided for @narrNoInsert.
  ///
  /// In en, this message translates to:
  /// **'Every mixer insert is in use: there is none free for the narrator or the music bus.'**
  String get narrNoInsert;

  /// No description provided for @narrTakeMissing.
  ///
  /// In en, this message translates to:
  /// **'The file of this take cannot be played.'**
  String get narrTakeMissing;

  /// No description provided for @narrDuck.
  ///
  /// In en, this message translates to:
  /// **'Duck the music'**
  String get narrDuck;

  /// No description provided for @narrDuckHint.
  ///
  /// In en, this message translates to:
  /// **'While the narrator speaks the music goes down by this amount, and comes back after.'**
  String get narrDuckHint;

  /// No description provided for @narrDuckAmount.
  ///
  /// In en, this message translates to:
  /// **'Ducking amount'**
  String get narrDuckAmount;

  /// No description provided for @narrDuckBypass.
  ///
  /// In en, this message translates to:
  /// **'Sources that play straight into the master are not ducked: {n}'**
  String narrDuckBypass(String n);

  /// No description provided for @narrDuckFix.
  ///
  /// In en, this message translates to:
  /// **'Send them through the music bus'**
  String get narrDuckFix;

  /// No description provided for @narrShowMixer.
  ///
  /// In en, this message translates to:
  /// **'Show the narrator in the mixer'**
  String get narrShowMixer;

  /// No description provided for @narrTrackHint.
  ///
  /// In en, this message translates to:
  /// **'Narrator track: spoken lines are placed here.'**
  String get narrTrackHint;

  /// No description provided for @narrStartTitle.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio is not running'**
  String get narrStartTitle;

  /// No description provided for @narrStartMessage.
  ///
  /// In en, this message translates to:
  /// **'Start it now? The lines are made as soon as it is ready. It loads its models first, which can take a few minutes.'**
  String get narrStartMessage;

  /// No description provided for @narrStartGo.
  ///
  /// In en, this message translates to:
  /// **'Start and generate'**
  String get narrStartGo;

  /// No description provided for @menuAll.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menuAll;

  /// No description provided for @keysTitle.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get keysTitle;

  /// No description provided for @keysGroupView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get keysGroupView;

  /// No description provided for @keysGroupTransport.
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get keysGroupTransport;

  /// No description provided for @keysGroupEditors.
  ///
  /// In en, this message translates to:
  /// **'In the editors'**
  String get keysGroupEditors;

  /// No description provided for @cmdNewProject.
  ///
  /// In en, this message translates to:
  /// **'New project'**
  String get cmdNewProject;

  /// No description provided for @cmdOpenProject.
  ///
  /// In en, this message translates to:
  /// **'Open a project'**
  String get cmdOpenProject;

  /// No description provided for @cmdSaveProject.
  ///
  /// In en, this message translates to:
  /// **'Save the project'**
  String get cmdSaveProject;

  /// No description provided for @cmdSaveProjectAs.
  ///
  /// In en, this message translates to:
  /// **'Save the project as'**
  String get cmdSaveProjectAs;

  /// No description provided for @cmdExportAudio.
  ///
  /// In en, this message translates to:
  /// **'Export audio'**
  String get cmdExportAudio;

  /// No description provided for @cmdImportMidi.
  ///
  /// In en, this message translates to:
  /// **'Import MIDI'**
  String get cmdImportMidi;

  /// No description provided for @cmdExportMidi.
  ///
  /// In en, this message translates to:
  /// **'Export MIDI'**
  String get cmdExportMidi;

  /// No description provided for @cmdHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get cmdHistory;

  /// No description provided for @cmdMaximizePanel.
  ///
  /// In en, this message translates to:
  /// **'Maximize or restore the panel'**
  String get cmdMaximizePanel;

  /// No description provided for @cmdNextPanel.
  ///
  /// In en, this message translates to:
  /// **'Next panel'**
  String get cmdNextPanel;

  /// No description provided for @cmdPreviousPanel.
  ///
  /// In en, this message translates to:
  /// **'Previous panel'**
  String get cmdPreviousPanel;

  /// No description provided for @cmdInterfaceLarger.
  ///
  /// In en, this message translates to:
  /// **'Larger interface'**
  String get cmdInterfaceLarger;

  /// No description provided for @cmdInterfaceSmaller.
  ///
  /// In en, this message translates to:
  /// **'Smaller interface'**
  String get cmdInterfaceSmaller;

  /// No description provided for @cmdInterfaceNormal.
  ///
  /// In en, this message translates to:
  /// **'Interface at 100%'**
  String get cmdInterfaceNormal;

  /// No description provided for @cmdSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get cmdSettings;

  /// No description provided for @cmdQuickGuide.
  ///
  /// In en, this message translates to:
  /// **'Quick guide'**
  String get cmdQuickGuide;

  /// No description provided for @cmdPlayStop.
  ///
  /// In en, this message translates to:
  /// **'Play, or stop and rewind'**
  String get cmdPlayStop;

  /// No description provided for @cmdPlayPause.
  ///
  /// In en, this message translates to:
  /// **'Play or pause'**
  String get cmdPlayPause;

  /// No description provided for @cmdRecord.
  ///
  /// In en, this message translates to:
  /// **'Arm recording'**
  String get cmdRecord;

  /// No description provided for @cmdSongMode.
  ///
  /// In en, this message translates to:
  /// **'Pattern or song mode'**
  String get cmdSongMode;

  /// No description provided for @cmdTapTempo.
  ///
  /// In en, this message translates to:
  /// **'Tap tempo'**
  String get cmdTapTempo;

  /// No description provided for @cmdTypingKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Play notes with the typing keys'**
  String get cmdTypingKeyboard;

  /// No description provided for @cmdCut.
  ///
  /// In en, this message translates to:
  /// **'Cut'**
  String get cmdCut;

  /// No description provided for @cmdCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get cmdCopy;

  /// No description provided for @cmdPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get cmdPaste;

  /// No description provided for @cmdDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get cmdDuplicate;

  /// No description provided for @cmdDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get cmdDelete;

  /// No description provided for @cmdSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get cmdSelectAll;

  /// No description provided for @cmdSelectNext.
  ///
  /// In en, this message translates to:
  /// **'Select the next one'**
  String get cmdSelectNext;

  /// No description provided for @cmdSelectPrevious.
  ///
  /// In en, this message translates to:
  /// **'Select the previous one'**
  String get cmdSelectPrevious;

  /// No description provided for @cmdToolDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw tool'**
  String get cmdToolDraw;

  /// No description provided for @cmdToolPaint.
  ///
  /// In en, this message translates to:
  /// **'Paint tool'**
  String get cmdToolPaint;

  /// No description provided for @cmdToolSelect.
  ///
  /// In en, this message translates to:
  /// **'Select tool'**
  String get cmdToolSelect;

  /// No description provided for @cmdToolErase.
  ///
  /// In en, this message translates to:
  /// **'Erase tool'**
  String get cmdToolErase;

  /// No description provided for @cmdToolSlice.
  ///
  /// In en, this message translates to:
  /// **'Slice tool'**
  String get cmdToolSlice;

  /// No description provided for @cmdZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get cmdZoomIn;

  /// No description provided for @cmdZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get cmdZoomOut;

  /// No description provided for @cmdZoomFit.
  ///
  /// In en, this message translates to:
  /// **'Show everything'**
  String get cmdZoomFit;

  /// No description provided for @cmdSplitClips.
  ///
  /// In en, this message translates to:
  /// **'Split at the play position'**
  String get cmdSplitClips;

  /// No description provided for @cmdMuteClips.
  ///
  /// In en, this message translates to:
  /// **'Mute or unmute the clips'**
  String get cmdMuteClips;

  /// No description provided for @cmdAddMarker.
  ///
  /// In en, this message translates to:
  /// **'Add a marker at the play position'**
  String get cmdAddMarker;

  /// No description provided for @cmdMuteChannel.
  ///
  /// In en, this message translates to:
  /// **'Mute the channel'**
  String get cmdMuteChannel;

  /// No description provided for @cmdSoloChannel.
  ///
  /// In en, this message translates to:
  /// **'Solo the channel'**
  String get cmdSoloChannel;

  /// No description provided for @cmdChannelUp.
  ///
  /// In en, this message translates to:
  /// **'Move the channel up'**
  String get cmdChannelUp;

  /// No description provided for @cmdChannelDown.
  ///
  /// In en, this message translates to:
  /// **'Move the channel down'**
  String get cmdChannelDown;

  /// No description provided for @cmdChannelSettings.
  ///
  /// In en, this message translates to:
  /// **'Channel settings'**
  String get cmdChannelSettings;

  /// No description provided for @menuKeys.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts…'**
  String get menuKeys;

  /// No description provided for @settingsKeys.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get settingsKeys;

  /// No description provided for @settingsKeysHint.
  ///
  /// In en, this message translates to:
  /// **'Every command can have keys of your own.'**
  String get settingsKeysHint;

  /// No description provided for @settingsKeysOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the list'**
  String get settingsKeysOpen;

  /// No description provided for @keysTabKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Keyboard'**
  String get keysTabKeyboard;

  /// No description provided for @keysTabMouse.
  ///
  /// In en, this message translates to:
  /// **'Mouse and fixed keys'**
  String get keysTabMouse;

  /// No description provided for @keysSearch.
  ///
  /// In en, this message translates to:
  /// **'Find a command or a key'**
  String get keysSearch;

  /// No description provided for @keysNoMatch.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches.'**
  String get keysNoMatch;

  /// No description provided for @keysNone.
  ///
  /// In en, this message translates to:
  /// **'no key'**
  String get keysNone;

  /// No description provided for @keysAddTo.
  ///
  /// In en, this message translates to:
  /// **'Add a key to “{command}”'**
  String keysAddTo(String command);

  /// No description provided for @keysRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {key}'**
  String keysRemove(String key);

  /// No description provided for @keysPress.
  ///
  /// In en, this message translates to:
  /// **'Press the keys… (Esc cancels)'**
  String get keysPress;

  /// No description provided for @keysTaken.
  ///
  /// In en, this message translates to:
  /// **'{key} belongs to “{command}”. Press it once more to use it here.'**
  String keysTaken(String key, String command);

  /// No description provided for @keysUseHere.
  ///
  /// In en, this message translates to:
  /// **'Use it here'**
  String get keysUseHere;

  /// No description provided for @keysRefused.
  ///
  /// In en, this message translates to:
  /// **'{key} cannot be given to a command: the system or the program itself needs it.'**
  String keysRefused(String key);

  /// No description provided for @keysNeedsModifier.
  ///
  /// In en, this message translates to:
  /// **'{key} alone plays notes while the typing keys are on. Add Ctrl or Alt to be safe.'**
  String keysNeedsModifier(String key);

  /// No description provided for @keysReset.
  ///
  /// In en, this message translates to:
  /// **'Back to the original keys'**
  String get keysReset;

  /// No description provided for @keysResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all'**
  String get keysResetAll;

  /// No description provided for @keysResetAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'Every command goes back to its original keys.'**
  String get keysResetAllConfirm;

  /// No description provided for @keysChanged.
  ///
  /// In en, this message translates to:
  /// **'changed'**
  String get keysChanged;

  /// No description provided for @histCutNotes.
  ///
  /// In en, this message translates to:
  /// **'Cut notes'**
  String get histCutNotes;

  /// No description provided for @histPasteNotes.
  ///
  /// In en, this message translates to:
  /// **'Paste notes'**
  String get histPasteNotes;

  /// No description provided for @histCutClips.
  ///
  /// In en, this message translates to:
  /// **'Cut clips'**
  String get histCutClips;

  /// No description provided for @histPasteClips.
  ///
  /// In en, this message translates to:
  /// **'Paste clips'**
  String get histPasteClips;

  /// No description provided for @copiedNotes.
  ///
  /// In en, this message translates to:
  /// **'Copied: {count} notes.'**
  String copiedNotes(String count);

  /// No description provided for @copiedClips.
  ///
  /// In en, this message translates to:
  /// **'Copied: {count} clips.'**
  String copiedClips(String count);

  /// No description provided for @pasteNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing has been copied yet.'**
  String get pasteNothing;

  /// No description provided for @pasteNeedsNotes.
  ///
  /// In en, this message translates to:
  /// **'The clipboard holds playlist clips. Copy notes to paste them here.'**
  String get pasteNeedsNotes;

  /// No description provided for @pasteNeedsClips.
  ///
  /// In en, this message translates to:
  /// **'The clipboard holds notes. Copy clips to paste them here.'**
  String get pasteNeedsClips;

  /// No description provided for @pasteOtherProject.
  ///
  /// In en, this message translates to:
  /// **'These clips were copied in another project, so they cannot be pasted here.'**
  String get pasteOtherProject;

  /// No description provided for @pasteNoRoom.
  ///
  /// In en, this message translates to:
  /// **'There is no room left in this pattern.'**
  String get pasteNoRoom;

  /// No description provided for @splitNothing.
  ///
  /// In en, this message translates to:
  /// **'No clip lies under the play position.'**
  String get splitNothing;

  /// No description provided for @mouseGroupControls.
  ///
  /// In en, this message translates to:
  /// **'Knobs, faders and buttons'**
  String get mouseGroupControls;

  /// No description provided for @mouseGroupEverywhere.
  ///
  /// In en, this message translates to:
  /// **'In every time editor'**
  String get mouseGroupEverywhere;

  /// No description provided for @mouseGroupKeys.
  ///
  /// In en, this message translates to:
  /// **'Fixed keys'**
  String get mouseGroupKeys;

  /// No description provided for @gestureDrag.
  ///
  /// In en, this message translates to:
  /// **'Drag'**
  String get gestureDrag;

  /// No description provided for @gestureDragUpDown.
  ///
  /// In en, this message translates to:
  /// **'Drag up or down'**
  String get gestureDragUpDown;

  /// No description provided for @gestureDragEdge.
  ///
  /// In en, this message translates to:
  /// **'Drag the right edge'**
  String get gestureDragEdge;

  /// No description provided for @gestureDragEdges.
  ///
  /// In en, this message translates to:
  /// **'Drag an edge'**
  String get gestureDragEdges;

  /// No description provided for @gestureWheel.
  ///
  /// In en, this message translates to:
  /// **'Wheel'**
  String get gestureWheel;

  /// No description provided for @gestureClick.
  ///
  /// In en, this message translates to:
  /// **'Click'**
  String get gestureClick;

  /// No description provided for @gestureDoubleClick.
  ///
  /// In en, this message translates to:
  /// **'Double-click'**
  String get gestureDoubleClick;

  /// No description provided for @gestureRightClick.
  ///
  /// In en, this message translates to:
  /// **'Right-click'**
  String get gestureRightClick;

  /// No description provided for @gestureRightDrag.
  ///
  /// In en, this message translates to:
  /// **'Right-drag'**
  String get gestureRightDrag;

  /// No description provided for @gestureMiddleDrag.
  ///
  /// In en, this message translates to:
  /// **'Middle-button drag'**
  String get gestureMiddleDrag;

  /// No description provided for @gestureWith.
  ///
  /// In en, this message translates to:
  /// **'{key} + {gesture}'**
  String gestureWith(String key, String gesture);

  /// No description provided for @gestureRuler.
  ///
  /// In en, this message translates to:
  /// **'Click the ruler'**
  String get gestureRuler;

  /// No description provided for @gestureRulerDrag.
  ///
  /// In en, this message translates to:
  /// **'Drag on the ruler'**
  String get gestureRulerDrag;

  /// No description provided for @gestureLed.
  ///
  /// In en, this message translates to:
  /// **'Click the light'**
  String get gestureLed;

  /// No description provided for @gestureLedRight.
  ///
  /// In en, this message translates to:
  /// **'Right-click the light'**
  String get gestureLedRight;

  /// No description provided for @gestureName.
  ///
  /// In en, this message translates to:
  /// **'Click the name'**
  String get gestureName;

  /// No description provided for @gestureNameDouble.
  ///
  /// In en, this message translates to:
  /// **'Double-click the name'**
  String get gestureNameDouble;

  /// No description provided for @gestureArrows.
  ///
  /// In en, this message translates to:
  /// **'Arrow keys'**
  String get gestureArrows;

  /// No description provided for @mouseChange.
  ///
  /// In en, this message translates to:
  /// **'Change the value'**
  String get mouseChange;

  /// No description provided for @mouseFine.
  ///
  /// In en, this message translates to:
  /// **'Change it in fine steps'**
  String get mouseFine;

  /// No description provided for @mouseDefault.
  ///
  /// In en, this message translates to:
  /// **'Back to the default'**
  String get mouseDefault;

  /// No description provided for @mouseAutomate.
  ///
  /// In en, this message translates to:
  /// **'Automate it or link a MIDI controller'**
  String get mouseAutomate;

  /// No description provided for @mouseScroll.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get mouseScroll;

  /// No description provided for @mouseScrollSideways.
  ///
  /// In en, this message translates to:
  /// **'Scroll sideways'**
  String get mouseScrollSideways;

  /// No description provided for @mouseZoomTime.
  ///
  /// In en, this message translates to:
  /// **'Zoom in and out in time'**
  String get mouseZoomTime;

  /// No description provided for @mouseZoomRows.
  ///
  /// In en, this message translates to:
  /// **'Change the height of the rows'**
  String get mouseZoomRows;

  /// No description provided for @mousePan.
  ///
  /// In en, this message translates to:
  /// **'Move the view'**
  String get mousePan;

  /// No description provided for @mouseLocate.
  ///
  /// In en, this message translates to:
  /// **'Set the play position'**
  String get mouseLocate;

  /// No description provided for @mouseLoopRange.
  ///
  /// In en, this message translates to:
  /// **'Set the loop range'**
  String get mouseLoopRange;

  /// No description provided for @mouseAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note; drag on to place it'**
  String get mouseAddNote;

  /// No description provided for @mouseLength.
  ///
  /// In en, this message translates to:
  /// **'Change the length'**
  String get mouseLength;

  /// No description provided for @mouseDeleteNotes.
  ///
  /// In en, this message translates to:
  /// **'Delete notes'**
  String get mouseDeleteNotes;

  /// No description provided for @mouseSelectRegion.
  ///
  /// In en, this message translates to:
  /// **'Select a region'**
  String get mouseSelectRegion;

  /// No description provided for @mouseAddToSelection.
  ///
  /// In en, this message translates to:
  /// **'Add to the selection'**
  String get mouseAddToSelection;

  /// No description provided for @mousePlaceClip.
  ///
  /// In en, this message translates to:
  /// **'Place the pattern or sound chosen in the toolbar'**
  String get mousePlaceClip;

  /// No description provided for @mouseCopyClip.
  ///
  /// In en, this message translates to:
  /// **'Drag out a copy'**
  String get mouseCopyClip;

  /// No description provided for @mouseStretch.
  ///
  /// In en, this message translates to:
  /// **'Stretch the audio'**
  String get mouseStretch;

  /// No description provided for @mouseOpenClip.
  ///
  /// In en, this message translates to:
  /// **'Open what the clip holds'**
  String get mouseOpenClip;

  /// No description provided for @mouseMenu.
  ///
  /// In en, this message translates to:
  /// **'Open its menu'**
  String get mouseMenu;

  /// No description provided for @mouseSteps.
  ///
  /// In en, this message translates to:
  /// **'Turn a step on or off; drag paints'**
  String get mouseSteps;

  /// No description provided for @mouseStepsErase.
  ///
  /// In en, this message translates to:
  /// **'Erase steps'**
  String get mouseStepsErase;

  /// No description provided for @mouseMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get mouseMute;

  /// No description provided for @mouseSolo.
  ///
  /// In en, this message translates to:
  /// **'Solo'**
  String get mouseSolo;

  /// No description provided for @mousePlayChannel.
  ///
  /// In en, this message translates to:
  /// **'Select the channel and hear it'**
  String get mousePlayChannel;

  /// No description provided for @mouseOpenInstrument.
  ///
  /// In en, this message translates to:
  /// **'Open the instrument'**
  String get mouseOpenInstrument;

  /// No description provided for @keyMoveSelection.
  ///
  /// In en, this message translates to:
  /// **'Move the selected notes or clips; up and down change the key or the track'**
  String get keyMoveSelection;

  /// No description provided for @keyOctave.
  ///
  /// In en, this message translates to:
  /// **'Move the selected notes by an octave'**
  String get keyOctave;

  /// No description provided for @keyEscape.
  ///
  /// In en, this message translates to:
  /// **'Drop the selection, cancel, close a window'**
  String get keyEscape;

  /// No description provided for @keyTab.
  ///
  /// In en, this message translates to:
  /// **'Next or previous control'**
  String get keyTab;

  /// No description provided for @keyEnter.
  ///
  /// In en, this message translates to:
  /// **'Press the control that has the keyboard'**
  String get keyEnter;

  /// No description provided for @keyPiano.
  ///
  /// In en, this message translates to:
  /// **'Play notes while the typing keys are on; [ and ] change the octave'**
  String get keyPiano;

  /// No description provided for @selectChannelFirst.
  ///
  /// In en, this message translates to:
  /// **'Select a channel first.'**
  String get selectChannelFirst;

  /// No description provided for @typingKeysOn.
  ///
  /// In en, this message translates to:
  /// **'The typing keys play notes now.'**
  String get typingKeysOn;

  /// No description provided for @typingKeysOnKey.
  ///
  /// In en, this message translates to:
  /// **'The typing keys play notes now. {key} turns that off.'**
  String typingKeysOnKey(String key);

  /// No description provided for @typingKeysOff.
  ///
  /// In en, this message translates to:
  /// **'The typing keys no longer play notes.'**
  String get typingKeysOff;

  /// No description provided for @menuGuide.
  ///
  /// In en, this message translates to:
  /// **'Quick guide'**
  String get menuGuide;

  /// No description provided for @guideIntro.
  ///
  /// In en, this message translates to:
  /// **'From silence to a finished track. Every step shows where things are.'**
  String get guideIntro;

  /// No description provided for @guideShow.
  ///
  /// In en, this message translates to:
  /// **'Show me'**
  String get guideShow;

  /// No description provided for @guideStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get guideStart;

  /// No description provided for @guideBeat.
  ///
  /// In en, this message translates to:
  /// **'Make a beat'**
  String get guideBeat;

  /// No description provided for @guideBeatText.
  ///
  /// In en, this message translates to:
  /// **'Every row in the Channel Rack is a sound. Click its steps to turn them on, then press {key} to play and to stop.'**
  String guideBeatText(String key);

  /// No description provided for @guideSounds.
  ///
  /// In en, this message translates to:
  /// **'Add sounds'**
  String get guideSounds;

  /// No description provided for @guideSoundsText.
  ///
  /// In en, this message translates to:
  /// **'“Channel” in the Channel Rack adds two synths, a drum machine or a built-in sound. Your own files are in the Browser: click one to hear it, then drag it into the Channel Rack or the Playlist.'**
  String get guideSoundsText;

  /// No description provided for @guideMelody.
  ///
  /// In en, this message translates to:
  /// **'Write a melody'**
  String get guideMelody;

  /// No description provided for @guideMelodyText.
  ///
  /// In en, this message translates to:
  /// **'Select a channel and open the Piano Roll. A click adds a note, its right edge sets the length, a right-click deletes it.'**
  String get guideMelodyText;

  /// No description provided for @guideSong.
  ///
  /// In en, this message translates to:
  /// **'Arrange the song'**
  String get guideSong;

  /// No description provided for @guideSongText.
  ///
  /// In en, this message translates to:
  /// **'Place your patterns on the tracks of the Playlist. The first one switches playback from PAT to SONG; PAT plays a single pattern again.'**
  String get guideSongText;

  /// No description provided for @guideMix.
  ///
  /// In en, this message translates to:
  /// **'Mix it'**
  String get guideMix;

  /// No description provided for @guideMixText.
  ///
  /// In en, this message translates to:
  /// **'Give each channel an insert number in the Channel Rack (drag the small display). In the Mixer that insert gets its level, its pan and up to ten effects.'**
  String get guideMixText;

  /// No description provided for @guideMove.
  ///
  /// In en, this message translates to:
  /// **'Make it move, record yourself'**
  String get guideMove;

  /// No description provided for @guideMoveText.
  ///
  /// In en, this message translates to:
  /// **'Right-click any knob to automate it. Arm the red button and play: notes, knob moves and the microphone are recorded.'**
  String get guideMoveText;

  /// No description provided for @guideNarration.
  ///
  /// In en, this message translates to:
  /// **'Let a voice speak'**
  String get guideNarration;

  /// No description provided for @guideNarrationText.
  ///
  /// In en, this message translates to:
  /// **'Write the text in the Narration panel, choose a voice and generate. The takes go to the Narrator track, and the music steps back by itself.'**
  String get guideNarrationText;

  /// No description provided for @guideSave.
  ///
  /// In en, this message translates to:
  /// **'Save and export'**
  String get guideSave;

  /// No description provided for @guideSaveText.
  ///
  /// In en, this message translates to:
  /// **'{key} keeps everything in one file, sounds included. “Export audio” in the File menu makes WAV, FLAC or MP3 of it.'**
  String guideSaveText(String key);

  /// No description provided for @guideHelp.
  ///
  /// In en, this message translates to:
  /// **'The bar at the bottom explains whatever the pointer is on.'**
  String get guideHelp;

  /// No description provided for @zoomFitHint.
  ///
  /// In en, this message translates to:
  /// **'Show everything'**
  String get zoomFitHint;

  /// No description provided for @plPasteHere.
  ///
  /// In en, this message translates to:
  /// **'Paste here'**
  String get plPasteHere;

  /// No description provided for @chCopyNotes.
  ///
  /// In en, this message translates to:
  /// **'Copy notes'**
  String get chCopyNotes;

  /// No description provided for @windowClose.
  ///
  /// In en, this message translates to:
  /// **'Close window'**
  String get windowClose;

  /// No description provided for @windowCloseHint.
  ///
  /// In en, this message translates to:
  /// **'Close the window (Esc).'**
  String get windowCloseHint;

  /// No description provided for @chPianoRollHint.
  ///
  /// In en, this message translates to:
  /// **'Open the notes of this channel in the piano roll.'**
  String get chPianoRollHint;

  /// No description provided for @cmdSearchSounds.
  ///
  /// In en, this message translates to:
  /// **'Search the sounds'**
  String get cmdSearchSounds;

  /// No description provided for @cmdRenameChannel.
  ///
  /// In en, this message translates to:
  /// **'Rename the channel'**
  String get cmdRenameChannel;

  /// No description provided for @cmdMuteInsert.
  ///
  /// In en, this message translates to:
  /// **'Mute the insert'**
  String get cmdMuteInsert;

  /// No description provided for @cmdSoloInsert.
  ///
  /// In en, this message translates to:
  /// **'Solo the insert'**
  String get cmdSoloInsert;

  /// No description provided for @cmdRenameInsert.
  ///
  /// In en, this message translates to:
  /// **'Rename the insert'**
  String get cmdRenameInsert;

  /// No description provided for @keyRackChannel.
  ///
  /// In en, this message translates to:
  /// **'Select the channel above or below (with Shift as well)'**
  String get keyRackChannel;

  /// No description provided for @keyRackStep.
  ///
  /// In en, this message translates to:
  /// **'Go to a step of the selected channels'**
  String get keyRackStep;

  /// No description provided for @keyRackToggle.
  ///
  /// In en, this message translates to:
  /// **'Turn that step on or off'**
  String get keyRackToggle;

  /// No description provided for @gestureRoute.
  ///
  /// In en, this message translates to:
  /// **'Click the route button of another insert'**
  String get gestureRoute;

  /// No description provided for @gestureRouteRight.
  ///
  /// In en, this message translates to:
  /// **'Right-click it'**
  String get gestureRouteRight;

  /// No description provided for @mouseSelectStrip.
  ///
  /// In en, this message translates to:
  /// **'Select the insert'**
  String get mouseSelectStrip;

  /// No description provided for @mouseRename.
  ///
  /// In en, this message translates to:
  /// **'Rename it'**
  String get mouseRename;

  /// No description provided for @mouseRoute.
  ///
  /// In en, this message translates to:
  /// **'Send the selected insert there'**
  String get mouseRoute;

  /// No description provided for @mouseSidechain.
  ///
  /// In en, this message translates to:
  /// **'Sidechain, or only this route'**
  String get mouseSidechain;

  /// No description provided for @keyStrip.
  ///
  /// In en, this message translates to:
  /// **'Select the insert beside it'**
  String get keyStrip;

  /// No description provided for @keyStripVolume.
  ///
  /// In en, this message translates to:
  /// **'Move its fader (with Shift in fine steps)'**
  String get keyStripVolume;

  /// No description provided for @mouseBrowserPlay.
  ///
  /// In en, this message translates to:
  /// **'Play the sound; open or close a folder'**
  String get mouseBrowserPlay;

  /// No description provided for @mouseBrowserDrag.
  ///
  /// In en, this message translates to:
  /// **'Put the sound into the Channel Rack or the Playlist'**
  String get mouseBrowserDrag;

  /// No description provided for @mouseBrowserUse.
  ///
  /// In en, this message translates to:
  /// **'Add the sound to the Channel Rack; open a project'**
  String get mouseBrowserUse;

  /// No description provided for @keyBrowserPlay.
  ///
  /// In en, this message translates to:
  /// **'Play or stop the sound'**
  String get keyBrowserPlay;

  /// No description provided for @keyBrowserTree.
  ///
  /// In en, this message translates to:
  /// **'Go through the list; left and right close and open folders'**
  String get keyBrowserTree;

  /// No description provided for @paramPulseWidthShort.
  ///
  /// In en, this message translates to:
  /// **'Pulse w.'**
  String get paramPulseWidthShort;

  /// No description provided for @paramResonanceShort.
  ///
  /// In en, this message translates to:
  /// **'Reso'**
  String get paramResonanceShort;

  /// No description provided for @typeValue.
  ///
  /// In en, this message translates to:
  /// **'Type a value…'**
  String get typeValue;

  /// No description provided for @typeValueBad.
  ///
  /// In en, this message translates to:
  /// **'That is not a number this control understands.'**
  String get typeValueBad;

  /// No description provided for @spokenAudible.
  ///
  /// In en, this message translates to:
  /// **'Audible'**
  String get spokenAudible;

  /// No description provided for @spokenAudibleSolo.
  ///
  /// In en, this message translates to:
  /// **'Audible, solo'**
  String get spokenAudibleSolo;

  /// No description provided for @transportPosition.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get transportPosition;

  /// No description provided for @transportBeatsPerBar.
  ///
  /// In en, this message translates to:
  /// **'Beats per bar'**
  String get transportBeatsPerBar;

  /// No description provided for @transportBeatUnit.
  ///
  /// In en, this message translates to:
  /// **'Beat unit'**
  String get transportBeatUnit;

  /// No description provided for @mixSlotName.
  ///
  /// In en, this message translates to:
  /// **'Effect slot {n}'**
  String mixSlotName(String n);

  /// No description provided for @spokenChannels.
  ///
  /// In en, this message translates to:
  /// **'Channels'**
  String get spokenChannels;

  /// No description provided for @spokenStrips.
  ///
  /// In en, this message translates to:
  /// **'Mixer strips'**
  String get spokenStrips;

  /// No description provided for @spokenTransport.
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get spokenTransport;

  /// No description provided for @spokenStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get spokenStatus;

  /// No description provided for @spokenMuted.
  ///
  /// In en, this message translates to:
  /// **'{name}, muted'**
  String spokenMuted(String name);

  /// No description provided for @spokenMissing.
  ///
  /// In en, this message translates to:
  /// **'{name}, file not found'**
  String spokenMissing(String name);

  /// No description provided for @spokenNotes.
  ///
  /// In en, this message translates to:
  /// **'{n} notes'**
  String spokenNotes(String n);

  /// No description provided for @stepN.
  ///
  /// In en, this message translates to:
  /// **'Step {n}'**
  String stepN(String n);

  /// No description provided for @mixSlotMenu.
  ///
  /// In en, this message translates to:
  /// **'Menu of effect slot {n}'**
  String mixSlotMenu(String n);

  /// No description provided for @plTrackSolo.
  ///
  /// In en, this message translates to:
  /// **'Solo'**
  String get plTrackSolo;

  /// No description provided for @spokenSounds.
  ///
  /// In en, this message translates to:
  /// **'Sounds and files'**
  String get spokenSounds;

  /// No description provided for @spokenOpen.
  ///
  /// In en, this message translates to:
  /// **'{name}, open'**
  String spokenOpen(String name);

  /// No description provided for @spokenClosed.
  ///
  /// In en, this message translates to:
  /// **'{name}, closed'**
  String spokenClosed(String name);

  /// No description provided for @browserClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear the search'**
  String get browserClearSearch;

  /// No description provided for @settingsContrast.
  ///
  /// In en, this message translates to:
  /// **'Contrast'**
  String get settingsContrast;

  /// No description provided for @settingsContrastHint.
  ///
  /// In en, this message translates to:
  /// **'High: stronger texts and lines. It is always on while Windows uses a contrast theme.'**
  String get settingsContrastHint;

  /// No description provided for @settingsContrastNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get settingsContrastNormal;

  /// No description provided for @settingsContrastHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get settingsContrastHigh;

  /// No description provided for @spokenClips.
  ///
  /// In en, this message translates to:
  /// **'Clips'**
  String get spokenClips;

  /// No description provided for @spokenNotesOf.
  ///
  /// In en, this message translates to:
  /// **'Notes of {name}'**
  String spokenNotesOf(String name);

  /// No description provided for @spokenCurve.
  ///
  /// In en, this message translates to:
  /// **'Points of the curve'**
  String get spokenCurve;

  /// No description provided for @spokenBar.
  ///
  /// In en, this message translates to:
  /// **'bar {bar}'**
  String spokenBar(String bar);

  /// No description provided for @spokenBeat.
  ///
  /// In en, this message translates to:
  /// **'bar {bar}, beat {beat}'**
  String spokenBeat(String bar, String beat);

  /// No description provided for @spokenStep.
  ///
  /// In en, this message translates to:
  /// **'bar {bar}, beat {beat}, step {step}'**
  String spokenStep(String bar, String beat, String step);

  /// No description provided for @spokenLengthBars.
  ///
  /// In en, this message translates to:
  /// **'{n} bars long'**
  String spokenLengthBars(String n);

  /// No description provided for @spokenLengthSteps.
  ///
  /// In en, this message translates to:
  /// **'{n} steps long'**
  String spokenLengthSteps(String n);

  /// No description provided for @spokenSlide.
  ///
  /// In en, this message translates to:
  /// **'slide'**
  String get spokenSlide;

  /// No description provided for @spokenClipCount.
  ///
  /// In en, this message translates to:
  /// **'{n} clips'**
  String spokenClipCount(String n);

  /// No description provided for @spokenFrom.
  ///
  /// In en, this message translates to:
  /// **'{what}, from {where}'**
  String spokenFrom(String what, String where);

  /// No description provided for @spokenPoint.
  ///
  /// In en, this message translates to:
  /// **'Point {n}: {what}'**
  String spokenPoint(String n, String what);

  /// No description provided for @spokenPointDeleted.
  ///
  /// In en, this message translates to:
  /// **'Point deleted'**
  String get spokenPointDeleted;

  /// No description provided for @keyTypeValue.
  ///
  /// In en, this message translates to:
  /// **'Type a value (knobs and faders)'**
  String get keyTypeValue;

  /// No description provided for @keyChange.
  ///
  /// In en, this message translates to:
  /// **'Change the value of the control that has the keyboard'**
  String get keyChange;

  /// No description provided for @keyDefault.
  ///
  /// In en, this message translates to:
  /// **'Back to the default value'**
  String get keyDefault;

  /// No description provided for @keyMenuKey.
  ///
  /// In en, this message translates to:
  /// **'Menu key / Shift+F10'**
  String get keyMenuKey;

  /// No description provided for @keyMenuOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the menu of what has the keyboard or is selected'**
  String get keyMenuOpen;

  /// No description provided for @keySoloLight.
  ///
  /// In en, this message translates to:
  /// **'Solo, with the keyboard on the mute light'**
  String get keySoloLight;

  /// No description provided for @autoKeysHint.
  ///
  /// In en, this message translates to:
  /// **'Left and right go through the points, with Shift they move the point. Up and down change the value, Enter adds a point, Delete removes it.'**
  String get autoKeysHint;

  /// No description provided for @keyPointSelect.
  ///
  /// In en, this message translates to:
  /// **'Previous or next point'**
  String get keyPointSelect;

  /// No description provided for @keyPointValue.
  ///
  /// In en, this message translates to:
  /// **'Change the value of the point'**
  String get keyPointValue;

  /// No description provided for @keyPointAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a point after it'**
  String get keyPointAdd;

  /// No description provided for @mousePointAdd.
  ///
  /// In en, this message translates to:
  /// **'Add or delete a point'**
  String get mousePointAdd;

  /// No description provided for @mousePointMove.
  ///
  /// In en, this message translates to:
  /// **'Move a point'**
  String get mousePointMove;

  /// No description provided for @keyPointMove.
  ///
  /// In en, this message translates to:
  /// **'Move the point in time'**
  String get keyPointMove;

  /// No description provided for @keyOpenClip.
  ///
  /// In en, this message translates to:
  /// **'Open the selected clip'**
  String get keyOpenClip;

  /// No description provided for @mouseGroupAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation window'**
  String get mouseGroupAutomation;

  /// No description provided for @nameSnap.
  ///
  /// In en, this message translates to:
  /// **'Snap'**
  String get nameSnap;

  /// No description provided for @nameTarget.
  ///
  /// In en, this message translates to:
  /// **'Channel'**
  String get nameTarget;

  /// No description provided for @nameChord.
  ///
  /// In en, this message translates to:
  /// **'Chord'**
  String get nameChord;

  /// No description provided for @nameScaleRoot.
  ///
  /// In en, this message translates to:
  /// **'Root of the scale'**
  String get nameScaleRoot;

  /// No description provided for @nameScale.
  ///
  /// In en, this message translates to:
  /// **'Scale'**
  String get nameScale;

  /// No description provided for @menuSampleSong.
  ///
  /// In en, this message translates to:
  /// **'Open the sample song'**
  String get menuSampleSong;

  /// No description provided for @tplSong.
  ///
  /// In en, this message translates to:
  /// **'Sample song'**
  String get tplSong;

  /// No description provided for @tplDrums.
  ///
  /// In en, this message translates to:
  /// **'Drums'**
  String get tplDrums;

  /// No description provided for @tplArp.
  ///
  /// In en, this message translates to:
  /// **'Arpeggio'**
  String get tplArp;

  /// No description provided for @tplMelody.
  ///
  /// In en, this message translates to:
  /// **'Melody'**
  String get tplMelody;

  /// No description provided for @tplBell.
  ///
  /// In en, this message translates to:
  /// **'Bell'**
  String get tplBell;

  /// No description provided for @tplEcho.
  ///
  /// In en, this message translates to:
  /// **'Echo'**
  String get tplEcho;

  /// No description provided for @songBeat.
  ///
  /// In en, this message translates to:
  /// **'Beat'**
  String get songBeat;

  /// No description provided for @songFill.
  ///
  /// In en, this message translates to:
  /// **'Drum fill'**
  String get songFill;

  /// No description provided for @songPart.
  ///
  /// In en, this message translates to:
  /// **'{part}: {section}'**
  String songPart(String part, String section);

  /// No description provided for @songIntro.
  ///
  /// In en, this message translates to:
  /// **'Intro'**
  String get songIntro;

  /// No description provided for @songVerse.
  ///
  /// In en, this message translates to:
  /// **'Verse'**
  String get songVerse;

  /// No description provided for @songTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get songTheme;

  /// No description provided for @songBreak.
  ///
  /// In en, this message translates to:
  /// **'Break'**
  String get songBreak;

  /// No description provided for @songFinale.
  ///
  /// In en, this message translates to:
  /// **'Finale'**
  String get songFinale;

  /// No description provided for @songEnding.
  ///
  /// In en, this message translates to:
  /// **'Ending'**
  String get songEnding;

  /// No description provided for @songFilterOpens.
  ///
  /// In en, this message translates to:
  /// **'Pad: filter opens'**
  String get songFilterOpens;

  /// No description provided for @songAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation'**
  String get songAutomation;

  /// No description provided for @songOpened.
  ///
  /// In en, this message translates to:
  /// **'The sample song is open. {key} plays it.'**
  String songOpened(String key);

  /// No description provided for @guideSampleHint.
  ///
  /// In en, this message translates to:
  /// **'A finished song made only with this app: hear it, take it apart, change it'**
  String get guideSampleHint;

  /// No description provided for @setStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get setStorage;

  /// No description provided for @setStorageMedia.
  ///
  /// In en, this message translates to:
  /// **'Sounds from opened projects'**
  String get setStorageMedia;

  /// No description provided for @setStorageMediaHint.
  ///
  /// In en, this message translates to:
  /// **'Copies taken out of project files. They come back when the project is opened again.'**
  String get setStorageMediaHint;

  /// No description provided for @setStorageTakes.
  ///
  /// In en, this message translates to:
  /// **'Narration takes'**
  String get setStorageTakes;

  /// No description provided for @setStorageTakesHint.
  ///
  /// In en, this message translates to:
  /// **'Voice files that were generated. Only those that no project uses are deleted.'**
  String get setStorageTakesHint;

  /// No description provided for @setStorageMeasuring.
  ///
  /// In en, this message translates to:
  /// **'Measuring…'**
  String get setStorageMeasuring;

  /// No description provided for @setStorageAllUsed.
  ///
  /// In en, this message translates to:
  /// **'{size}, all in use'**
  String setStorageAllUsed(String size);

  /// No description provided for @setStorageUnused.
  ///
  /// In en, this message translates to:
  /// **'{size}, {unused} not needed'**
  String setStorageUnused(String size, String unused);

  /// No description provided for @setStorageEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing stored'**
  String get setStorageEmpty;

  /// No description provided for @setStorageClear.
  ///
  /// In en, this message translates to:
  /// **'Delete what is not needed'**
  String get setStorageClear;

  /// No description provided for @setStorageFreed.
  ///
  /// In en, this message translates to:
  /// **'{size} freed.'**
  String setStorageFreed(String size);

  /// No description provided for @setStorageOther.
  ///
  /// In en, this message translates to:
  /// **'Another window of Edner records 6 is open. Close it to free space.'**
  String get setStorageOther;

  /// No description provided for @setStorageUnreadable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” cannot be read, so the files it may use are kept.'**
  String setStorageUnreadable(String name);

  /// No description provided for @setStorageTakesTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete unused takes?'**
  String get setStorageTakesTitle;

  /// No description provided for @setStorageTakesMessage.
  ///
  /// In en, this message translates to:
  /// **'{count} takes ({size}) are in no project that Edner records 6 knows: not in the open one, its undo steps, the recent ones or the projects folder. They cannot be brought back.'**
  String setStorageTakesMessage(String count, String size);

  /// No description provided for @setStorageDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get setStorageDelete;

  /// No description provided for @fileDropOpen.
  ///
  /// In en, this message translates to:
  /// **'Drop to open the project “{name}”'**
  String fileDropOpen(String name);

  /// No description provided for @fileDropMidi.
  ///
  /// In en, this message translates to:
  /// **'Drop to import the MIDI file “{name}”'**
  String fileDropMidi(String name);

  /// No description provided for @setErrorLog.
  ///
  /// In en, this message translates to:
  /// **'Error log'**
  String get setErrorLog;

  /// No description provided for @setErrorLogHint.
  ///
  /// In en, this message translates to:
  /// **'Errors of the app are noted in a file on this computer. Nothing is sent anywhere.'**
  String get setErrorLogHint;

  /// No description provided for @setErrorLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No errors'**
  String get setErrorLogEmpty;

  /// No description provided for @instPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plug-in'**
  String get instPlugin;

  /// No description provided for @plugInstall.
  ///
  /// In en, this message translates to:
  /// **'Install a plug-in'**
  String get plugInstall;

  /// No description provided for @plugInstallHint.
  ///
  /// In en, this message translates to:
  /// **'VST3, CLAP and VST2 files (.vst3, .clap, .dll), or the ZIP file they came in. You can also drop them on the window.'**
  String get plugInstallHint;

  /// No description provided for @plugInstallPick.
  ///
  /// In en, this message translates to:
  /// **'Choose file…'**
  String get plugInstallPick;

  /// No description provided for @fileKindPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plug-ins and installers'**
  String get fileKindPlugin;

  /// No description provided for @plugInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get plugInstalling;

  /// No description provided for @plugInstallDone.
  ///
  /// In en, this message translates to:
  /// **'Installed: {names}'**
  String plugInstallDone(String names);

  /// No description provided for @plugInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Not everything was installed'**
  String get plugInstallFailed;

  /// No description provided for @plugInstallNothing.
  ///
  /// In en, this message translates to:
  /// **'{file}: there is no plug-in for Windows in it.'**
  String plugInstallNothing(String file);

  /// No description provided for @plugInstallArchive.
  ///
  /// In en, this message translates to:
  /// **'{file} could not be unpacked. It is damaged, or protected with a password.'**
  String plugInstallArchive(String file);

  /// No description provided for @plugInstallWrite.
  ///
  /// In en, this message translates to:
  /// **'{file} could not be copied: {why} If the plug-in is in use, restart the app and try again.'**
  String plugInstallWrite(String file, String why);

  /// No description provided for @plugOld.
  ///
  /// In en, this message translates to:
  /// **'a 32-bit plug-in. Only 64-bit ones can be used; its maker may have a newer version.'**
  String get plugOld;

  /// No description provided for @plugInstallerTitle.
  ///
  /// In en, this message translates to:
  /// **'This is an installer'**
  String get plugInstallerTitle;

  /// No description provided for @plugInstallerMessage.
  ///
  /// In en, this message translates to:
  /// **'{file} is a program that installs a plug-in by itself. Start it only if you trust where it came from. When it has finished, choose “Look for plug-ins”.'**
  String plugInstallerMessage(String file);

  /// No description provided for @plugInstallerStart.
  ///
  /// In en, this message translates to:
  /// **'Start the installer'**
  String get plugInstallerStart;

  /// No description provided for @plugInstallerRunning.
  ///
  /// In en, this message translates to:
  /// **'When the installer has finished: Settings › Plug-ins › Look for plug-ins.'**
  String get plugInstallerRunning;

  /// No description provided for @plugInstallerFailed.
  ///
  /// In en, this message translates to:
  /// **'{file} could not be started.'**
  String plugInstallerFailed(String file);

  /// No description provided for @fileDropPlugin.
  ///
  /// In en, this message translates to:
  /// **'Drop to install the plug-in “{name}”'**
  String fileDropPlugin(String name);

  /// No description provided for @listSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get listSeparator;

  /// No description provided for @plugTitle.
  ///
  /// In en, this message translates to:
  /// **'Plug-ins'**
  String get plugTitle;

  /// No description provided for @plugOpenWindow.
  ///
  /// In en, this message translates to:
  /// **'Open its window'**
  String get plugOpenWindow;

  /// No description provided for @plugOpenWindowHint.
  ///
  /// In en, this message translates to:
  /// **'The plug-in\'s own window, next to the app.'**
  String get plugOpenWindowHint;

  /// No description provided for @plugWindowFailed.
  ///
  /// In en, this message translates to:
  /// **'{name} could not open its window: {why}'**
  String plugWindowFailed(String name, String why);

  /// No description provided for @plugParameters.
  ///
  /// In en, this message translates to:
  /// **'Plug-in parameters'**
  String get plugParameters;

  /// No description provided for @plugTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get plugTryAgain;

  /// No description provided for @plugStartAnyway.
  ///
  /// In en, this message translates to:
  /// **'Start it anyway'**
  String get plugStartAnyway;

  /// No description provided for @plugLoading.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get plugLoading;

  /// No description provided for @plugMissing.
  ///
  /// In en, this message translates to:
  /// **'This plug-in is not installed on this computer. The project keeps its settings.'**
  String get plugMissing;

  /// No description provided for @plugBlocked.
  ///
  /// In en, this message translates to:
  /// **'The app went down while this plug-in was being started, so it was not started again.'**
  String get plugBlocked;

  /// No description provided for @plugFailed.
  ///
  /// In en, this message translates to:
  /// **'The plug-in did not start: {why}'**
  String plugFailed(String why);

  /// No description provided for @plugLatency.
  ///
  /// In en, this message translates to:
  /// **'Latency: {samples} samples'**
  String plugLatency(String samples);

  /// No description provided for @plugLatencyMs.
  ///
  /// In en, this message translates to:
  /// **'Latency: {samples} samples ({ms} ms)'**
  String plugLatencyMs(String samples, String ms);

  /// No description provided for @plugLatencyHint.
  ///
  /// In en, this message translates to:
  /// **'What the plug-in needs to look ahead. The mixer delays everything else to match.'**
  String get plugLatencyHint;

  /// No description provided for @plugSearch.
  ///
  /// In en, this message translates to:
  /// **'Find a parameter'**
  String get plugSearch;

  /// No description provided for @plugNoParams.
  ///
  /// In en, this message translates to:
  /// **'This plug-in has no parameters to show.'**
  String get plugNoParams;

  /// No description provided for @plugNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No parameter has that name.'**
  String get plugNoMatch;

  /// No description provided for @plugMenuNone.
  ///
  /// In en, this message translates to:
  /// **'No plug-ins found'**
  String get plugMenuNone;

  /// No description provided for @plugMenuScan.
  ///
  /// In en, this message translates to:
  /// **'Look for plug-ins'**
  String get plugMenuScan;

  /// No description provided for @plugLooking.
  ///
  /// In en, this message translates to:
  /// **'Looking for plug-ins…'**
  String get plugLooking;

  /// No description provided for @plugFound.
  ///
  /// In en, this message translates to:
  /// **'Plug-ins found: {count}'**
  String plugFound(String count);

  /// No description provided for @plugNever.
  ///
  /// In en, this message translates to:
  /// **'Not looked for yet'**
  String get plugNever;

  /// No description provided for @plugScan.
  ///
  /// In en, this message translates to:
  /// **'Look for plug-ins'**
  String get plugScan;

  /// No description provided for @plugScanHint.
  ///
  /// In en, this message translates to:
  /// **'A process of its own opens each file, so a broken plug-in cannot harm the app.'**
  String get plugScanHint;

  /// No description provided for @plugScanAll.
  ///
  /// In en, this message translates to:
  /// **'Look at every file again'**
  String get plugScanAll;

  /// No description provided for @plugScanning.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}: {file}'**
  String plugScanning(String done, String total, String file);

  /// No description provided for @plugStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get plugStop;

  /// No description provided for @plugFolders.
  ///
  /// In en, this message translates to:
  /// **'Standard folders'**
  String get plugFolders;

  /// No description provided for @plugFoldersHint.
  ///
  /// In en, this message translates to:
  /// **'Where installers put plug-ins.'**
  String get plugFoldersHint;

  /// No description provided for @plugMyFolders.
  ///
  /// In en, this message translates to:
  /// **'Other folders'**
  String get plugMyFolders;

  /// No description provided for @plugAddFolder.
  ///
  /// In en, this message translates to:
  /// **'Add folder…'**
  String get plugAddFolder;

  /// No description provided for @plugRemoveFolder.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get plugRemoveFolder;

  /// No description provided for @plugUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Files that could not be read: {count}'**
  String plugUnreadable(String count);

  /// No description provided for @plugSwitchedOff.
  ///
  /// In en, this message translates to:
  /// **'Switched off'**
  String get plugSwitchedOff;

  /// No description provided for @plugSwitchedOffHint.
  ///
  /// In en, this message translates to:
  /// **'The app went down while it was being started.'**
  String get plugSwitchedOffHint;

  /// No description provided for @plugAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow again'**
  String get plugAllow;

  /// No description provided for @plugBlockedNotice.
  ///
  /// In en, this message translates to:
  /// **'The app went down while {name} was being started, so it is switched off. Settings › Plug-ins allows it again.'**
  String plugBlockedNotice(String name);

  /// No description provided for @docSavedPlugins.
  ///
  /// In en, this message translates to:
  /// **'Saved “{name}”, but these plug-ins did not answer and keep their earlier settings: {plugins}'**
  String docSavedPlugins(String name, String plugins);

  /// No description provided for @exportSkipped.
  ///
  /// In en, this message translates to:
  /// **'These plug-ins did not take part, because they did not start: {names}'**
  String exportSkipped(String names);

  /// No description provided for @plugInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed plug-ins'**
  String get plugInstalled;

  /// No description provided for @fileKindProjects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get fileKindProjects;

  /// No description provided for @importTitle.
  ///
  /// In en, this message translates to:
  /// **'Opened from {program}'**
  String importTitle(String program);

  /// No description provided for @importDone.
  ///
  /// In en, this message translates to:
  /// **'Opened “{name}” from {program}.'**
  String importDone(String name, String program);

  /// No description provided for @importIntro.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is now a new Edner records 6 project; save it to keep it. The original file was not changed. These things are different from the original:'**
  String importIntro(String name);

  /// No description provided for @importMissingPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plug-ins that are not installed'**
  String get importMissingPlugin;

  /// No description provided for @importMissingPluginText.
  ///
  /// In en, this message translates to:
  /// **'They stay in the song, with their settings, but make no sound. Install them, find them in Settings › Plug-ins, and open the file again.'**
  String get importMissingPluginText;

  /// No description provided for @importFreshPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plug-ins in another format'**
  String get importFreshPlugin;

  /// No description provided for @importFreshPluginText.
  ///
  /// In en, this message translates to:
  /// **'The settings in the song are for another format than the one installed here, so these start from their defaults.'**
  String get importFreshPluginText;

  /// No description provided for @importReplaced.
  ///
  /// In en, this message translates to:
  /// **'Replaced by our own'**
  String get importReplaced;

  /// No description provided for @importReplacedText.
  ///
  /// In en, this message translates to:
  /// **'These are part of the other program and only run there. The nearest ones here took their place, so they sound different.'**
  String get importReplacedText;

  /// No description provided for @importSound.
  ///
  /// In en, this message translates to:
  /// **'Built-in sounds in their place'**
  String get importSound;

  /// No description provided for @importSoundText.
  ///
  /// In en, this message translates to:
  /// **'These sounds come with the other program and were not found on this computer.'**
  String get importSoundText;

  /// No description provided for @importDropped.
  ///
  /// In en, this message translates to:
  /// **'Left out'**
  String get importDropped;

  /// No description provided for @importDroppedText.
  ///
  /// In en, this message translates to:
  /// **'Nothing here does the same.'**
  String get importDroppedText;

  /// No description provided for @importAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation left out'**
  String get importAutomation;

  /// No description provided for @importAutomationText.
  ///
  /// In en, this message translates to:
  /// **'The parameters these moved do not exist here.'**
  String get importAutomationText;

  /// No description provided for @importSignature.
  ///
  /// In en, this message translates to:
  /// **'Time signature'**
  String get importSignature;

  /// No description provided for @importSignatureText.
  ///
  /// In en, this message translates to:
  /// **'A song has one time signature here, so these changes were left out. The notes are where they were.'**
  String get importSignatureText;

  /// No description provided for @importSession.
  ///
  /// In en, this message translates to:
  /// **'Session view'**
  String get importSession;

  /// No description provided for @importSessionText.
  ///
  /// In en, this message translates to:
  /// **'Nothing was arranged in this set, so its scenes were placed one after another in the Playlist.'**
  String get importSessionText;

  /// No description provided for @importMerged.
  ///
  /// In en, this message translates to:
  /// **'Mixer channels'**
  String get importMerged;

  /// No description provided for @importMergedText.
  ///
  /// In en, this message translates to:
  /// **'{count} channels were joined with the ones they led to: the mixer here has {limit}.'**
  String importMergedText(String count, String limit);

  /// No description provided for @importErrUnreadable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” could not be read. It is damaged, or it is not a {program} project.'**
  String importErrUnreadable(String name, String program);

  /// No description provided for @importErrLocked.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was saved by a trial version of {program}, which locks its projects so that other programs cannot read them. Open it in the full version, save it again, and try once more.'**
  String importErrLocked(String name, String program);

  /// No description provided for @aboutTrademarks.
  ///
  /// In en, this message translates to:
  /// **'VST is a registered trademark of Steinberg Media Technologies GmbH. FL Studio, REAPER, Ableton and LMMS are names of their owners. Edner records 6 is not affiliated with or endorsed by any of them.'**
  String get aboutTrademarks;

  /// No description provided for @importSilent.
  ///
  /// In en, this message translates to:
  /// **'Tracks without an instrument'**
  String get importSilent;

  /// No description provided for @importSilentText.
  ///
  /// In en, this message translates to:
  /// **'Nothing played these notes in the original, or something outside the program did. Their channels are switched off; choose an instrument and switch them on to hear them.'**
  String get importSilentText;

  /// No description provided for @importSessionLeftText.
  ///
  /// In en, this message translates to:
  /// **'{count} clips of the Session view are not part of the arrangement and were left out.'**
  String importSessionLeftText(String count);

  /// No description provided for @narrService.
  ///
  /// In en, this message translates to:
  /// **'Speech service'**
  String get narrService;

  /// No description provided for @narrServiceHint.
  ///
  /// In en, this message translates to:
  /// **'VoiceStudio runs on your computer. The others speak over the internet, with the API key from “AI · MCP”.'**
  String get narrServiceHint;

  /// No description provided for @narrCloudReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · {service}'**
  String narrCloudReady(String service);

  /// No description provided for @narrCloudNoKey.
  ///
  /// In en, this message translates to:
  /// **'{service} has no API key yet'**
  String narrCloudNoKey(String service);

  /// No description provided for @narrCloudOffline.
  ///
  /// In en, this message translates to:
  /// **'{service} cannot be reached'**
  String narrCloudOffline(String service);

  /// No description provided for @narrCloudVoiceHint.
  ///
  /// In en, this message translates to:
  /// **'The voices of {service}.'**
  String narrCloudVoiceHint(String service);

  /// No description provided for @narrCloudNote.
  ///
  /// In en, this message translates to:
  /// **'The text you have spoken goes to {service}, and its price applies. The voice is made by AI: say so where you publish it.'**
  String narrCloudNote(String service);

  /// No description provided for @panelAssistant.
  ///
  /// In en, this message translates to:
  /// **'AI Assistant'**
  String get panelAssistant;

  /// No description provided for @histAssistant.
  ///
  /// In en, this message translates to:
  /// **'AI: {what}'**
  String histAssistant(String what);

  /// No description provided for @aiToolProject.
  ///
  /// In en, this message translates to:
  /// **'Look at the project'**
  String get aiToolProject;

  /// No description provided for @aiToolNotes.
  ///
  /// In en, this message translates to:
  /// **'Read notes'**
  String get aiToolNotes;

  /// No description provided for @aiToolSong.
  ///
  /// In en, this message translates to:
  /// **'Song settings'**
  String get aiToolSong;

  /// No description provided for @aiToolAddChannels.
  ///
  /// In en, this message translates to:
  /// **'Add channels'**
  String get aiToolAddChannels;

  /// No description provided for @aiToolSetChannels.
  ///
  /// In en, this message translates to:
  /// **'Change channels'**
  String get aiToolSetChannels;

  /// No description provided for @aiToolPattern.
  ///
  /// In en, this message translates to:
  /// **'Write a pattern'**
  String get aiToolPattern;

  /// No description provided for @aiToolArrange.
  ///
  /// In en, this message translates to:
  /// **'Arrange the song'**
  String get aiToolArrange;

  /// No description provided for @aiToolDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get aiToolDelete;

  /// No description provided for @aiToolClear.
  ///
  /// In en, this message translates to:
  /// **'Clear the music'**
  String get aiToolClear;

  /// No description provided for @aiToolPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get aiToolPlay;

  /// No description provided for @aiToolStop.
  ///
  /// In en, this message translates to:
  /// **'Stop playing'**
  String get aiToolStop;

  /// No description provided for @aiToolWriteText.
  ///
  /// In en, this message translates to:
  /// **'Write narration text'**
  String get aiToolWriteText;

  /// No description provided for @aiToolEditText.
  ///
  /// In en, this message translates to:
  /// **'Edit narration text'**
  String get aiToolEditText;

  /// No description provided for @aiToolVoices.
  ///
  /// In en, this message translates to:
  /// **'Look at the voices'**
  String get aiToolVoices;

  /// No description provided for @aiToolSpeak.
  ///
  /// In en, this message translates to:
  /// **'Speak the narration'**
  String get aiToolSpeak;

  /// No description provided for @aiToolDuck.
  ///
  /// In en, this message translates to:
  /// **'Duck the music'**
  String get aiToolDuck;

  /// No description provided for @aiToolMakeAudio.
  ///
  /// In en, this message translates to:
  /// **'Make a recording'**
  String get aiToolMakeAudio;

  /// No description provided for @aiIntro.
  ///
  /// In en, this message translates to:
  /// **'Say what you want to hear. The assistant writes notes, sounds and narration into your project. Undo takes its steps back, all but the tempo and the time signature.'**
  String get aiIntro;

  /// No description provided for @aiExamples.
  ///
  /// In en, this message translates to:
  /// **'For example'**
  String get aiExamples;

  /// No description provided for @aiExampleBeat.
  ///
  /// In en, this message translates to:
  /// **'Make a calm lo-fi beat with drums, bass and electric piano, 16 bars'**
  String get aiExampleBeat;

  /// No description provided for @aiExampleNarration.
  ///
  /// In en, this message translates to:
  /// **'Write a short intro for my podcast, speak it, and put soft music under it'**
  String get aiExampleNarration;

  /// No description provided for @aiExampleMore.
  ///
  /// In en, this message translates to:
  /// **'Add a melody and a break to the song I have'**
  String get aiExampleMore;

  /// No description provided for @aiNoKeyYet.
  ///
  /// In en, this message translates to:
  /// **'The assistant needs a key. Enter the API key of ChatGPT, Claude, Gemini, Grok or DeepSeek in the settings; one is enough.'**
  String get aiNoKeyYet;

  /// No description provided for @aiEnterKey.
  ///
  /// In en, this message translates to:
  /// **'Enter a key…'**
  String get aiEnterKey;

  /// No description provided for @aiOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'AI settings…'**
  String get aiOpenSettings;

  /// No description provided for @aiMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get aiMessage;

  /// No description provided for @aiPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'What should it make?'**
  String get aiPlaceholder;

  /// No description provided for @aiSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get aiSend;

  /// No description provided for @aiSendHint.
  ///
  /// In en, this message translates to:
  /// **'Enter sends, Shift+Enter starts a new line.'**
  String get aiSendHint;

  /// No description provided for @aiStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get aiStop;

  /// No description provided for @aiStopHint.
  ///
  /// In en, this message translates to:
  /// **'Stops the assistant. What it has done so far stays.'**
  String get aiStopHint;

  /// No description provided for @aiNewChat.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get aiNewChat;

  /// No description provided for @aiNewChatHint.
  ///
  /// In en, this message translates to:
  /// **'Forgets this conversation; the project stays as it is.'**
  String get aiNewChatHint;

  /// No description provided for @aiThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking… {secs} s'**
  String aiThinking(String secs);

  /// No description provided for @aiYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get aiYou;

  /// No description provided for @aiService.
  ///
  /// In en, this message translates to:
  /// **'AI service'**
  String get aiService;

  /// No description provided for @aiModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get aiModel;

  /// No description provided for @aiStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped.'**
  String get aiStopped;

  /// No description provided for @aiRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get aiRetry;

  /// No description provided for @aiCutOff.
  ///
  /// In en, this message translates to:
  /// **'The answer became too long and was cut off. Write “go on” to continue.'**
  String get aiCutOff;

  /// No description provided for @aiRefused.
  ///
  /// In en, this message translates to:
  /// **'{service} declined to answer this.'**
  String aiRefused(String service);

  /// No description provided for @aiTooMany.
  ///
  /// In en, this message translates to:
  /// **'It stopped after {n} rounds. Write “go on” to continue.'**
  String aiTooMany(String n);

  /// No description provided for @aiOtherProject.
  ///
  /// In en, this message translates to:
  /// **'Another project was opened, so the work stopped.'**
  String get aiOtherProject;

  /// No description provided for @aiErrOffline.
  ///
  /// In en, this message translates to:
  /// **'{service} cannot be reached. Check the internet connection.'**
  String aiErrOffline(String service);

  /// No description provided for @aiErrKey.
  ///
  /// In en, this message translates to:
  /// **'{service} refuses the API key. Check it in the settings.'**
  String aiErrKey(String service);

  /// No description provided for @aiErrCredit.
  ///
  /// In en, this message translates to:
  /// **'The {service} account has no credit left.'**
  String aiErrCredit(String service);

  /// No description provided for @aiErrBusy.
  ///
  /// In en, this message translates to:
  /// **'{service} is busy, or the limit of your account is reached. Try again in a moment.'**
  String aiErrBusy(String service);

  /// No description provided for @aiErrRejected.
  ///
  /// In en, this message translates to:
  /// **'{service} refused the request: {error}'**
  String aiErrRejected(String service, String error);

  /// No description provided for @aiErrTimeout.
  ///
  /// In en, this message translates to:
  /// **'{service} did not answer in time.'**
  String aiErrTimeout(String service);

  /// No description provided for @aiErrServer.
  ///
  /// In en, this message translates to:
  /// **'{service} reported an error: {error}'**
  String aiErrServer(String service, String error);

  /// No description provided for @settingsSectionAi.
  ///
  /// In en, this message translates to:
  /// **'AI · MCP'**
  String get settingsSectionAi;

  /// No description provided for @aiKeysNote.
  ///
  /// In en, this message translates to:
  /// **'Each service has its own key, made on its own site and paid there. A key is kept on this computer, on Windows encrypted for your account, and is sent only to its own service. What you write to the assistant and a description of the project go to the service you choose.'**
  String get aiKeysNote;

  /// No description provided for @aiKeyOf.
  ///
  /// In en, this message translates to:
  /// **'{service} API key'**
  String aiKeyOf(String service);

  /// No description provided for @aiKeyDoesAll.
  ///
  /// In en, this message translates to:
  /// **'Music and narration voices'**
  String get aiKeyDoesAll;

  /// No description provided for @aiKeyDoesSound.
  ///
  /// In en, this message translates to:
  /// **'Narration voices, songs and sound effects; it does not chat'**
  String get aiKeyDoesSound;

  /// No description provided for @aiKeyWorks.
  ///
  /// In en, this message translates to:
  /// **'Works'**
  String get aiKeyWorks;

  /// No description provided for @aiKeyDoesMusic.
  ///
  /// In en, this message translates to:
  /// **'Music and narration text; it has no voices'**
  String get aiKeyDoesMusic;

  /// No description provided for @aiKeyGet.
  ///
  /// In en, this message translates to:
  /// **'Get a key'**
  String get aiKeyGet;

  /// No description provided for @aiKeySave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get aiKeySave;

  /// No description provided for @aiKeyRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get aiKeyRemove;

  /// No description provided for @aiKeyRemoveOf.
  ///
  /// In en, this message translates to:
  /// **'Remove the {service} key'**
  String aiKeyRemoveOf(String service);

  /// No description provided for @aiKeyNone.
  ///
  /// In en, this message translates to:
  /// **'No key'**
  String get aiKeyNone;

  /// No description provided for @aiKeySaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get aiKeySaved;

  /// No description provided for @aiKeyChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get aiKeyChecking;

  /// No description provided for @aiKeyGood.
  ///
  /// In en, this message translates to:
  /// **'Works · {n} models'**
  String aiKeyGood(String n);

  /// No description provided for @aiModelOf.
  ///
  /// In en, this message translates to:
  /// **'Model of {service}'**
  String aiModelOf(String service);

  /// No description provided for @mcpServer.
  ///
  /// In en, this message translates to:
  /// **'MCP server'**
  String get mcpServer;

  /// No description provided for @mcpServerHint.
  ///
  /// In en, this message translates to:
  /// **'Lets AI programs on this computer, such as Claude Code, Codex or Gemini CLI, make music and narration in the open project. Nothing outside this computer can connect.'**
  String get mcpServerHint;

  /// No description provided for @mcpRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get mcpRunning;

  /// No description provided for @mcpStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get mcpStarting;

  /// No description provided for @mcpClient.
  ///
  /// In en, this message translates to:
  /// **'Connected: {name}'**
  String mcpClient(String name);

  /// No description provided for @mcpFailed.
  ///
  /// In en, this message translates to:
  /// **'Port {port} is in use. Choose another one.'**
  String mcpFailed(String port);

  /// No description provided for @mcpPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get mcpPort;

  /// No description provided for @mcpPortBad.
  ///
  /// In en, this message translates to:
  /// **'Write a number from 1024 to 65535.'**
  String get mcpPortBad;

  /// No description provided for @mcpAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get mcpAddress;

  /// No description provided for @mcpCopyFor.
  ///
  /// In en, this message translates to:
  /// **'Copy the setup for'**
  String get mcpCopyFor;

  /// No description provided for @mcpCopyForHint.
  ///
  /// In en, this message translates to:
  /// **'It contains the secret that lets a program in: do not show it to others.'**
  String get mcpCopyForHint;

  /// No description provided for @mcpOther.
  ///
  /// In en, this message translates to:
  /// **'Others (JSON)'**
  String get mcpOther;

  /// No description provided for @mcpCopiedCommand.
  ///
  /// In en, this message translates to:
  /// **'Copied. Run it in a terminal.'**
  String get mcpCopiedCommand;

  /// No description provided for @mcpCopiedConfig.
  ///
  /// In en, this message translates to:
  /// **'Copied. Paste it into {file}.'**
  String mcpCopiedConfig(String file);

  /// No description provided for @mcpCopiedOther.
  ///
  /// In en, this message translates to:
  /// **'Copied. Paste it into the MCP settings of the program.'**
  String get mcpCopiedOther;

  /// No description provided for @mcpNewSecret.
  ///
  /// In en, this message translates to:
  /// **'New secret'**
  String get mcpNewSecret;

  /// No description provided for @mcpNewSecretHint.
  ///
  /// In en, this message translates to:
  /// **'Programs that were set up before must be set up again.'**
  String get mcpNewSecretHint;

  /// No description provided for @mcpWebNote.
  ///
  /// In en, this message translates to:
  /// **'The websites of ChatGPT, Claude, Gemini, Grok and DeepSeek cannot reach a program on your computer. To use them here, enter their API key above.'**
  String get mcpWebNote;

  /// No description provided for @guideAssistant.
  ///
  /// In en, this message translates to:
  /// **'Let AI help'**
  String get guideAssistant;

  /// No description provided for @guideAssistantText.
  ///
  /// In en, this message translates to:
  /// **'Enter the key of one service in the settings, open the assistant and write what you want. It makes channels, patterns and narration you can change yourself afterwards.'**
  String get guideAssistantText;

  /// No description provided for @histAddPreset.
  ///
  /// In en, this message translates to:
  /// **'Add preset'**
  String get histAddPreset;

  /// No description provided for @histImportScore.
  ///
  /// In en, this message translates to:
  /// **'Import score'**
  String get histImportScore;

  /// No description provided for @presetTitle.
  ///
  /// In en, this message translates to:
  /// **'FL Studio preset'**
  String get presetTitle;

  /// No description provided for @presetChannel.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was added to the Channel Rack.'**
  String presetChannel(String name);

  /// No description provided for @presetChannels.
  ///
  /// In en, this message translates to:
  /// **'{count} channels were added to the Channel Rack.'**
  String presetChannels(String count);

  /// No description provided for @presetEffects.
  ///
  /// In en, this message translates to:
  /// **'Effects added to {insert}: {count}.'**
  String presetEffects(String insert, String count);

  /// No description provided for @presetNoRoom.
  ///
  /// In en, this message translates to:
  /// **'Effects without a free slot on {insert}: {count}.'**
  String presetNoRoom(String insert, String count);

  /// No description provided for @presetNothing.
  ///
  /// In en, this message translates to:
  /// **'“{name}” holds nothing this app can use.'**
  String presetNothing(String name);

  /// No description provided for @presetNear.
  ///
  /// In en, this message translates to:
  /// **'The original belongs to FL Studio, so this is the nearest one here.'**
  String get presetNear;

  /// No description provided for @presetErrUnreadable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” could not be read. It is damaged, or it is not an FL Studio preset.'**
  String presetErrUnreadable(String name);

  /// No description provided for @scoreImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import score'**
  String get scoreImportTitle;

  /// No description provided for @scoreErrUnreadable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” could not be read. It is damaged, or it is not an FL Studio score.'**
  String scoreErrUnreadable(String name);

  /// No description provided for @importErrEmptyZip.
  ///
  /// In en, this message translates to:
  /// **'“{name}” holds no project of another program and no plug-in. If there is a Edner records 6 project in it, unpack the ZIP file first.'**
  String importErrEmptyZip(String name);

  /// No description provided for @browserAddPreset.
  ///
  /// In en, this message translates to:
  /// **'Add to the project'**
  String get browserAddPreset;

  /// No description provided for @browserImportScore.
  ///
  /// In en, this message translates to:
  /// **'Import score'**
  String get browserImportScore;

  /// No description provided for @browserOpenArchive.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get browserOpenArchive;

  /// No description provided for @browserBringOver.
  ///
  /// In en, this message translates to:
  /// **'How to bring it over'**
  String get browserBringOver;

  /// No description provided for @browserKindPreset.
  ///
  /// In en, this message translates to:
  /// **'FL Studio preset: double-click to add it to the project'**
  String get browserKindPreset;

  /// No description provided for @browserKindScore.
  ///
  /// In en, this message translates to:
  /// **'FL Studio score: double-click to import'**
  String get browserKindScore;

  /// No description provided for @browserKindArchive.
  ///
  /// In en, this message translates to:
  /// **'ZIP file: double-click to open the project or the plug-in in it'**
  String get browserKindArchive;

  /// No description provided for @browserKindClosed.
  ///
  /// In en, this message translates to:
  /// **'{program} project: double-click to see how to bring it over'**
  String browserKindClosed(String program);

  /// No description provided for @fileDropScore.
  ///
  /// In en, this message translates to:
  /// **'Drop to import the score “{name}”'**
  String fileDropScore(String name);

  /// No description provided for @fileDropPreset.
  ///
  /// In en, this message translates to:
  /// **'Drop to add the preset “{name}”'**
  String fileDropPreset(String name);

  /// No description provided for @fileDropClosed.
  ///
  /// In en, this message translates to:
  /// **'Only {program} can read “{name}”. Drop it to see how to bring the song over'**
  String fileDropClosed(String program, String name);

  /// No description provided for @closedTitle.
  ///
  /// In en, this message translates to:
  /// **'From {program}'**
  String closedTitle(String program);

  /// No description provided for @closedIntro.
  ///
  /// In en, this message translates to:
  /// **'{program} keeps its project files to itself: no other program can read them. The song still gets here, by way of a file {program} writes for others:'**
  String closedIntro(String program);

  /// No description provided for @closedCubase.
  ///
  /// In en, this message translates to:
  /// **'In Cubase, open the song and choose File › Export › DAWproject. Every Cubase 15 has it, and Cubase Pro and Artist have it from 14.0.20.'**
  String get closedCubase;

  /// No description provided for @closedStudioOne.
  ///
  /// In en, this message translates to:
  /// **'In Studio One, choose Song › Copy External Files, and then File › Convert To › DAWproject File. The Professional edition has it from 6.5.'**
  String get closedStudioOne;

  /// No description provided for @closedDaw.
  ///
  /// In en, this message translates to:
  /// **'Open the .dawproject file here. Tracks, notes, sounds, levels and the settings of most plug-ins come with it.'**
  String get closedDaw;

  /// No description provided for @closedOlder.
  ///
  /// In en, this message translates to:
  /// **'With an older version, export the notes as a MIDI file and every track as a WAV file. Drop the MIDI file on this window and the WAV files on the Playlist.'**
  String get closedOlder;

  /// No description provided for @closedGarageAudio.
  ///
  /// In en, this message translates to:
  /// **'GarageBand itself only writes sound: choose Share › Export Song to Disk. To get the tracks one by one, solo each of them first.'**
  String get closedGarageAudio;

  /// No description provided for @closedGarageNotes.
  ///
  /// In en, this message translates to:
  /// **'For the notes, open the project in Logic Pro, which reads GarageBand projects, and export them there as a MIDI file.'**
  String get closedGarageNotes;

  /// No description provided for @closedLogicNotes.
  ///
  /// In en, this message translates to:
  /// **'In Logic Pro, select everything and choose File › Export › Selection as MIDI File: those are the notes.'**
  String get closedLogicNotes;

  /// No description provided for @closedLogicAudio.
  ///
  /// In en, this message translates to:
  /// **'Choose File › Export › All Tracks as Audio Files: that is the sound.'**
  String get closedLogicAudio;

  /// No description provided for @closedProTools.
  ///
  /// In en, this message translates to:
  /// **'In Pro Tools, export the notes as a MIDI file and every track as an audio file of its own, all from the start of the session.'**
  String get closedProTools;

  /// No description provided for @closedDrop.
  ///
  /// In en, this message translates to:
  /// **'Drop the MIDI file on this window, and the audio files on the Playlist, all at the start of the song.'**
  String get closedDrop;

  /// No description provided for @closedChoose.
  ///
  /// In en, this message translates to:
  /// **'Open the exported file…'**
  String get closedChoose;

  /// No description provided for @formatsTitle.
  ///
  /// In en, this message translates to:
  /// **'Files from other programs'**
  String get formatsTitle;

  /// No description provided for @formatsMenu.
  ///
  /// In en, this message translates to:
  /// **'Supported file formats'**
  String get formatsMenu;

  /// No description provided for @formatsOpen.
  ///
  /// In en, this message translates to:
  /// **'Open as a project'**
  String get formatsOpen;

  /// No description provided for @formatsAdd.
  ///
  /// In en, this message translates to:
  /// **'Are added to the open project'**
  String get formatsAdd;

  /// No description provided for @formatsExport.
  ///
  /// In en, this message translates to:
  /// **'Need an export from their own program'**
  String get formatsExport;

  /// No description provided for @formatsDaw.
  ///
  /// In en, this message translates to:
  /// **'Cubase, Studio One, Bitwig Studio'**
  String get formatsDaw;

  /// No description provided for @formatsPreset.
  ///
  /// In en, this message translates to:
  /// **'FL Studio presets'**
  String get formatsPreset;

  /// No description provided for @formatsScore.
  ///
  /// In en, this message translates to:
  /// **'FL Studio scores'**
  String get formatsScore;

  /// No description provided for @formatsMidi.
  ///
  /// In en, this message translates to:
  /// **'MIDI files'**
  String get formatsMidi;

  /// No description provided for @formatsZip.
  ///
  /// In en, this message translates to:
  /// **'All of these may also lie in a ZIP file, together with their sounds.'**
  String get formatsZip;

  /// No description provided for @formatsNote.
  ///
  /// In en, this message translates to:
  /// **'Use File › Open, or drop the file on this window. Plug-ins play if they are installed here. Instruments and effects that exist only in the other program are replaced by the nearest ones, and a list tells you what changed. The original file stays as it is.'**
  String get formatsNote;

  /// No description provided for @formatsHow.
  ///
  /// In en, this message translates to:
  /// **'Shows how to bring a song over from {program}.'**
  String formatsHow(String program);

  /// No description provided for @guideProjects.
  ///
  /// In en, this message translates to:
  /// **'Bring your own projects'**
  String get guideProjects;

  /// No description provided for @guideProjectsText.
  ///
  /// In en, this message translates to:
  /// **'Songs of FL Studio, FL Studio Mobile, Ableton Live, REAPER and LMMS open right here, and those of Cubase, Studio One and Bitwig through DAWproject.'**
  String get guideProjectsText;

  /// No description provided for @tourMenu.
  ///
  /// In en, this message translates to:
  /// **'Take the tour'**
  String get tourMenu;

  /// No description provided for @tourTitle.
  ///
  /// In en, this message translates to:
  /// **'Tour'**
  String get tourTitle;

  /// No description provided for @tourSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip tour'**
  String get tourSkip;

  /// No description provided for @tourSkipHint.
  ///
  /// In en, this message translates to:
  /// **'Ends the tour. It is always there in the Help menu.'**
  String get tourSkipHint;

  /// No description provided for @tourBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get tourBack;

  /// No description provided for @tourNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get tourNext;

  /// No description provided for @tourBegin.
  ///
  /// In en, this message translates to:
  /// **'Start the tour'**
  String get tourBegin;

  /// No description provided for @tourFinish.
  ///
  /// In en, this message translates to:
  /// **'Start making music'**
  String get tourFinish;

  /// No description provided for @tourHide.
  ///
  /// In en, this message translates to:
  /// **'Don\'t show again'**
  String get tourHide;

  /// No description provided for @tourHideHint.
  ///
  /// In en, this message translates to:
  /// **'The tour stays away when the app starts. It is always there in the Help menu.'**
  String get tourHideHint;

  /// No description provided for @tourStep.
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {count}'**
  String tourStep(String step, String count);

  /// No description provided for @tourWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Edner records 6'**
  String get tourWelcome;

  /// No description provided for @tourWelcomeText.
  ///
  /// In en, this message translates to:
  /// **'A full studio: instruments, a step sequencer, a piano roll, a playlist and a mixer. This short tour shows where everything is, and how to bring in songs you began in another program.'**
  String get tourWelcomeText;

  /// No description provided for @tourWelcomeKeys.
  ///
  /// In en, this message translates to:
  /// **'The arrow keys go back and forth, Esc ends the tour.'**
  String get tourWelcomeKeys;

  /// No description provided for @tourTransport.
  ///
  /// In en, this message translates to:
  /// **'Play, stop, record'**
  String get tourTransport;

  /// No description provided for @tourTransportText.
  ///
  /// In en, this message translates to:
  /// **'The bar on top is always there. PAT plays the pattern you are working on, SONG the whole song. Next to them are the tempo and the position: drag a number to change it.'**
  String get tourTransportText;

  /// No description provided for @tourRack.
  ///
  /// In en, this message translates to:
  /// **'The beat starts here'**
  String get tourRack;

  /// No description provided for @tourRackText.
  ///
  /// In en, this message translates to:
  /// **'Every row is one sound, every square one step. Click squares to turn them on and play: that is a beat. The “Channel” button adds synths, a drum machine, plug-ins and samples.'**
  String get tourRackText;

  /// No description provided for @tourBrowser.
  ///
  /// In en, this message translates to:
  /// **'Your sounds and files'**
  String get tourBrowser;

  /// No description provided for @tourBrowserText.
  ///
  /// In en, this message translates to:
  /// **'Built-in sounds, your own folders, recordings and projects. Click a sound to hear it, then drag it into the Channel Rack or the Playlist.'**
  String get tourBrowserText;

  /// No description provided for @tourPiano.
  ///
  /// In en, this message translates to:
  /// **'Melodies and chords'**
  String get tourPiano;

  /// No description provided for @tourPianoText.
  ///
  /// In en, this message translates to:
  /// **'The notes of the channel selected in the rack. A click adds a note, its right edge sets the length, a right-click deletes it.'**
  String get tourPianoText;

  /// No description provided for @tourPlaylist.
  ///
  /// In en, this message translates to:
  /// **'From patterns to a song'**
  String get tourPlaylist;

  /// No description provided for @tourPlaylistText.
  ///
  /// In en, this message translates to:
  /// **'Time runs to the right. Place patterns, audio files and automation on the tracks, move them around and repeat them until the song stands.'**
  String get tourPlaylistText;

  /// No description provided for @tourMixer.
  ///
  /// In en, this message translates to:
  /// **'Level, space, effects'**
  String get tourMixer;

  /// No description provided for @tourMixerText.
  ///
  /// In en, this message translates to:
  /// **'Every channel goes to an insert of the mixer: its small number in the Channel Rack says which. There it gets its level, its pan and up to ten effects.'**
  String get tourMixerText;

  /// No description provided for @tourNarration.
  ///
  /// In en, this message translates to:
  /// **'A voice that speaks'**
  String get tourNarration;

  /// No description provided for @tourNarrationText.
  ///
  /// In en, this message translates to:
  /// **'Write a text, choose a voice and generate. The takes go to a track of their own, and the music steps back while the voice speaks.'**
  String get tourNarrationText;

  /// No description provided for @tourAssistant.
  ///
  /// In en, this message translates to:
  /// **'Ask for help'**
  String get tourAssistant;

  /// No description provided for @tourAssistantText.
  ///
  /// In en, this message translates to:
  /// **'Enter the key of an AI service in the settings and write what you want: a beat, a bass line, a mix. Everything it makes can be changed and undone.'**
  String get tourAssistantText;

  /// No description provided for @tourProjects.
  ///
  /// In en, this message translates to:
  /// **'Bring your own projects'**
  String get tourProjects;

  /// No description provided for @tourEnd.
  ///
  /// In en, this message translates to:
  /// **'You are ready'**
  String get tourEnd;

  /// No description provided for @tourEndText.
  ///
  /// In en, this message translates to:
  /// **'This bar explains whatever the pointer is on. The quick guide and this tour are in the Help menu.'**
  String get tourEndText;

  /// No description provided for @tourOpenProject.
  ///
  /// In en, this message translates to:
  /// **'Open a project…'**
  String get tourOpenProject;

  /// No description provided for @tourOpenProjectHint.
  ///
  /// In en, this message translates to:
  /// **'Yours, from this app or from another one'**
  String get tourOpenProjectHint;

  /// No description provided for @tourKeyPanel.
  ///
  /// In en, this message translates to:
  /// **'Show or hide this panel'**
  String get tourKeyPanel;

  /// No description provided for @syncTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync'**
  String get syncTitle;

  /// No description provided for @syncMenu.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync…'**
  String get syncMenu;

  /// No description provided for @syncIntro.
  ///
  /// In en, this message translates to:
  /// **'Songs and files stay the same on your devices while the app is open on both. They go straight from one to the other over your own network, encrypted: no account, no cloud.'**
  String get syncIntro;

  /// No description provided for @syncThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get syncThisDevice;

  /// No description provided for @syncPower.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get syncPower;

  /// No description provided for @syncOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get syncOff;

  /// No description provided for @syncOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get syncOn;

  /// No description provided for @syncName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get syncName;

  /// No description provided for @syncNameHint.
  ///
  /// In en, this message translates to:
  /// **'What your other devices call this one'**
  String get syncNameHint;

  /// No description provided for @syncStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get syncStarting;

  /// No description provided for @syncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync could not start: the network does not allow it. The error log has the reason.'**
  String get syncFailed;

  /// No description provided for @syncNoNetwork.
  ///
  /// In en, this message translates to:
  /// **'This device is not on a network.'**
  String get syncNoNetwork;

  /// No description provided for @syncReady.
  ///
  /// In en, this message translates to:
  /// **'Ready at {address}'**
  String syncReady(String address);

  /// No description provided for @syncDevices.
  ///
  /// In en, this message translates to:
  /// **'My devices'**
  String get syncDevices;

  /// No description provided for @syncNoDevices.
  ///
  /// In en, this message translates to:
  /// **'None yet. Add one below.'**
  String get syncNoDevices;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// No description provided for @syncStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get syncStop;

  /// No description provided for @syncForget.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get syncForget;

  /// No description provided for @syncForgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Forget this device?'**
  String get syncForgetTitle;

  /// No description provided for @syncForgetText.
  ///
  /// In en, this message translates to:
  /// **'“{name}” and this device stop keeping each other the same. The files stay on both.'**
  String syncForgetText(String name);

  /// No description provided for @syncStConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get syncStConnecting;

  /// No description provided for @syncStComparing.
  ///
  /// In en, this message translates to:
  /// **'Comparing files…'**
  String get syncStComparing;

  /// No description provided for @syncStReceiving.
  ///
  /// In en, this message translates to:
  /// **'Receiving {file}'**
  String syncStReceiving(String file);

  /// No description provided for @syncStSending.
  ///
  /// In en, this message translates to:
  /// **'Sending {file}'**
  String syncStSending(String file);

  /// No description provided for @syncStSame.
  ///
  /// In en, this message translates to:
  /// **'Everything is the same · {when}'**
  String syncStSame(String when);

  /// No description provided for @syncStNear.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get syncStNear;

  /// No description provided for @syncStAway.
  ///
  /// In en, this message translates to:
  /// **'Not found on this network'**
  String get syncStAway;

  /// No description provided for @syncStAwaySince.
  ///
  /// In en, this message translates to:
  /// **'Not found on this network · last the same {when}'**
  String syncStAwaySince(String when);

  /// No description provided for @syncErrUnreachable.
  ///
  /// In en, this message translates to:
  /// **'No answer. Is the app open there, with sync on, and on the same Wi‑Fi? A firewall can be in the way too.'**
  String get syncErrUnreachable;

  /// No description provided for @syncErrStranger.
  ///
  /// In en, this message translates to:
  /// **'Another device answered at that address, so nothing was sent.'**
  String get syncErrStranger;

  /// No description provided for @syncErrSelf.
  ///
  /// In en, this message translates to:
  /// **'That is the code of this very device. Scan the one on the other screen.'**
  String get syncErrSelf;

  /// No description provided for @syncErrUnpaired.
  ///
  /// In en, this message translates to:
  /// **'It has forgotten this device. Forget it here too and add it again.'**
  String get syncErrUnpaired;

  /// No description provided for @syncErrBusy.
  ///
  /// In en, this message translates to:
  /// **'It is busy right now. It goes on by itself in a moment.'**
  String get syncErrBusy;

  /// No description provided for @syncErrVersion.
  ///
  /// In en, this message translates to:
  /// **'It has another version of the app. Update both.'**
  String get syncErrVersion;

  /// No description provided for @syncErrRefused.
  ///
  /// In en, this message translates to:
  /// **'It said no, or the code is old. Every code is good for one device: use the one on the screen now.'**
  String get syncErrRefused;

  /// No description provided for @syncErrClosed.
  ///
  /// In en, this message translates to:
  /// **'Open “Devices & sync” on the other device first; only then can it be asked.'**
  String get syncErrClosed;

  /// No description provided for @syncErrFailed.
  ///
  /// In en, this message translates to:
  /// **'It broke off. What has arrived stays, and the next time goes on from there.'**
  String get syncErrFailed;

  /// No description provided for @syncProblems.
  ///
  /// In en, this message translates to:
  /// **'Not copied: {count}'**
  String syncProblems(String count);

  /// No description provided for @syncPrHeld.
  ///
  /// In en, this message translates to:
  /// **'open on the other device'**
  String get syncPrHeld;

  /// No description provided for @syncPrChanged.
  ///
  /// In en, this message translates to:
  /// **'changed in the meantime; next time'**
  String get syncPrChanged;

  /// No description provided for @syncPrDamaged.
  ///
  /// In en, this message translates to:
  /// **'arrived damaged; next time'**
  String get syncPrDamaged;

  /// No description provided for @syncPrFailed.
  ///
  /// In en, this message translates to:
  /// **'could not be written ({detail})'**
  String syncPrFailed(String detail);

  /// No description provided for @syncPrPath.
  ///
  /// In en, this message translates to:
  /// **'its folder is switched off there'**
  String get syncPrPath;

  /// No description provided for @syncMore.
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String syncMore(String count);

  /// No description provided for @syncSkipped.
  ///
  /// In en, this message translates to:
  /// **'Left alone: the folder “{folder}” is missing on one of the two. Is a drive not connected?'**
  String syncSkipped(String folder);

  /// No description provided for @syncKeptBoth.
  ///
  /// In en, this message translates to:
  /// **'Changed on both, so both versions were kept: {files}'**
  String syncKeptBoth(String files);

  /// No description provided for @syncNewer.
  ///
  /// In en, this message translates to:
  /// **'There is a newer version of the open song “{name}” on another device.'**
  String syncNewer(String name);

  /// No description provided for @syncNewerLoad.
  ///
  /// In en, this message translates to:
  /// **'Load it'**
  String get syncNewerLoad;

  /// No description provided for @syncNewerUnsaved.
  ///
  /// In en, this message translates to:
  /// **'This song has changes that are not saved. Loading the newer version drops them. If you save first, both versions are kept.'**
  String get syncNewerUnsaved;

  /// No description provided for @syncNewerSave.
  ///
  /// In en, this message translates to:
  /// **'Save and keep both'**
  String get syncNewerSave;

  /// No description provided for @syncNewerDrop.
  ///
  /// In en, this message translates to:
  /// **'Drop my changes'**
  String get syncNewerDrop;

  /// No description provided for @syncAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a device'**
  String get syncAdd;

  /// No description provided for @syncAddText.
  ///
  /// In en, this message translates to:
  /// **'Open “Devices & sync” on the other device and switch it on. A phone scans this code; a computer is found under “Nearby”.'**
  String get syncAddText;

  /// No description provided for @syncAddTextPhone.
  ///
  /// In en, this message translates to:
  /// **'Open “Devices & sync” on the computer, switch it on and scan the code on its screen.'**
  String get syncAddTextPhone;

  /// No description provided for @syncAddOff.
  ///
  /// In en, this message translates to:
  /// **'Switch sync on to add a device.'**
  String get syncAddOff;

  /// No description provided for @syncCode.
  ///
  /// In en, this message translates to:
  /// **'QR code that pairs another device with this one'**
  String get syncCode;

  /// No description provided for @syncShowCode.
  ///
  /// In en, this message translates to:
  /// **'Show my code'**
  String get syncShowCode;

  /// No description provided for @syncHideCode.
  ///
  /// In en, this message translates to:
  /// **'Hide my code'**
  String get syncHideCode;

  /// No description provided for @syncScan.
  ///
  /// In en, this message translates to:
  /// **'Scan a code'**
  String get syncScan;

  /// No description provided for @syncByAddress.
  ///
  /// In en, this message translates to:
  /// **'By address…'**
  String get syncByAddress;

  /// No description provided for @syncAddressTitle.
  ///
  /// In en, this message translates to:
  /// **'Address of the other device'**
  String get syncAddressTitle;

  /// No description provided for @syncAddressBad.
  ///
  /// In en, this message translates to:
  /// **'Like 192.168.1.20, as the other device shows it.'**
  String get syncAddressBad;

  /// No description provided for @syncNearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get syncNearby;

  /// No description provided for @syncLooking.
  ///
  /// In en, this message translates to:
  /// **'Looking for devices on this network…'**
  String get syncLooking;

  /// No description provided for @syncConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get syncConnect;

  /// No description provided for @syncAsking.
  ///
  /// In en, this message translates to:
  /// **'Asking…'**
  String get syncAsking;

  /// No description provided for @syncCompareTitle.
  ///
  /// In en, this message translates to:
  /// **'Is it the same number?'**
  String get syncCompareTitle;

  /// No description provided for @syncCompareText.
  ///
  /// In en, this message translates to:
  /// **'Look at the screen of “{name}”. Connect only when it shows this same number.'**
  String syncCompareText(String name);

  /// No description provided for @syncCompareYes.
  ///
  /// In en, this message translates to:
  /// **'It is the same'**
  String get syncCompareYes;

  /// No description provided for @syncCompareNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get syncCompareNo;

  /// No description provided for @syncConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect to this device?'**
  String get syncConnectTitle;

  /// No description provided for @syncConnectText.
  ///
  /// In en, this message translates to:
  /// **'The link belongs to “{name}”. From then on, the songs and files of both are kept the same. Only do this if it is your own.'**
  String syncConnectText(String name);

  /// No description provided for @syncFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get syncFailedTitle;

  /// No description provided for @syncWhat.
  ///
  /// In en, this message translates to:
  /// **'What is kept the same'**
  String get syncWhat;

  /// No description provided for @syncFoProjects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get syncFoProjects;

  /// No description provided for @syncFoExports.
  ///
  /// In en, this message translates to:
  /// **'Exported songs'**
  String get syncFoExports;

  /// No description provided for @syncFoRecordings.
  ///
  /// In en, this message translates to:
  /// **'Recordings'**
  String get syncFoRecordings;

  /// No description provided for @syncFoShared.
  ///
  /// In en, this message translates to:
  /// **'Shared files (any kind)'**
  String get syncFoShared;

  /// No description provided for @syncFoTemplates.
  ///
  /// In en, this message translates to:
  /// **'Templates'**
  String get syncFoTemplates;

  /// No description provided for @syncFoNarration.
  ///
  /// In en, this message translates to:
  /// **'Narration takes'**
  String get syncFoNarration;

  /// No description provided for @syncFoNarrationHint.
  ///
  /// In en, this message translates to:
  /// **'Projects hold copies of the takes they use, so this is rarely needed.'**
  String get syncFoNarrationHint;

  /// No description provided for @syncRemoves.
  ///
  /// In en, this message translates to:
  /// **'Delete here what is deleted on another device'**
  String get syncRemoves;

  /// No description provided for @syncRemovesHint.
  ///
  /// In en, this message translates to:
  /// **'Deleted files stay in “Older versions” for 30 days. When this is off, they simply stay.'**
  String get syncRemovesHint;

  /// No description provided for @syncAddFiles.
  ///
  /// In en, this message translates to:
  /// **'Add files…'**
  String get syncAddFiles;

  /// No description provided for @syncAddFilesHint.
  ///
  /// In en, this message translates to:
  /// **'Copies any files into the shared folder; they go to all your devices.'**
  String get syncAddFilesHint;

  /// No description provided for @syncAnyFile.
  ///
  /// In en, this message translates to:
  /// **'Any file'**
  String get syncAnyFile;

  /// No description provided for @syncAdded.
  ///
  /// In en, this message translates to:
  /// **'Files added: {count}'**
  String syncAdded(String count);

  /// No description provided for @syncOpenShared.
  ///
  /// In en, this message translates to:
  /// **'Shared folder'**
  String get syncOpenShared;

  /// No description provided for @syncOlder.
  ///
  /// In en, this message translates to:
  /// **'Older versions…'**
  String get syncOlder;

  /// No description provided for @syncOlderTitle.
  ///
  /// In en, this message translates to:
  /// **'Older versions'**
  String get syncOlderTitle;

  /// No description provided for @syncOlderText.
  ///
  /// In en, this message translates to:
  /// **'What another device has replaced or deleted here, kept for 30 days.'**
  String get syncOlderText;

  /// No description provided for @syncOlderNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet.'**
  String get syncOlderNone;

  /// No description provided for @syncRestore.
  ///
  /// In en, this message translates to:
  /// **'Bring back'**
  String get syncRestore;

  /// No description provided for @syncRestoreLabel.
  ///
  /// In en, this message translates to:
  /// **'restored'**
  String get syncRestoreLabel;

  /// No description provided for @syncRestored.
  ///
  /// In en, this message translates to:
  /// **'Back as “{name}”.'**
  String syncRestored(String name);

  /// No description provided for @syncRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'It could not be brought back: {detail}'**
  String syncRestoreFailed(String detail);

  /// No description provided for @syncElsewhere.
  ///
  /// In en, this message translates to:
  /// **'Songs of yours in other folders, which are not synced: {count}'**
  String syncElsewhere(String count);

  /// No description provided for @syncBring.
  ///
  /// In en, this message translates to:
  /// **'Copy them in'**
  String get syncBring;

  /// No description provided for @syncBringHint.
  ///
  /// In en, this message translates to:
  /// **'Copies them into the projects folder. “Open recent” leads to the copies from then on; the originals stay.'**
  String get syncBringHint;

  /// No description provided for @syncWeb.
  ///
  /// In en, this message translates to:
  /// **'A phone without the app'**
  String get syncWeb;

  /// No description provided for @syncWebText.
  ///
  /// In en, this message translates to:
  /// **'Opens a page in the browser of any phone, also an iPhone: listen to songs, save them, and send files here. Whoever has the code can do that, and what goes over this page is not encrypted: use it on your own Wi‑Fi and switch it off afterwards.'**
  String get syncWebText;

  /// No description provided for @syncWebPage.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get syncWebPage;

  /// No description provided for @syncWebCode.
  ///
  /// In en, this message translates to:
  /// **'QR code that opens the page'**
  String get syncWebCode;

  /// No description provided for @syncWebCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy address'**
  String get syncWebCopy;

  /// No description provided for @syncWebCopied.
  ///
  /// In en, this message translates to:
  /// **'Address copied.'**
  String get syncWebCopied;

  /// No description provided for @syncWebFailed.
  ///
  /// In en, this message translates to:
  /// **'The page could not be opened: {detail}'**
  String syncWebFailed(String detail);

  /// No description provided for @syncFirewall.
  ///
  /// In en, this message translates to:
  /// **'When Windows asks whether the app may use the network, allow it for private networks.'**
  String get syncFirewall;

  /// No description provided for @syncNewsDone.
  ///
  /// In en, this message translates to:
  /// **'{name}: {received} received, {sent} sent.'**
  String syncNewsDone(String name, String received, String sent);

  /// No description provided for @syncNewsPaired.
  ///
  /// In en, this message translates to:
  /// **'Connected to {name}.'**
  String syncNewsPaired(String name);

  /// No description provided for @syncNewsUpload.
  ///
  /// In en, this message translates to:
  /// **'{file} has arrived from the page.'**
  String syncNewsUpload(String file);

  /// No description provided for @syncBarOn.
  ///
  /// In en, this message translates to:
  /// **'SYNC'**
  String get syncBarOn;

  /// No description provided for @syncBarHint.
  ///
  /// In en, this message translates to:
  /// **'Devices & sync: click for the list of your devices'**
  String get syncBarHint;

  /// No description provided for @syncBarWeb.
  ///
  /// In en, this message translates to:
  /// **'PAGE'**
  String get syncBarWeb;

  /// No description provided for @webIntro.
  ///
  /// In en, this message translates to:
  /// **'From {name}. Listen, save, or send something there.'**
  String webIntro(String name);

  /// No description provided for @webSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get webSongs;

  /// No description provided for @webEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet.'**
  String get webEmpty;

  /// No description provided for @webSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get webSave;

  /// No description provided for @webSend.
  ///
  /// In en, this message translates to:
  /// **'Send files'**
  String get webSend;

  /// No description provided for @webSendHint.
  ///
  /// In en, this message translates to:
  /// **'Recordings, songs, lyrics: anything.'**
  String get webSendHint;

  /// No description provided for @webSending.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get webSending;

  /// No description provided for @webSent.
  ///
  /// In en, this message translates to:
  /// **'Sent.'**
  String get webSent;

  /// No description provided for @webFailed.
  ///
  /// In en, this message translates to:
  /// **'That did not work. Is the page still open on the computer?'**
  String get webFailed;

  /// No description provided for @scanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan the code'**
  String get scanTitle;

  /// No description provided for @scanText.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the code on the other screen.'**
  String get scanText;

  /// No description provided for @scanOther.
  ///
  /// In en, this message translates to:
  /// **'This is not a code from Edner records 6.'**
  String get scanOther;

  /// No description provided for @scanNoCamera.
  ///
  /// In en, this message translates to:
  /// **'The camera could not be opened. Allow it in the settings of the phone, or connect under “Nearby”.'**
  String get scanNoCamera;

  /// No description provided for @phoneSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get phoneSongs;

  /// No description provided for @phoneDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get phoneDevices;

  /// No description provided for @phoneOptions.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get phoneOptions;

  /// No description provided for @phoneEmpty.
  ///
  /// In en, this message translates to:
  /// **'No songs yet. Connect your computer under “Devices”, and everything you made there comes here. Or make one in the studio.'**
  String get phoneEmpty;

  /// No description provided for @phoneConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect a device'**
  String get phoneConnect;

  /// No description provided for @phoneProjects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get phoneProjects;

  /// No description provided for @phoneAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get phoneAudio;

  /// No description provided for @phoneOther.
  ///
  /// In en, this message translates to:
  /// **'Other files'**
  String get phoneOther;

  /// No description provided for @phonePlay.
  ///
  /// In en, this message translates to:
  /// **'Play {name}'**
  String phonePlay(String name);

  /// No description provided for @phonePause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get phonePause;

  /// No description provided for @phoneStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get phoneStudio;

  /// No description provided for @phoneNew.
  ///
  /// In en, this message translates to:
  /// **'New song'**
  String get phoneNew;

  /// No description provided for @phoneOpenStudio.
  ///
  /// In en, this message translates to:
  /// **'Open in the studio'**
  String get phoneOpenStudio;

  /// No description provided for @phoneStudioNote.
  ///
  /// In en, this message translates to:
  /// **'The studio is made for a large screen and a mouse. On a phone it is small: good for a change, not for a whole song.'**
  String get phoneStudioNote;

  /// No description provided for @phoneShare.
  ///
  /// In en, this message translates to:
  /// **'Share…'**
  String get phoneShare;

  /// No description provided for @phoneShareFailed.
  ///
  /// In en, this message translates to:
  /// **'No app here takes this file.'**
  String get phoneShareFailed;

  /// No description provided for @phoneDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get phoneDelete;

  /// No description provided for @phoneDeleteText.
  ///
  /// In en, this message translates to:
  /// **'“{name}” goes to “Older versions” on this device for 30 days. On your other devices it stays, unless they delete along.'**
  String phoneDeleteText(String name);

  /// No description provided for @phonePlayFailed.
  ///
  /// In en, this message translates to:
  /// **'It cannot be played: {detail}'**
  String phonePlayFailed(String detail);

  /// No description provided for @phoneLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get phoneLibrary;

  /// No description provided for @phoneSaveName.
  ///
  /// In en, this message translates to:
  /// **'Name of the song'**
  String get phoneSaveName;

  /// No description provided for @phoneMoreFor.
  ///
  /// In en, this message translates to:
  /// **'More for {name}'**
  String phoneMoreFor(String name);

  /// No description provided for @phoneSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get phoneSearch;

  /// No description provided for @histDuplicateSection.
  ///
  /// In en, this message translates to:
  /// **'Duplicate section'**
  String get histDuplicateSection;

  /// No description provided for @histCopySection.
  ///
  /// In en, this message translates to:
  /// **'Copy section'**
  String get histCopySection;

  /// No description provided for @histMoveSection.
  ///
  /// In en, this message translates to:
  /// **'Move section'**
  String get histMoveSection;

  /// No description provided for @histDeleteSection.
  ///
  /// In en, this message translates to:
  /// **'Delete section'**
  String get histDeleteSection;

  /// No description provided for @histAddChord.
  ///
  /// In en, this message translates to:
  /// **'Add chord'**
  String get histAddChord;

  /// No description provided for @histSetChords.
  ///
  /// In en, this message translates to:
  /// **'Set chords'**
  String get histSetChords;

  /// No description provided for @histEditChord.
  ///
  /// In en, this message translates to:
  /// **'Edit chord'**
  String get histEditChord;

  /// No description provided for @histDeleteChord.
  ///
  /// In en, this message translates to:
  /// **'Delete chord'**
  String get histDeleteChord;

  /// No description provided for @histAddLyric.
  ///
  /// In en, this message translates to:
  /// **'Add lyrics'**
  String get histAddLyric;

  /// No description provided for @histEditLyric.
  ///
  /// In en, this message translates to:
  /// **'Edit lyrics'**
  String get histEditLyric;

  /// No description provided for @histDeleteLyric.
  ///
  /// In en, this message translates to:
  /// **'Delete lyrics'**
  String get histDeleteLyric;

  /// No description provided for @histAddComment.
  ///
  /// In en, this message translates to:
  /// **'Add comment'**
  String get histAddComment;

  /// No description provided for @histEditComment.
  ///
  /// In en, this message translates to:
  /// **'Edit comment'**
  String get histEditComment;

  /// No description provided for @histDeleteComment.
  ///
  /// In en, this message translates to:
  /// **'Delete comment'**
  String get histDeleteComment;

  /// No description provided for @plSectionDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate section'**
  String get plSectionDuplicate;

  /// No description provided for @plSectionCopyToEnd.
  ///
  /// In en, this message translates to:
  /// **'Copy section to the end'**
  String get plSectionCopyToEnd;

  /// No description provided for @plSectionMoveBefore.
  ///
  /// In en, this message translates to:
  /// **'Move section before'**
  String get plSectionMoveBefore;

  /// No description provided for @plSectionMoveToEnd.
  ///
  /// In en, this message translates to:
  /// **'Move section to the end'**
  String get plSectionMoveToEnd;

  /// No description provided for @plSectionCopyBefore.
  ///
  /// In en, this message translates to:
  /// **'Copy section before'**
  String get plSectionCopyBefore;

  /// No description provided for @plSectionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete section'**
  String get plSectionDelete;

  /// No description provided for @plSectionLoop.
  ///
  /// In en, this message translates to:
  /// **'Loop this section'**
  String get plSectionLoop;

  /// No description provided for @plSectionMenuHint.
  ///
  /// In en, this message translates to:
  /// **'A section runs from its marker to the next one. Moving or copying it takes every track, automation, chord, lyric and comment inside it.'**
  String get plSectionMenuHint;

  /// No description provided for @plLanes.
  ///
  /// In en, this message translates to:
  /// **'Lanes'**
  String get plLanes;

  /// No description provided for @plLanesHint.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the chord track, the lyrics track and comments'**
  String get plLanesHint;

  /// No description provided for @laneChords.
  ///
  /// In en, this message translates to:
  /// **'Chords'**
  String get laneChords;

  /// No description provided for @laneLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get laneLyrics;

  /// No description provided for @laneComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get laneComments;

  /// No description provided for @laneHint.
  ///
  /// In en, this message translates to:
  /// **'Double-click to add, drag to move, right-click for more'**
  String get laneHint;

  /// No description provided for @chordAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Chord'**
  String get chordAddTitle;

  /// No description provided for @chordAddHelp.
  ///
  /// In en, this message translates to:
  /// **'A chord symbol, for example Am7, F#, Bbmaj7, Dsus4 or C/E'**
  String get chordAddHelp;

  /// No description provided for @chordInvalid.
  ///
  /// In en, this message translates to:
  /// **'\"{text}\" is not a chord this app knows.'**
  String chordInvalid(String text);

  /// No description provided for @chordEdit.
  ///
  /// In en, this message translates to:
  /// **'Change chord…'**
  String get chordEdit;

  /// No description provided for @chordDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete chord'**
  String get chordDelete;

  /// No description provided for @chordClear.
  ///
  /// In en, this message translates to:
  /// **'Clear the chord track'**
  String get chordClear;

  /// No description provided for @lyricAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get lyricAddTitle;

  /// No description provided for @lyricEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit lyrics…'**
  String get lyricEdit;

  /// No description provided for @lyricDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete lyrics'**
  String get lyricDelete;

  /// No description provided for @commentAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get commentAddTitle;

  /// No description provided for @commentEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit comment…'**
  String get commentEdit;

  /// No description provided for @commentReply.
  ///
  /// In en, this message translates to:
  /// **'Reply…'**
  String get commentReply;

  /// No description provided for @commentResolve.
  ///
  /// In en, this message translates to:
  /// **'Mark as done'**
  String get commentResolve;

  /// No description provided for @commentReopen.
  ///
  /// In en, this message translates to:
  /// **'Open again'**
  String get commentReopen;

  /// No description provided for @commentDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete comment'**
  String get commentDelete;

  /// No description provided for @commentBy.
  ///
  /// In en, this message translates to:
  /// **'{author}: {text}'**
  String commentBy(String author, String text);

  /// No description provided for @laneAddChordHere.
  ///
  /// In en, this message translates to:
  /// **'Add chord here…'**
  String get laneAddChordHere;

  /// No description provided for @laneAddLyricHere.
  ///
  /// In en, this message translates to:
  /// **'Add lyrics here…'**
  String get laneAddLyricHere;

  /// No description provided for @laneAddCommentHere.
  ///
  /// In en, this message translates to:
  /// **'Add comment here…'**
  String get laneAddCommentHere;

  /// No description provided for @histRestoreVersion.
  ///
  /// In en, this message translates to:
  /// **'Restore version'**
  String get histRestoreVersion;

  /// No description provided for @versionRestored.
  ///
  /// In en, this message translates to:
  /// **'The version is back. Undo takes the change back; later versions stay in the history.'**
  String get versionRestored;

  /// No description provided for @versionSuffix.
  ///
  /// In en, this message translates to:
  /// **'(older version)'**
  String get versionSuffix;

  /// No description provided for @versionTitle.
  ///
  /// In en, this message translates to:
  /// **'Version history'**
  String get versionTitle;

  /// No description provided for @menuVersionHistory.
  ///
  /// In en, this message translates to:
  /// **'Version history…'**
  String get menuVersionHistory;

  /// No description provided for @versionIntro.
  ///
  /// In en, this message translates to:
  /// **'A version is kept at every save and every few minutes while you work. Listen to one, bring it back, or save it as a new project. Nothing later is deleted.'**
  String get versionIntro;

  /// No description provided for @versionUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This version could not be read.'**
  String get versionUnreadable;

  /// No description provided for @versionToday.
  ///
  /// In en, this message translates to:
  /// **'Today {time}'**
  String versionToday(String time);

  /// No description provided for @versionYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {time}'**
  String versionYesterday(String time);

  /// No description provided for @versionKindSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get versionKindSaved;

  /// No description provided for @versionKindAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get versionKindAuto;

  /// No description provided for @versionKindRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored'**
  String get versionKindRestored;

  /// No description provided for @versionListen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get versionListen;

  /// No description provided for @versionStop.
  ///
  /// In en, this message translates to:
  /// **'Stop listening'**
  String get versionStop;

  /// No description provided for @versionRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get versionRestore;

  /// No description provided for @versionSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save as new project…'**
  String get versionSaveAs;

  /// No description provided for @versionNone.
  ///
  /// In en, this message translates to:
  /// **'No versions yet.'**
  String get versionNone;

  /// No description provided for @versionSummary.
  ///
  /// In en, this message translates to:
  /// **'{bars} bars · {tracks} tracks · {channels} channels'**
  String versionSummary(int bars, int tracks, int channels);

  /// No description provided for @menuSetlists.
  ///
  /// In en, this message translates to:
  /// **'Setlists…'**
  String get menuSetlists;

  /// No description provided for @menuNextSong.
  ///
  /// In en, this message translates to:
  /// **'Next song in the setlist'**
  String get menuNextSong;

  /// No description provided for @menuPreviousSong.
  ///
  /// In en, this message translates to:
  /// **'Previous song in the setlist'**
  String get menuPreviousSong;

  /// No description provided for @setlistTitle.
  ///
  /// In en, this message translates to:
  /// **'Setlists'**
  String get setlistTitle;

  /// No description provided for @setlistIntro.
  ///
  /// In en, this message translates to:
  /// **'Songs in the order you play them, for rehearsing or a show. Open a song here; File › Next song goes on through the list.'**
  String get setlistIntro;

  /// No description provided for @setlistNew.
  ///
  /// In en, this message translates to:
  /// **'New setlist'**
  String get setlistNew;

  /// No description provided for @setlistDefaultName.
  ///
  /// In en, this message translates to:
  /// **'My setlist'**
  String get setlistDefaultName;

  /// No description provided for @setlistRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get setlistRename;

  /// No description provided for @setlistDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get setlistDelete;

  /// No description provided for @setlistDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete the setlist \"{name}\"? The songs themselves stay.'**
  String setlistDeleteMessage(String name);

  /// No description provided for @setlistNone.
  ///
  /// In en, this message translates to:
  /// **'No setlists yet.'**
  String get setlistNone;

  /// No description provided for @setlistEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add the projects of your songs.'**
  String get setlistEmpty;

  /// No description provided for @setlistAddSongs.
  ///
  /// In en, this message translates to:
  /// **'Add songs…'**
  String get setlistAddSongs;

  /// No description provided for @setlistRemoveSong.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get setlistRemoveSong;

  /// No description provided for @setlistUp.
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get setlistUp;

  /// No description provided for @setlistDown.
  ///
  /// In en, this message translates to:
  /// **'Down'**
  String get setlistDown;

  /// No description provided for @setlistNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes…'**
  String get setlistNotes;

  /// No description provided for @setlistOpenSong.
  ///
  /// In en, this message translates to:
  /// **'Open song'**
  String get setlistOpenSong;

  /// No description provided for @setlistExport.
  ///
  /// In en, this message translates to:
  /// **'Export the setlist…'**
  String get setlistExport;

  /// No description provided for @setlistMissing.
  ///
  /// In en, this message translates to:
  /// **'The file is not there.'**
  String get setlistMissing;

  /// No description provided for @setlistSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} songs · {time}'**
  String setlistSummary(int count, String time);

  /// No description provided for @setlistExporting.
  ///
  /// In en, this message translates to:
  /// **'Exporting {n} of {count}: {title}'**
  String setlistExporting(int n, int count, String title);

  /// No description provided for @setlistExported.
  ///
  /// In en, this message translates to:
  /// **'{count} songs exported, one file each.'**
  String setlistExported(int count);

  /// No description provided for @setlistExportedAll.
  ///
  /// In en, this message translates to:
  /// **'{count} songs exported, one file each and all of them in {combined}.'**
  String setlistExportedAll(int count, String combined);

  /// No description provided for @setlistExportFailed.
  ///
  /// In en, this message translates to:
  /// **'These songs could not be exported: {names}'**
  String setlistExportFailed(String names);

  /// No description provided for @menuExportDawProject.
  ///
  /// In en, this message translates to:
  /// **'Export for other programs (DAWproject)…'**
  String get menuExportDawProject;

  /// No description provided for @dawExporting.
  ///
  /// In en, this message translates to:
  /// **'Writing the DAWproject file…'**
  String get dawExporting;

  /// No description provided for @dawExportFailed.
  ///
  /// In en, this message translates to:
  /// **'The DAWproject file could not be written'**
  String get dawExportFailed;

  /// No description provided for @dawExported.
  ///
  /// In en, this message translates to:
  /// **'{name} is ready'**
  String dawExported(String name);

  /// No description provided for @dawExportedBody.
  ///
  /// In en, this message translates to:
  /// **'Open it in Bitwig Studio, Studio One, Cubase or another program that reads DAWproject. Notes, audio clips, markers, tempo, levels and pan go over.'**
  String get dawExportedBody;

  /// No description provided for @dawNoteInstruments.
  ///
  /// In en, this message translates to:
  /// **'The instruments of Edner records 6 stay here: the tracks arrive with their notes, and you choose instruments in the other program. Export audio stems as well to keep the sound.'**
  String get dawNoteInstruments;

  /// No description provided for @dawNoteEffects.
  ///
  /// In en, this message translates to:
  /// **'Effects in the mixer are not part of the file.'**
  String get dawNoteEffects;

  /// No description provided for @dawNoteAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation clips are not part of the file.'**
  String get dawNoteAutomation;

  /// No description provided for @dawNotePattern.
  ///
  /// In en, this message translates to:
  /// **'Nothing is on the playlist: place your patterns there to take them over.'**
  String get dawNotePattern;

  /// No description provided for @dawNoteBuiltin.
  ///
  /// In en, this message translates to:
  /// **'The built-in sound \"{name}\" on the playlist was left out (only files go over).'**
  String dawNoteBuiltin(String name);

  /// No description provided for @dawNotePitch.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\": the pitch shift was left out.'**
  String dawNotePitch(String name);

  /// No description provided for @dawNoteGain.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\": the clip gain was left out.'**
  String dawNoteGain(String name);

  /// No description provided for @dawNoteMissing.
  ///
  /// In en, this message translates to:
  /// **'Sounds that were not found: {names}'**
  String dawNoteMissing(String names);

  /// No description provided for @histComp.
  ///
  /// In en, this message translates to:
  /// **'Comp takes'**
  String get histComp;

  /// No description provided for @plTrackTakes.
  ///
  /// In en, this message translates to:
  /// **'Takes and comping…'**
  String get plTrackTakes;

  /// No description provided for @compTitle.
  ///
  /// In en, this message translates to:
  /// **'Takes: {track}'**
  String compTitle(String track);

  /// No description provided for @compIntro.
  ///
  /// In en, this message translates to:
  /// **'Every recording over this track is a lane. Drag across a lane to hear that take there; click a lane to use it for the part under the mouse. The top row shows what plays.'**
  String get compIntro;

  /// No description provided for @compNone.
  ///
  /// In en, this message translates to:
  /// **'This track has no recordings yet. Arm its insert in the mixer and record in song mode; each pass becomes a take.'**
  String get compNone;

  /// No description provided for @compResult.
  ///
  /// In en, this message translates to:
  /// **'Comp'**
  String get compResult;

  /// No description provided for @compPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get compPlay;

  /// No description provided for @compStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get compStop;

  /// No description provided for @presetCatBass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get presetCatBass;

  /// No description provided for @presetCatLead.
  ///
  /// In en, this message translates to:
  /// **'Lead'**
  String get presetCatLead;

  /// No description provided for @presetCatPad.
  ///
  /// In en, this message translates to:
  /// **'Pad'**
  String get presetCatPad;

  /// No description provided for @presetCatKeys.
  ///
  /// In en, this message translates to:
  /// **'Keys'**
  String get presetCatKeys;

  /// No description provided for @presetCatPluck.
  ///
  /// In en, this message translates to:
  /// **'Pluck'**
  String get presetCatPluck;

  /// No description provided for @presetCatBrass.
  ///
  /// In en, this message translates to:
  /// **'Brass'**
  String get presetCatBrass;

  /// No description provided for @presetCatStrings.
  ///
  /// In en, this message translates to:
  /// **'Strings'**
  String get presetCatStrings;

  /// No description provided for @presetCatBells.
  ///
  /// In en, this message translates to:
  /// **'Bells'**
  String get presetCatBells;

  /// No description provided for @presetCatOrganMenu.
  ///
  /// In en, this message translates to:
  /// **'Organ'**
  String get presetCatOrganMenu;

  /// No description provided for @presetCatArp.
  ///
  /// In en, this message translates to:
  /// **'Arp'**
  String get presetCatArp;

  /// No description provided for @presetCatPercussion.
  ///
  /// In en, this message translates to:
  /// **'Percussion'**
  String get presetCatPercussion;

  /// No description provided for @presetCatFx.
  ///
  /// In en, this message translates to:
  /// **'Effects'**
  String get presetCatFx;

  /// No description provided for @presetInit.
  ///
  /// In en, this message translates to:
  /// **'Init (blank)'**
  String get presetInit;

  /// No description provided for @genMenu.
  ///
  /// In en, this message translates to:
  /// **'Generate a part or sample…'**
  String get genMenu;

  /// No description provided for @genTitle.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get genTitle;

  /// No description provided for @genModePart.
  ///
  /// In en, this message translates to:
  /// **'Part'**
  String get genModePart;

  /// No description provided for @genModeSample.
  ///
  /// In en, this message translates to:
  /// **'Sample'**
  String get genModeSample;

  /// No description provided for @genIntroPart.
  ///
  /// In en, this message translates to:
  /// **'Writes a drum, bass, chord, melody or pad part in the song\'s key, tempo and chords. Made on this computer, no model needed.'**
  String get genIntroPart;

  /// No description provided for @genIntroSample.
  ///
  /// In en, this message translates to:
  /// **'Makes a one-shot or a loop from a description, in the song\'s key and tempo, with our synths and drums. A MIDI file is saved beside it.'**
  String get genIntroSample;

  /// No description provided for @genPromptHint.
  ///
  /// In en, this message translates to:
  /// **'Describe it: a busy funk bass, a calm hip-hop beat…'**
  String get genPromptHint;

  /// No description provided for @genPromptRead.
  ///
  /// In en, this message translates to:
  /// **'Use the description'**
  String get genPromptRead;

  /// No description provided for @genRole.
  ///
  /// In en, this message translates to:
  /// **'Instrument'**
  String get genRole;

  /// No description provided for @genRoleDrums.
  ///
  /// In en, this message translates to:
  /// **'Drums'**
  String get genRoleDrums;

  /// No description provided for @genRoleBass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get genRoleBass;

  /// No description provided for @genRoleChords.
  ///
  /// In en, this message translates to:
  /// **'Chords'**
  String get genRoleChords;

  /// No description provided for @genRoleMelody.
  ///
  /// In en, this message translates to:
  /// **'Melody'**
  String get genRoleMelody;

  /// No description provided for @genRolePad.
  ///
  /// In en, this message translates to:
  /// **'Pad'**
  String get genRolePad;

  /// No description provided for @genStyle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get genStyle;

  /// No description provided for @genMatch.
  ///
  /// In en, this message translates to:
  /// **'Match the song'**
  String get genMatch;

  /// No description provided for @genMatchHint.
  ///
  /// In en, this message translates to:
  /// **'Picks the instrument the song lacks, a style for its tempo, and its key and energy.'**
  String get genMatchHint;

  /// No description provided for @genKey.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get genKey;

  /// No description provided for @genKeyDetected.
  ///
  /// In en, this message translates to:
  /// **'Found in the song: {key}'**
  String genKeyDetected(String key);

  /// No description provided for @genKeyGuess.
  ///
  /// In en, this message translates to:
  /// **'The song has no notes yet: pick a key.'**
  String get genKeyGuess;

  /// No description provided for @genEnergy.
  ///
  /// In en, this message translates to:
  /// **'Energy'**
  String get genEnergy;

  /// No description provided for @genCalm.
  ///
  /// In en, this message translates to:
  /// **'Calm'**
  String get genCalm;

  /// No description provided for @genMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get genMedium;

  /// No description provided for @genBusy.
  ///
  /// In en, this message translates to:
  /// **'Busy'**
  String get genBusy;

  /// No description provided for @genRegister.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get genRegister;

  /// No description provided for @genLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get genLow;

  /// No description provided for @genMid.
  ///
  /// In en, this message translates to:
  /// **'Middle'**
  String get genMid;

  /// No description provided for @genHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get genHigh;

  /// No description provided for @genRange.
  ///
  /// In en, this message translates to:
  /// **'Where'**
  String get genRange;

  /// No description provided for @genRangeLoop.
  ///
  /// In en, this message translates to:
  /// **'Loop range'**
  String get genRangeLoop;

  /// No description provided for @genRangeSection.
  ///
  /// In en, this message translates to:
  /// **'Section: {name}'**
  String genRangeSection(String name);

  /// No description provided for @genRangeSong.
  ///
  /// In en, this message translates to:
  /// **'Whole song'**
  String get genRangeSong;

  /// No description provided for @genRangeBars.
  ///
  /// In en, this message translates to:
  /// **'{n} bars from the play position'**
  String genRangeBars(int n);

  /// No description provided for @genTarget.
  ///
  /// In en, this message translates to:
  /// **'Onto'**
  String get genTarget;

  /// No description provided for @genTargetNew.
  ///
  /// In en, this message translates to:
  /// **'A new track'**
  String get genTargetNew;

  /// No description provided for @genTargetReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace on {track}'**
  String genTargetReplace(String track);

  /// No description provided for @genOutput.
  ///
  /// In en, this message translates to:
  /// **'As'**
  String get genOutput;

  /// No description provided for @genOutputNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes (MIDI)'**
  String get genOutputNotes;

  /// No description provided for @genOutputAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get genOutputAudio;

  /// No description provided for @genWriteChords.
  ///
  /// In en, this message translates to:
  /// **'Write the chords into the chord track'**
  String get genWriteChords;

  /// No description provided for @genGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get genGenerate;

  /// No description provided for @genAgain.
  ///
  /// In en, this message translates to:
  /// **'Another take'**
  String get genAgain;

  /// No description provided for @genWorking.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get genWorking;

  /// No description provided for @genDonePart.
  ///
  /// In en, this message translates to:
  /// **'Added: {name}, {bars} bars. Undo takes it away.'**
  String genDonePart(String name, int bars);

  /// No description provided for @genNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing to play in that range.'**
  String get genNothing;

  /// No description provided for @genFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not make it: {error}'**
  String genFailed(String error);

  /// No description provided for @genKind.
  ///
  /// In en, this message translates to:
  /// **'Kind'**
  String get genKind;

  /// No description provided for @genOneShot.
  ///
  /// In en, this message translates to:
  /// **'One-shot'**
  String get genOneShot;

  /// No description provided for @genLoop.
  ///
  /// In en, this message translates to:
  /// **'Loop'**
  String get genLoop;

  /// No description provided for @genBars.
  ///
  /// In en, this message translates to:
  /// **'Bars'**
  String get genBars;

  /// No description provided for @genSound.
  ///
  /// In en, this message translates to:
  /// **'Sound: {name}'**
  String genSound(String name);

  /// No description provided for @genMakeSample.
  ///
  /// In en, this message translates to:
  /// **'Make the sample'**
  String get genMakeSample;

  /// No description provided for @genListen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get genListen;

  /// No description provided for @genAddToSong.
  ///
  /// In en, this message translates to:
  /// **'Add to the song'**
  String get genAddToSong;

  /// No description provided for @genShowFile.
  ///
  /// In en, this message translates to:
  /// **'Show the file'**
  String get genShowFile;

  /// No description provided for @genSampleSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {name} (WAV and MIDI).'**
  String genSampleSaved(String name);

  /// No description provided for @genTempoNote.
  ///
  /// In en, this message translates to:
  /// **'Tempo {bpm} BPM, from the song.'**
  String genTempoNote(String bpm);

  /// No description provided for @histGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get histGenerate;

  /// No description provided for @menuTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get menuTools;

  /// No description provided for @mixMenu.
  ///
  /// In en, this message translates to:
  /// **'Mix and master…'**
  String get mixMenu;

  /// No description provided for @mixTitle.
  ///
  /// In en, this message translates to:
  /// **'Mix and master'**
  String get mixTitle;

  /// No description provided for @mixIntro.
  ///
  /// In en, this message translates to:
  /// **'Auto-mix gives every part its own insert, EQ, compression, space and a measured level. Mastering puts a finishing chain on the master and drives it to a loudness target. Both are one undo step, and the effects stay editable.'**
  String get mixIntro;

  /// No description provided for @mixAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto-mix'**
  String get mixAuto;

  /// No description provided for @mixStyle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get mixStyle;

  /// No description provided for @mixRun.
  ///
  /// In en, this message translates to:
  /// **'Mix the song'**
  String get mixRun;

  /// No description provided for @mixReverbBus.
  ///
  /// In en, this message translates to:
  /// **'Auto reverb'**
  String get mixReverbBus;

  /// No description provided for @mixDelayBus.
  ///
  /// In en, this message translates to:
  /// **'Auto delay'**
  String get mixDelayBus;

  /// No description provided for @mixDone.
  ///
  /// In en, this message translates to:
  /// **'Mixed {count} inserts.'**
  String mixDone(int count);

  /// No description provided for @mixNotMeasured.
  ///
  /// In en, this message translates to:
  /// **'The levels could not be measured (no audio engine); routing, EQ, compression and sends were set.'**
  String get mixNotMeasured;

  /// No description provided for @mixLine.
  ///
  /// In en, this message translates to:
  /// **'{name} ({role}): {measured} → {target} LUFS'**
  String mixLine(String name, String role, String measured, String target);

  /// No description provided for @mixRoleKick.
  ///
  /// In en, this message translates to:
  /// **'kick'**
  String get mixRoleKick;

  /// No description provided for @mixRoleSnare.
  ///
  /// In en, this message translates to:
  /// **'snare'**
  String get mixRoleSnare;

  /// No description provided for @mixRoleHats.
  ///
  /// In en, this message translates to:
  /// **'hats'**
  String get mixRoleHats;

  /// No description provided for @mixRolePerc.
  ///
  /// In en, this message translates to:
  /// **'percussion'**
  String get mixRolePerc;

  /// No description provided for @mixRoleDrums.
  ///
  /// In en, this message translates to:
  /// **'drums'**
  String get mixRoleDrums;

  /// No description provided for @mixRoleBass.
  ///
  /// In en, this message translates to:
  /// **'bass'**
  String get mixRoleBass;

  /// No description provided for @mixRoleKeys.
  ///
  /// In en, this message translates to:
  /// **'keys'**
  String get mixRoleKeys;

  /// No description provided for @mixRolePad.
  ///
  /// In en, this message translates to:
  /// **'pad'**
  String get mixRolePad;

  /// No description provided for @mixRoleLead.
  ///
  /// In en, this message translates to:
  /// **'lead'**
  String get mixRoleLead;

  /// No description provided for @mixRoleVocal.
  ///
  /// In en, this message translates to:
  /// **'vocal'**
  String get mixRoleVocal;

  /// No description provided for @mixRoleAudio.
  ///
  /// In en, this message translates to:
  /// **'audio'**
  String get mixRoleAudio;

  /// No description provided for @masterTitle.
  ///
  /// In en, this message translates to:
  /// **'One-click mastering'**
  String get masterTitle;

  /// No description provided for @masterStyle.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get masterStyle;

  /// No description provided for @masterTarget.
  ///
  /// In en, this message translates to:
  /// **'Loudness'**
  String get masterTarget;

  /// No description provided for @masterTargetStreaming.
  ///
  /// In en, this message translates to:
  /// **'Streaming (−14 LUFS)'**
  String get masterTargetStreaming;

  /// No description provided for @masterTargetLoud.
  ///
  /// In en, this message translates to:
  /// **'Loud (−10 LUFS)'**
  String get masterTargetLoud;

  /// No description provided for @masterTargetClub.
  ///
  /// In en, this message translates to:
  /// **'Club (−8 LUFS)'**
  String get masterTargetClub;

  /// No description provided for @masterTargetPodcast.
  ///
  /// In en, this message translates to:
  /// **'Podcast (−16 LUFS)'**
  String get masterTargetPodcast;

  /// No description provided for @masterTargetDynamic.
  ///
  /// In en, this message translates to:
  /// **'Dynamic (−18 LUFS)'**
  String get masterTargetDynamic;

  /// No description provided for @masterRun.
  ///
  /// In en, this message translates to:
  /// **'Master the song'**
  String get masterRun;

  /// No description provided for @masterDone.
  ///
  /// In en, this message translates to:
  /// **'Mastered: {lufs} LUFS, true peak {peak} dBTP.'**
  String masterDone(String lufs, String peak);

  /// No description provided for @masterNoRoom.
  ///
  /// In en, this message translates to:
  /// **'The master needs four free effect slots in a row.'**
  String get masterNoRoom;

  /// No description provided for @masterSilent.
  ///
  /// In en, this message translates to:
  /// **'The song is silent: there is nothing to master.'**
  String get masterSilent;

  /// No description provided for @mixWorking.
  ///
  /// In en, this message translates to:
  /// **'Rendering and measuring…'**
  String get mixWorking;

  /// No description provided for @histAutoMix.
  ///
  /// In en, this message translates to:
  /// **'Auto-mix'**
  String get histAutoMix;

  /// No description provided for @histMaster.
  ///
  /// In en, this message translates to:
  /// **'Mastering'**
  String get histMaster;

  /// No description provided for @autoMixNothing.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to mix yet: no channel has notes and no track has audio.'**
  String get autoMixNothing;

  /// No description provided for @toolsMenu.
  ///
  /// In en, this message translates to:
  /// **'Audio tools…'**
  String get toolsMenu;

  /// No description provided for @toolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio tools'**
  String get toolsTitle;

  /// No description provided for @toolsWorking.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get toolsWorking;

  /// No description provided for @toolsAnalyzing.
  ///
  /// In en, this message translates to:
  /// **'Listening for tempo, key and chords…'**
  String get toolsAnalyzing;

  /// No description provided for @toolsListening.
  ///
  /// In en, this message translates to:
  /// **'Writing down the notes…'**
  String get toolsListening;

  /// No description provided for @toolsSeparating.
  ///
  /// In en, this message translates to:
  /// **'Separating…'**
  String get toolsSeparating;

  /// No description provided for @toolsAnalysis.
  ///
  /// In en, this message translates to:
  /// **'What is in it'**
  String get toolsAnalysis;

  /// No description provided for @toolsTempo.
  ///
  /// In en, this message translates to:
  /// **'Tempo'**
  String get toolsTempo;

  /// No description provided for @toolsNoPulse.
  ///
  /// In en, this message translates to:
  /// **'No steady beat'**
  String get toolsNoPulse;

  /// No description provided for @toolsOrKey.
  ///
  /// In en, this message translates to:
  /// **'or {key}'**
  String toolsOrKey(String key);

  /// No description provided for @toolsChords.
  ///
  /// In en, this message translates to:
  /// **'Chords'**
  String get toolsChords;

  /// No description provided for @toolsLoudness.
  ///
  /// In en, this message translates to:
  /// **'Loudness'**
  String get toolsLoudness;

  /// No description provided for @toolsPeak.
  ///
  /// In en, this message translates to:
  /// **'peak'**
  String get toolsPeak;

  /// No description provided for @toolsTruePeak.
  ///
  /// In en, this message translates to:
  /// **'true peak'**
  String get toolsTruePeak;

  /// No description provided for @toolsClipping.
  ///
  /// In en, this message translates to:
  /// **'Clipping'**
  String get toolsClipping;

  /// No description provided for @toolsNoClipping.
  ///
  /// In en, this message translates to:
  /// **'None found'**
  String get toolsNoClipping;

  /// No description provided for @toolsClipped.
  ///
  /// In en, this message translates to:
  /// **'{samples} clipped samples in {regions} places'**
  String toolsClipped(String samples, int regions);

  /// No description provided for @toolsUseTempo.
  ///
  /// In en, this message translates to:
  /// **'Use this tempo for the song'**
  String get toolsUseTempo;

  /// No description provided for @toolsWriteChords.
  ///
  /// In en, this message translates to:
  /// **'Write the chords into the chord track'**
  String get toolsWriteChords;

  /// No description provided for @toolsRepair.
  ///
  /// In en, this message translates to:
  /// **'Repair the clipping'**
  String get toolsRepair;

  /// No description provided for @toolsTempoSet.
  ///
  /// In en, this message translates to:
  /// **'The song is at {bpm} BPM now.'**
  String toolsTempoSet(String bpm);

  /// No description provided for @toolsNoChords.
  ///
  /// In en, this message translates to:
  /// **'No chords were heard in the clip.'**
  String get toolsNoChords;

  /// No description provided for @toolsChordsWritten.
  ///
  /// In en, this message translates to:
  /// **'{count} chords written.'**
  String toolsChordsWritten(int count);

  /// No description provided for @toolsRepaired.
  ///
  /// In en, this message translates to:
  /// **'Repaired {regions} places; the peak is {peak} dB. The clip plays the repaired copy (undo goes back).'**
  String toolsRepaired(int regions, String peak);

  /// No description provided for @toolsToMidi.
  ///
  /// In en, this message translates to:
  /// **'Audio to MIDI'**
  String get toolsToMidi;

  /// No description provided for @toolsMidiMelody.
  ///
  /// In en, this message translates to:
  /// **'Melody (one voice)'**
  String get toolsMidiMelody;

  /// No description provided for @toolsMidiChords.
  ///
  /// In en, this message translates to:
  /// **'Chords (several voices)'**
  String get toolsMidiChords;

  /// No description provided for @toolsMidiDrums.
  ///
  /// In en, this message translates to:
  /// **'Drums'**
  String get toolsMidiDrums;

  /// No description provided for @toolsNoNotes.
  ///
  /// In en, this message translates to:
  /// **'No notes were heard.'**
  String get toolsNoNotes;

  /// No description provided for @toolsMidiDone.
  ///
  /// In en, this message translates to:
  /// **'{count} notes on a new channel and track.'**
  String toolsMidiDone(int count);

  /// No description provided for @toolsStems.
  ///
  /// In en, this message translates to:
  /// **'Separate into stems'**
  String get toolsStems;

  /// No description provided for @toolsStemsNote.
  ///
  /// In en, this message translates to:
  /// **'Works on this computer without a model, by sound type, register and panning: drums and bass come out well, vocals and instruments roughly. Each stem lands on its own track (solo and mute as usual); the original clip is muted.'**
  String get toolsStemsNote;

  /// No description provided for @toolsSeparate.
  ///
  /// In en, this message translates to:
  /// **'Separate'**
  String get toolsSeparate;

  /// No description provided for @toolsCancel.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get toolsCancel;

  /// No description provided for @toolsStemsDone.
  ///
  /// In en, this message translates to:
  /// **'{count} stems on new tracks.'**
  String toolsStemsDone(int count);

  /// No description provided for @stemVocals.
  ///
  /// In en, this message translates to:
  /// **'Vocals'**
  String get stemVocals;

  /// No description provided for @stemDrums.
  ///
  /// In en, this message translates to:
  /// **'Drums'**
  String get stemDrums;

  /// No description provided for @stemBass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get stemBass;

  /// No description provided for @stemOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get stemOther;

  /// No description provided for @stemKick.
  ///
  /// In en, this message translates to:
  /// **'Kick'**
  String get stemKick;

  /// No description provided for @stemSnare.
  ///
  /// In en, this message translates to:
  /// **'Snare'**
  String get stemSnare;

  /// No description provided for @stemHats.
  ///
  /// In en, this message translates to:
  /// **'Hi-hat'**
  String get stemHats;

  /// No description provided for @histDetectChords.
  ///
  /// In en, this message translates to:
  /// **'Chords from audio'**
  String get histDetectChords;

  /// No description provided for @histAudioToMidi.
  ///
  /// In en, this message translates to:
  /// **'Audio to MIDI'**
  String get histAudioToMidi;

  /// No description provided for @histSeparate.
  ///
  /// In en, this message translates to:
  /// **'Separate stems'**
  String get histSeparate;

  /// No description provided for @clipCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Clipping'**
  String get clipCheckTitle;

  /// No description provided for @clipCheckRun.
  ///
  /// In en, this message translates to:
  /// **'Check the song'**
  String get clipCheckRun;

  /// No description provided for @clipCheckRepair.
  ///
  /// In en, this message translates to:
  /// **'Repair the clipped files'**
  String get clipCheckRepair;

  /// No description provided for @clipCheckNoMix.
  ///
  /// In en, this message translates to:
  /// **'The mix could not be rendered (no audio engine).'**
  String get clipCheckNoMix;

  /// No description provided for @clipCheckMixClips.
  ///
  /// In en, this message translates to:
  /// **'The mix goes over 0 dB (true peak {peak} dBTP): lower the master or master the song.'**
  String clipCheckMixClips(String peak);

  /// No description provided for @clipCheckMixOk.
  ///
  /// In en, this message translates to:
  /// **'The mix stays under 0 dB (true peak {peak} dBTP).'**
  String clipCheckMixOk(String peak);

  /// No description provided for @clipCheckFilesOk.
  ///
  /// In en, this message translates to:
  /// **'No audio file in the song is clipped.'**
  String get clipCheckFilesOk;

  /// No description provided for @clipCheckFiles.
  ///
  /// In en, this message translates to:
  /// **'{count} clips play clipped audio (clipped samples):'**
  String clipCheckFiles(int count);

  /// No description provided for @clipCheckRepaired.
  ///
  /// In en, this message translates to:
  /// **'{count} files repaired; their clips play the repaired copies.'**
  String clipCheckRepaired(int count);

  /// No description provided for @histRepairClipping.
  ///
  /// In en, this message translates to:
  /// **'Repair clipping'**
  String get histRepairClipping;

  /// No description provided for @toolsMenuSelected.
  ///
  /// In en, this message translates to:
  /// **'Audio tools for the selected clip…'**
  String get toolsMenuSelected;

  /// No description provided for @toolsSelectClip.
  ///
  /// In en, this message translates to:
  /// **'Select an audio clip in the playlist first.'**
  String get toolsSelectClip;

  /// No description provided for @aiToolGeneratePart.
  ///
  /// In en, this message translates to:
  /// **'Writing a part'**
  String get aiToolGeneratePart;

  /// No description provided for @aiToolMakeSample.
  ///
  /// In en, this message translates to:
  /// **'Making a sample'**
  String get aiToolMakeSample;

  /// No description provided for @aiToolAutoMix.
  ///
  /// In en, this message translates to:
  /// **'Mixing the song'**
  String get aiToolAutoMix;

  /// No description provided for @aiToolMaster.
  ///
  /// In en, this message translates to:
  /// **'Mastering the song'**
  String get aiToolMaster;

  /// No description provided for @aiToolAnalyze.
  ///
  /// In en, this message translates to:
  /// **'Listening to an audio clip'**
  String get aiToolAnalyze;

  /// No description provided for @aiToolToMidi.
  ///
  /// In en, this message translates to:
  /// **'Writing notes from audio'**
  String get aiToolToMidi;

  /// No description provided for @aiToolStems.
  ///
  /// In en, this message translates to:
  /// **'Separating stems'**
  String get aiToolStems;

  /// No description provided for @aiToolHelp.
  ///
  /// In en, this message translates to:
  /// **'Looking up help'**
  String get aiToolHelp;

  /// No description provided for @aiBuiltin.
  ///
  /// In en, this message translates to:
  /// **'Built-in'**
  String get aiBuiltin;

  /// No description provided for @aiLocal.
  ///
  /// In en, this message translates to:
  /// **'Local model'**
  String get aiLocal;

  /// No description provided for @aiBuiltinDoes.
  ///
  /// In en, this message translates to:
  /// **'No model, no internet'**
  String get aiBuiltinDoes;

  /// No description provided for @aiLocalDoes.
  ///
  /// In en, this message translates to:
  /// **'Runs on this computer'**
  String get aiLocalDoes;

  /// No description provided for @aiBuiltinNote.
  ///
  /// In en, this message translates to:
  /// **'Always available. It understands plain requests in English and Persian, writes parts, makes samples, mixes, masters, analyses audio and answers how the app works, then offers the next step and waits for your yes. Nothing leaves this computer.'**
  String get aiBuiltinNote;

  /// No description provided for @aiBuiltinOn.
  ///
  /// In en, this message translates to:
  /// **'Always on'**
  String get aiBuiltinOn;

  /// No description provided for @aiLocalNote.
  ///
  /// In en, this message translates to:
  /// **'The address of an OpenAI-compatible server on this computer, such as Ollama, llama.cpp or LM Studio. The app never installs one or downloads a model by itself; what you write stays on this computer.'**
  String get aiLocalNote;

  /// No description provided for @aiLocalAddressOf.
  ///
  /// In en, this message translates to:
  /// **'Server address of {name}'**
  String aiLocalAddressOf(String name);

  /// No description provided for @aiLocalGet.
  ///
  /// In en, this message translates to:
  /// **'Get Ollama'**
  String get aiLocalGet;

  /// No description provided for @aiLocalNone.
  ///
  /// In en, this message translates to:
  /// **'No address'**
  String get aiLocalNone;

  /// No description provided for @aiBuiltinWelcome.
  ///
  /// In en, this message translates to:
  /// **'The built-in assistant answers: it works without a model or the internet and understands short requests. For free conversation, add a local model or a service key.'**
  String get aiBuiltinWelcome;

  /// No description provided for @aiBuiltinExample1.
  ///
  /// In en, this message translates to:
  /// **'Add drums and a funk bass'**
  String get aiBuiltinExample1;

  /// No description provided for @aiBuiltinExample2.
  ///
  /// In en, this message translates to:
  /// **'Mix it lo-fi, then master for streaming'**
  String get aiBuiltinExample2;

  /// No description provided for @aiBuiltinExample3.
  ///
  /// In en, this message translates to:
  /// **'How does comping work?'**
  String get aiBuiltinExample3;

  /// No description provided for @aiAddModel.
  ///
  /// In en, this message translates to:
  /// **'Add a model'**
  String get aiAddModel;

  /// No description provided for @kilnBuiltin.
  ///
  /// In en, this message translates to:
  /// **'Built-in amp. Load a .nam model to play a captured amp or pedal.'**
  String get kilnBuiltin;

  /// No description provided for @kilnLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading {name}…'**
  String kilnLoading(String name);

  /// No description provided for @kilnModel.
  ///
  /// In en, this message translates to:
  /// **'{name} · {kind} · {rate} kHz'**
  String kilnModel(String name, String kind, String rate);

  /// No description provided for @kilnResampled.
  ///
  /// In en, this message translates to:
  /// **'converted to the engine rate'**
  String get kilnResampled;

  /// No description provided for @kilnProblem.
  ///
  /// In en, this message translates to:
  /// **'{name} could not be loaded: {problem}'**
  String kilnProblem(String name, String problem);

  /// No description provided for @kilnLoadModel.
  ///
  /// In en, this message translates to:
  /// **'Load model…'**
  String get kilnLoadModel;

  /// No description provided for @kilnClearModel.
  ///
  /// In en, this message translates to:
  /// **'Built-in amp'**
  String get kilnClearModel;

  /// No description provided for @kilnFileKind.
  ///
  /// In en, this message translates to:
  /// **'Amp models'**
  String get kilnFileKind;

  /// No description provided for @kilnTone.
  ///
  /// In en, this message translates to:
  /// **'Tone'**
  String get kilnTone;

  /// No description provided for @kilnToneHint.
  ///
  /// In en, this message translates to:
  /// **'clean, warm, tight metal, bright crunch…'**
  String get kilnToneHint;

  /// No description provided for @kilnToneApply.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get kilnToneApply;

  /// No description provided for @kilnToneUnknown.
  ///
  /// In en, this message translates to:
  /// **'No tone words found. Try clean, crunch, metal, warm, bright, dark, tight or fat.'**
  String get kilnToneUnknown;

  /// No description provided for @kilnToneDone.
  ///
  /// In en, this message translates to:
  /// **'Set from: {words}'**
  String kilnToneDone(String words);

  /// No description provided for @kilnNoRoom.
  ///
  /// In en, this message translates to:
  /// **'The amp is set; the insert has no free slot after it for the EQ.'**
  String get kilnNoRoom;

  /// No description provided for @kilnMatch.
  ///
  /// In en, this message translates to:
  /// **'Match a reference…'**
  String get kilnMatch;

  /// No description provided for @kilnMatching.
  ///
  /// In en, this message translates to:
  /// **'Listening to both…'**
  String get kilnMatching;

  /// No description provided for @kilnMatchDone.
  ///
  /// In en, this message translates to:
  /// **'The EQ after the amp now follows the reference.'**
  String get kilnMatchDone;

  /// No description provided for @kilnMatchNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing to compare: the track or the reference is silent.'**
  String get kilnMatchNothing;

  /// No description provided for @kilnMatchFailed.
  ///
  /// In en, this message translates to:
  /// **'The match did not work: {problem}'**
  String kilnMatchFailed(String problem);

  /// No description provided for @histAmpModel.
  ///
  /// In en, this message translates to:
  /// **'Amp model'**
  String get histAmpModel;

  /// No description provided for @histAmpTone.
  ///
  /// In en, this message translates to:
  /// **'Amp tone'**
  String get histAmpTone;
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
