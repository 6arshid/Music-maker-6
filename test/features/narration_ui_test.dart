import 'dart:async';

import 'package:flutter/material.dart' show MenuItemButton, SubmenuButton, TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dropdown.dart';
import 'package:edner_records_6/design/icon.dart';
import 'package:edner_records_6/design/progress.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart' show playheadProvider;
import 'package:edner_records_6/features/narration/narration_panel.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/features/narration/voicestudio_install_dialog.dart';
import 'package:edner_records_6/features/narration/voicestudio_settings.dart';
import 'package:edner_records_6/features/playlist/playlist.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/narration_mix.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/narration/voicestudio_app.dart';
import 'package:edner_records_6/services/open_link.dart';

import '../helpers/fake_narration.dart';
import '../helpers/test_app.dart';

/// Stands in for GitHub: says which release is the newest and "downloads"
/// when the test says so. Never opens a connection.
class FakeDownloader extends VoiceStudioDownloader {
  int asked = 0;
  final downloads = <(String url, String dir)>[];
  var _done = Completer<String>();
  void Function(int received, int total)? progress;
  NarrationCancel? cancel;

  static const release = VoiceStudioRelease(
    version: '9.9.9',
    page: 'https://github.com/x/releases/tag/v9.9.9',
    installerUrl: 'https://github.com/x/VoiceStudio-9.9.9-win-x64.exe',
    installerName: 'VoiceStudio-9.9.9-win-x64.exe',
    installerSize: 200 << 20,
    checksumsUrl: '',
  );

  @override
  Future<VoiceStudioRelease> latest({required String arch}) async {
    asked++;
    return release;
  }

  @override
  Future<String> download(
    VoiceStudioRelease r,
    String dir, {
    void Function(int received, int total)? onProgress,
    NarrationCancel? cancel,
  }) {
    downloads.add((r.installerUrl, dir));
    progress = onProgress;
    this.cancel = cancel;
    _done = Completer<String>();
    cancel?.whenCancelled.then((_) => fail(const InstallerException(InstallerError.cancelled)));
    return _done.future;
  }

  void finish(String path) => _done.complete(path);
  void fail(InstallerException e) {
    if (!_done.isCompleted) _done.completeError(e);
  }
}

void main() {
  late FakeNarration service;
  late FakeHost host;
  late FakeEngineApi engine;
  late Map<String, Uint8List> files;
  late List<Uri> links;
  late ProviderContainer c;
  late L10n l;

  setUp(() {
    service = FakeNarration();
    host = FakeHost();
    engine = FakeEngineApi();
    files = {};
    links = [];
  });

  Future<void> pumpShell(
    WidgetTester tester, {
    bool on = true,
    String lang = 'en',
    String theme = 'dark',
    VoiceStudioDownloader? downloader,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, theme: theme, more: {'narration.enabled': on}),
        engine: engine,
        extraOverrides: [
          ...narrationOverrides(service, host, files: files),
          openLinkProvider.overrideWithValue((link) async {
            links.add(link);
            return true;
          }),
          if (downloader != null) voiceStudioDownloaderProvider.overrideWith((ref) => downloader),
        ],
      ),
    );
    await settleAll(tester);
    final ctx = tester.element(find.byType(HintBar));
    l = L10n.of(ctx);
    c = ProviderScope.containerOf(ctx);
  }

  Project p() => c.read(projectProvider);
  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Finder button(String label) => find.byWidgetPredicate((w) => w is Mm6Button && (w.semanticLabel ?? w.label) == label);
  Finder inPanel(Finder f) => find.descendant(of: find.byType(NarrationPanel), matching: f);
  bool enabled(WidgetTester tester, Finder f) => tester.widget<Mm6Button>(f).onPressed != null;
  Map<int, NarrationJob> jobs() => c.read(narrationJobsProvider);

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await tester.pump();
  }

  /// The text field labelled [label].
  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label),
    matching: find.byType(TextField),
  );

  Future<List<int>> addLines(WidgetTester tester, String text) async {
    await tester.enterText(inPanel(field(l.narrScript)), text);
    await tester.pump();
    await tap(tester, button(l.narrAddLines));
    await tester.pump();
    return [for (final x in p().narration.lines) x.id];
  }

  group('switched off', () {
    testWidgets('nothing of it shows, and nothing is asked', (tester) async {
      await pumpShell(tester, on: false);
      expect(find.byType(NarrationPanel), findsNothing);
      expect(find.textContaining('VoiceStudio'), findsNothing);
      expect(c.read(narrationProviderProvider), isNull);

      // A project from someone who used it: its clips play like any audio,
      // but the track carries no mark.
      pn().edit('x', (x) => ensureNarrator(x, pn().narrationNames));
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is Mm6Icon && w.icon == Mm6Icons.narrator), findsNothing);

      await tester.tap(find.widgetWithText(SubmenuButton, l.menuView));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, l.panelMixer), findsOneWidget);
      expect(find.widgetWithText(MenuItemButton, l.panelNarration), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(service.statusCalls, 0);
    });

    testWidgets('the switch in the settings brings the panel and takes it away', (tester) async {
      await pumpShell(tester, on: false);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(NarrationSettingsSection), findsOneWidget);
      expect(find.text(l.narrAddress), findsNothing, reason: 'its options appear with it');

      Finder option(String text) =>
          find.descendant(of: find.byType(NarrationSettingsSection), matching: find.text(text));
      await tester.ensureVisible(option(l.narrOn));
      await tester.pumpAndSettle();
      await tester.tap(option(l.narrOn));
      await tester.pumpAndSettle();
      expect(find.byType(NarrationPanel), findsOneWidget);
      expect(find.text(l.narrAddress), findsOneWidget);
      expect(service.statusCalls, greaterThan(0));
      expect(
        find.descendant(
          of: find.byType(SettingsDialog),
          matching: find.textContaining('VoiceStudio 0.6.1 · cuda (Test GPU)'),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(option(l.narrOff));
      await tester.pumpAndSettle();
      await tester.tap(option(l.narrOff));
      await tester.pumpAndSettle();
      expect(find.byType(NarrationPanel), findsNothing);
      final asked = service.statusCalls;
      await tester.pump(const Duration(seconds: 20));
      expect(service.statusCalls, asked, reason: 'no more questions');
    });
  });

  group('the script', () {
    testWidgets('text becomes lines, each in the direction of its language', (tester) async {
      await pumpShell(tester);
      final box = inPanel(field(l.narrScript));
      expect(enabled(tester, button(l.narrAddLines)), isFalse);
      await tester.enterText(box, 'سلام دنیا\n\nHello world');
      await tester.pump();
      expect(tester.widget<TextField>(box).textDirection, TextDirection.rtl);
      expect(inPanel(find.text(l.narrPieces('2'))), findsOneWidget);
      await tap(tester, button(l.narrAddLines));
      expect([for (final x in p().narration.lines) x.text], ['سلام دنیا', 'Hello world']);
      expect(tester.widget<TextField>(box).controller!.text, isEmpty);
      expect(tester.widget<TextField>(inPanel(field(l.narrLineN('1')))).textDirection, TextDirection.rtl);
      expect(tester.widget<TextField>(inPanel(field(l.narrLineN('2')))).textDirection, TextDirection.ltr);

      await tester.enterText(inPanel(field(l.narrLineN('2'))), 'Hello there');
      await tester.pump();
      expect(p().narration.lines[1].text, 'Hello there');
      pn().undo();
      await tester.pump();
      expect(tester.widget<TextField>(inPanel(field(l.narrLineN('2')))).controller!.text, 'Hello world');
    });

    testWidgets('by sentences, and with Ctrl+Enter; Space types a space', (tester) async {
      await pumpShell(tester);
      await tap(tester, inPanel(find.text(l.narrSplitSentences)));
      expect(p().narration.settings.split, NarrationSplit.sentences);
      final box = inPanel(field(l.narrScript));
      await tester.enterText(box, 'One. Two? Three!');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(c.read(transportProvider).playing, isFalse, reason: 'typing does not start the song');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect([for (final x in p().narration.lines) x.text], ['One.', 'Two?', 'Three!']);
    });

    testWidgets('line menu: move and delete', (tester) async {
      await pumpShell(tester);
      await addLines(tester, 'one\ntwo');
      await tap(tester, button(l.narrLineMenu).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.narrMoveDown));
      await tester.pumpAndSettle();
      expect([for (final x in p().narration.lines) x.text], ['two', 'one']);
      await tap(tester, button(l.narrLineMenu).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.narrDeleteLine));
      await tester.pumpAndSettle();
      expect([for (final x in p().narration.lines) x.text], ['one']);
    });
  });

  group('the voice', () {
    testWidgets('voices and presets come from the service, without its icons', (tester) async {
      await pumpShell(tester);
      Mm6Dropdown<String> dropdown(String shown) => tester.widget<Mm6Dropdown<String>>(
        inPanel(find.byWidgetPredicate((w) => w is Mm6Dropdown<String> && w.options.any((o) => o.$2 == shown))),
      );
      final voice = dropdown('Bahar');
      expect([for (final o in voice.options) o.$2], [l.narrVoiceDefault, 'Bahar', 'Omid', l.narrVoiceSample('Alloy')]);
      voice.onChanged!('p-2');
      await tester.pump();
      expect((p().narration.settings.voiceId, p().narration.settings.voiceName), ('p-2', 'Omid'));
      final effect = dropdown(l.narrFxBroadcast);
      expect(effect.value, 'broadcast');
      expect([for (final o in effect.options) o.$2], [l.narrFxBroadcast, l.narrFxRaw, 'Stadium']);

      // A voice this VoiceStudio does not have stays chosen, and says so.
      pn().setNarrationSettings((s) => s.copyWith(voiceId: 'gone', voiceName: 'Old voice'));
      await tester.pump();
      expect(inPanel(find.text(l.narrVoiceMissing('VoiceStudio', 'Old voice'))), findsOneWidget);
    });

    testWidgets('a language the engine does not list is pointed out', (tester) async {
      service.voices = const NarrationCatalog(languages: {'english'});
      await pumpShell(tester);
      await tap(tester, inPanel(find.text(l.langPersian)));
      expect(p().narration.settings.language, NarrationLanguage.persian);
      expect(inPanel(find.text(l.narrLangUnknown('VoiceStudio', l.langPersian))), findsOneWidget);
    });

    testWidgets('a fixed seed starts from the newest take\'s', (tester) async {
      await pumpShell(tester);
      final id = (await addLines(tester, 'one')).single;
      pn().addNarrationTake(
        id,
        const NarrationTake(id: 0, sampleId: 'file:C:/a.wav', text: 'one', seconds: 1, seed: 987),
        tempo: 120,
      );
      await tester.pump();
      await tap(tester, inPanel(find.text(l.narrSeedFixed)));
      expect(p().narration.settings.seed, 987);
      await tester.enterText(inPanel(field(l.narrSeed)), '۱۲۳');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(p().narration.settings.seed, 123);
      await tester.enterText(inPanel(field(l.narrSeed)), '99999999999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(p().narration.settings.seed, 123, reason: 'too large');
      await tap(tester, inPanel(find.text(l.narrSeedRandom)));
      expect(p().narration.settings.randomSeed, isTrue);
    });

    test('the speed knob: half to double, natural in the middle', () {
      expect(speedToKnob(1), 0.5);
      expect(speedToKnob(0.5), 0);
      expect(speedToKnob(2), 1);
      for (final v in [0.5, 0.8, 1.0, 1.25, 2.0]) {
        expect(knobToSpeed(speedToKnob(v)), closeTo(v, 0.01));
      }
    });
  });

  group('takes', () {
    testWidgets('from text to the playlist', (tester) async {
      await pumpShell(tester);
      final id = (await addLines(tester, 'Hello there, listener')).single;
      await tap(tester, inPanel(button(l.narrGenerate)));
      await tester.pump();
      await tester.pump();
      final line = p().narration.line(id)!;
      expect(line.takes, hasLength(1));
      expect(files, hasLength(1));
      expect(inPanel(find.textContaining(l.narrSecs('2.10'))), findsOneWidget);

      // Listen.
      await tap(tester, inPanel(button(l.narrPlay)));
      await tester.pump();
      expect(engine.previews.last, files.keys.single);
      engine.telemetryController.add(FakeEngineApi.frame(0, playing: false, previewPosition: 0.4));
      await tester.pump();
      await tester.pump();
      await tap(tester, inPanel(button(l.narrStop)));
      expect(engine.previews.last, 'stop');

      // Another take; both stay, the new one is used.
      await tap(tester, button(l.narrNewTake));
      await tester.pump();
      await tester.pump();
      expect(p().narration.line(id)!.takes, hasLength(2));
      await tap(tester, button(l.narrTakeN('1')));
      expect(p().narration.line(id)!.take!.id, line.takes.single.id);

      // Onto the playlist: the song was empty, so song mode comes on.
      await tap(tester, button(l.narrPlace));
      await tester.pump();
      expect(c.read(transportProvider).songMode, isTrue);
      final track = narratorTrack(p())!;
      final clip = p().arrangement.clips.single;
      expect((clip.trackId, clip.start), (track.id, 0));
      expect(c.read(playlistProvider).selection, {clip.id});
      expect(c.read(workspaceProvider).activeTab, PanelId.playlist);
      final at = c.read(transportProvider).positionText(0);
      expect(find.text(l.narrPlaced('1', '\u2066$at\u2069')), findsOneWidget, reason: '${c.read(appNoticeProvider)}');
      expect(
        find.descendant(
          of: find.byType(Playlist),
          matching: find.byWidgetPredicate((w) => w is Mm6Icon && w.icon == Mm6Icons.narrator),
        ),
        findsOneWidget,
        reason: 'its track is marked',
      );
      expect(button(l.narrPlace), findsNothing);
      await tap(tester, button(l.narrTakeN('2')));
      expect(p().arrangement.clips.single.sampleId, p().narration.line(id)!.takes.last.sampleId);
      c.read(playlistProvider.notifier).select([]);
      await tap(tester, button(l.narrShowPlaced));
      expect(c.read(playlistProvider).selection, {clip.id});
      await tester.pumpAndSettle();
    });

    testWidgets('all at once: from the playhead in song mode', (tester) async {
      await pumpShell(tester);
      await addLines(tester, 'aaaaaaaaaa\nbbbbbbbbbb');
      await tap(tester, button(l.narrGenerateAll('2')));
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      expect(button(l.narrGenerateAll('0')), findsOneWidget);
      expect(enabled(tester, button(l.narrGenerateAll('0'))), isFalse);
      c.read(transportProvider.notifier).setSongMode(true);
      engine.telemetryController.add(FakeEngineApi.frame(3840, playing: false));
      await tester.pump();
      await tester.pump();
      expect(c.read(playheadProvider), 3840);
      await tap(tester, button(l.narrPlaceAll('2')));
      final clips = p().arrangement.clips;
      final tempo = c.read(transportProvider).tempo;
      final second = (tempo / 60 * ppq).round();
      expect([for (final x in clips) x.start], [3840, 3840 + second + (second / 2).round()]);
      expect(enabled(tester, button(l.narrPlaceAll('0'))), isFalse);
      pn().undo();
      expect(p().arrangement.clips, isEmpty);
      await tester.pumpAndSettle();
    });

    testWidgets('progress, waiting, cancelling and failing', (tester) async {
      await pumpShell(tester);
      final speech = SlowSpeech(service);
      final ids = await addLines(tester, 'one\ntwo');
      await tap(tester, button(l.narrGenerateAll('2')));
      await tester.pump();
      expect(inPanel(find.text(l.narrConnecting)), findsOneWidget);
      expect(inPanel(find.text(l.narrQueued)), findsOneWidget);
      expect(button(l.narrCancelAll('2')), findsOneWidget);

      speech.progress(const NarrationProgress(NarrationPhase.receiving, received: 30, total: 40));
      await tester.pump();
      expect(tester.widget<Mm6LedProgress>(find.byType(Mm6LedProgress)).value, 0.75);
      speech.progress(
        NarrationProgress(NarrationPhase.waiting, attempt: 2, retryAt: DateTime.now().add(const Duration(seconds: 30))),
      );
      await tester.pump();
      expect(inPanel(find.text(l.narrBusyRetry('VoiceStudio', '2', '30'))), findsOneWidget);
      expect(tester.widget<Mm6LedProgress>(find.byType(Mm6LedProgress)).value, isNull);

      speech.fail(const NarrationException(NarrationErrorKind.rejected, 'num_step: too many', 422));
      await tester.pump();
      await tester.pump();
      expect(inPanel(find.text(l.narrErrRejected('VoiceStudio', '\u2066num_step: too many\u2069'))), findsOneWidget);
      expect(jobs()[ids[1]]!.state, NarrationJobState.running);
      await tap(tester, inPanel(button(l.dialogCancel)));
      await tester.pump();
      expect(jobs().containsKey(ids[1]), isFalse);
      await tap(tester, inPanel(button(l.narrRetry)));
      await tester.pump();
      expect(jobs()[ids[0]]!.state, NarrationJobState.running);
      speech.finish();
      await tester.pump();
      await tester.pump();
      expect(p().narration.line(ids[0])!.takes, hasLength(1));
      expect(jobs(), isEmpty);
    });

    testWidgets('a changed text marks its take as old', (tester) async {
      await pumpShell(tester);
      await addLines(tester, 'one');
      await tap(tester, inPanel(button(l.narrGenerate)));
      await tester.pump();
      await tester.pump();
      expect(inPanel(find.text(l.narrOutdated)), findsNothing);
      await tester.enterText(inPanel(field(l.narrLineN('1'))), 'one more');
      await tester.pump();
      expect(inPanel(find.text(l.narrOutdated)), findsOneWidget);
      expect(button(l.narrGenerateAll('1')), findsOneWidget);
    });

    testWidgets('a file that is gone is said so', (tester) async {
      await pumpShell(tester);
      final id = (await addLines(tester, 'one')).single;
      pn().addNarrationTake(
        id,
        const NarrationTake(id: 0, sampleId: 'media:a.wav', text: 'one', seconds: 1),
        tempo: 120,
      );
      await tester.pump();
      await tap(tester, inPanel(button(l.narrPlay)));
      await tester.pump();
      expect(c.read(appNoticeProvider)!.text, l.narrTakeMissing);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('VoiceStudio is off', () {
    setUp(() => service.now = NarrationStatus.offline);

    testWidgets('generating offers to start it, and goes on when it is ready', (tester) async {
      await pumpShell(tester);
      expect(inPanel(find.text(l.narrInstalledOff)), findsOneWidget);
      final id = (await addLines(tester, 'Hello')).single;
      await tap(tester, inPanel(button(l.narrGenerate)));
      await tester.pumpAndSettle();
      expect(find.text(l.narrStartMessage), findsOneWidget);
      await tester.tap(button(l.dialogCancel).last);
      await tester.pumpAndSettle();
      expect(host.started, isEmpty);
      expect(jobs(), isEmpty);

      await tap(tester, inPanel(button(l.narrGenerate)));
      await tester.pumpAndSettle();
      await tester.tap(button(l.narrStartGo));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(host.started.single.$1, FakeHost.program);
      expect(button(l.narrStopWaiting), findsOneWidget);
      service.now = readyStatus;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(p().narration.line(id)!.takes, hasLength(1));
      await tester.pumpAndSettle();
      expect(inPanel(find.textContaining(l.narrRunning)), findsOneWidget);
    });

    testWidgets('not installed: the install dialog, and nothing happens by itself', (tester) async {
      host.installed = false;
      final web = FakeDownloader();
      await pumpShell(tester, downloader: web);
      expect(inPanel(find.text(l.narrNotInstalled)), findsOneWidget);
      await addLines(tester, 'Hello');
      await tap(tester, inPanel(button(l.narrGenerate)));
      await tester.pumpAndSettle();
      final dialog = find.byType(VoiceStudioInstallDialog);
      Finder inDialog(Finder f) => find.descendant(of: dialog, matching: f);
      expect(dialog, findsOneWidget);
      expect(find.text(l.narrInstSizeValue), findsOneWidget);
      expect(find.text('GNU AGPL-3.0'), findsOneWidget);
      expect(find.text(l.narrInstModelValue), findsOneWidget);
      expect(find.text(l.narrInstReleaseInfo('\u20669.9.9\u2069', '200')), findsOneWidget);

      // Nothing can be started before the text is confirmed.
      for (final b in [l.narrInstDownload, l.narrInstScriptRun, l.narrInstStoreOpen]) {
        expect(enabled(tester, button(b)), isFalse, reason: b);
      }
      expect(web.asked, 1);
      expect(web.downloads, isEmpty, reason: 'only asked which release is the newest');
      await tester.ensureVisible(button(l.narrInstAgree));
      await tester.tap(button(l.narrInstAgree));
      await tester.pumpAndSettle();
      for (final b in [l.narrInstDownload, l.narrInstScriptRun, l.narrInstStoreOpen]) {
        expect(enabled(tester, button(b)), isTrue, reason: b);
      }

      // The script: in a window of its own, never with administrator rights.
      host.elevated = true;
      await tap(tester, button(l.narrInstScriptRun));
      await tester.pumpAndSettle();
      expect(find.text(l.narrInstScriptAdmin), findsOneWidget);
      expect(host.started, isEmpty);
      host.elevated = false;
      await tap(tester, button(l.narrInstScriptRun));
      await tester.pumpAndSettle();
      expect(host.started.single.$2.last, VoiceStudioLinks.windowsScript);

      await tap(tester, button(l.narrInstStoreOpen));
      await tester.pumpAndSettle();
      expect('${links.single}', VoiceStudioLinks.store);
      expect(find.text(l.narrInstOpened), findsOneWidget);

      // The installer: downloaded with progress, opened only when asked.
      host.started.clear();
      await tap(tester, button(l.narrInstDownload));
      web.progress!(50 << 20, 200 << 20);
      await tester.pump();
      expect(find.text(l.narrInstDownloading('50', '200')), findsOneWidget);
      expect(
        tester.widget<Mm6LedProgress>(find.descendant(of: dialog, matching: find.byType(Mm6LedProgress))).value,
        0.25,
      );
      await tap(tester, inDialog(button(l.dialogCancel)));
      await tester.pumpAndSettle();
      expect(web.cancel!.cancelled, isTrue);
      await tap(tester, button(l.narrInstDownload));
      web.fail(const InstallerException(InstallerError.checksum, 'abc'));
      await tester.pumpAndSettle();
      expect(find.text(l.narrInstErrChecksum), findsOneWidget);
      await tap(tester, button(l.narrInstDownload));
      web.finish(r'C:\Downloads\VoiceStudio-9.9.9-win-x64.exe');
      await tester.pumpAndSettle();
      expect(find.text(l.narrInstDownloaded), findsOneWidget);
      expect(host.started, isEmpty);
      await tap(tester, button(l.narrInstOpen));
      await tester.pumpAndSettle();
      expect(host.started.single.$1, r'C:\Downloads\VoiceStudio-9.9.9-win-x64.exe');

      await tap(tester, button(l.narrCheckAgain).last);
      await tester.pumpAndSettle();
      expect(find.text(l.narrInstNotYet), findsOneWidget);
      host.installed = true;
      await tap(tester, button(l.narrCheckAgain).last);
      await tester.pumpAndSettle();
      expect(find.text(l.narrInstFound), findsOneWidget);
      expect(button(l.narrInstDownload), findsNothing, reason: 'never installed twice');
      await tester.tap(button(l.settingsClose).last);
      await tester.pumpAndSettle();
    });

    testWidgets('on another computer it only says that nothing answers', (tester) async {
      await pumpShell(tester);
      c.read(narrationPrefsProvider.notifier).setAddress('10.0.0.5:3900');
      await tester.pump();
      await addLines(tester, 'Hello');
      await tap(tester, inPanel(button(l.narrGenerate)));
      await tester.pumpAndSettle();
      expect(c.read(appNoticeProvider)!.text, l.narrNoAnswer('\u206610.0.0.5:3900\u2069'));
      expect(host.started, isEmpty);
      expect(button(l.narrStart), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('ducking', () {
    testWidgets('one button sets it up; what bypasses it is found and fixed', (tester) async {
      await pumpShell(tester);
      await tap(tester, button(l.narrDuck));
      await tester.pump();
      expect(duckingOn(p()), isTrue);
      expect(p().channels.every((x) => x.params.insert == musicBusOf(p())), isTrue);
      expect(tester.widget<Mm6Button>(button(l.narrDuck)).selected, isTrue);
      pn().setParams(p().channels.first.id, (x) => x.copyWith(insert: 0));
      await tester.pump();
      expect(inPanel(find.text(l.narrDuckBypass('1'))), findsOneWidget);
      await tap(tester, button(l.narrDuckFix));
      expect(inPanel(find.text(l.narrDuckBypass('1'))), findsNothing);
      await tap(tester, button(l.narrShowMixer));
      await tap(tester, button(l.narrDuck));
      expect(duckingOn(p()), isFalse);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('in Persian the panel is right-to-left, with Persian digits', (tester) async {
    await pumpShell(tester, lang: 'fa');
    final ctx = tester.element(find.byType(NarrationPanel));
    expect(Directionality.of(ctx), TextDirection.rtl);
    await addLines(tester, 'سلام');
    expect(inPanel(find.text('۰۱')), findsOneWidget);
    // At the other end of the row from the browser.
    expect(tester.getCenter(find.byType(NarrationPanel)).dx, lessThan(720));
  });
}
