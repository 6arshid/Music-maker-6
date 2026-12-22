// Pictures of the narration panel, the VoiceStudio settings and the
// install dialog. Update with:
//   flutter test --update-goldens test/golden/narration_golden_test.dart
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/narration/narration_panel.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/features/narration/voicestudio_install_dialog.dart';
import 'package:edner_records_6/features/narration/voicestudio_settings.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/narration/voicestudio_app.dart';

import '../helpers/fake_narration.dart';
import '../helpers/fake_voicestudio.dart';
import '../helpers/test_app.dart';

class _Release extends VoiceStudioDownloader {
  @override
  Future<VoiceStudioRelease> latest({required String arch}) async => const VoiceStudioRelease(
    version: '9.9.9',
    page: '',
    installerName: 'VoiceStudio-9.9.9-win-x64.exe',
    installerUrl: '',
    installerSize: 200 << 20,
    checksumsUrl: '',
  );
}

const _script = {
  'en': [
    'Good evening. Tonight\'s story begins by the sea, in a house nobody had lived in for years.',
    'The wind had been still for three days.',
    'Then, without a sound, the lanterns went out one after another.',
    'Nobody moved.',
    'And in the dark, someone laughed.',
  ],
  'fa': [
    'شب بخیر. قصهٔ امشب کنار دریا شروع می‌شود، در خانه‌ای که سال‌ها کسی در آن زندگی نکرده بود.',
    'سه روز بود که باد نمی‌وزید.',
    'بعد فانوس‌ها بی‌صدا یکی پس از دیگری خاموش شدند.',
    'هیچ‌کس تکان نخورد.',
    'و در تاریکی، کسی خندید.',
  ],
};

void main() {
  late FakeNarration service;
  late FakeHost host;
  late ProviderContainer c;

  setUp(() {
    service = FakeNarration();
    host = FakeHost();
  });

  Future<void> pumpShell(WidgetTester tester, {required String lang, required String theme}) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        // The folder: a picture must not show this computer's own.
        await testPrefs(
          lang: lang,
          theme: theme,
          more: {'narration.enabled': true, 'input.folder': r'D:\Audio\Recordings'},
        ),
        engine: FakeEngineApi(),
        extraOverrides: [
          ...narrationOverrides(service, host, files: {}),
          voiceStudioDownloaderProvider.overrideWith((ref) => _Release()),
        ],
      ),
    );
    await settleAll(tester);
    c = ProviderScope.containerOf(tester.element(find.byType(HintBar)));
  }

  /// Lines in every state: placed, old, being made, waiting, failed.
  Future<void> tellStory(WidgetTester tester, String lang) async {
    final pn = c.read(projectProvider.notifier);
    final jobs = c.read(narrationJobsProvider.notifier);
    pn.setNarrationSettings((s) => s.copyWith(voiceId: 'p-1', voiceName: 'Bahar'));
    final ids = pn.addNarrationLines(_script[lang]!);
    service.speak = (r, _, _) async {
      final seconds = r.text.length / 14;
      return NarrationAudio(
        wav: testWav(seconds: seconds),
        seconds: seconds,
        seed: 4711,
        route: 'fake',
      );
    };
    for (final i in [0, 0, 1]) {
      jobs.generate([ids[i]]);
      for (var n = 0; n < 4; n++) {
        await tester.pump();
      }
    }
    pn.insertNarration([ids[0], ids[1]], from: 0, tempo: 120);
    pn.setNarrationText(ids[1], '${_script[lang]![1]} …');
    final speech = SlowSpeech(service);
    jobs.generate([ids[4]]);
    for (var n = 0; n < 10 && speech.open.isEmpty; n++) {
      await tester.pump();
    }
    speech.fail(const NarrationException(NarrationErrorKind.server, 'CUDA out of memory', 500));
    await tester.pump();
    jobs.generate([ids[2], ids[3]]);
    for (var n = 0; n < 10 && speech.open.length < 2; n++) {
      await tester.pump();
    }
    speech.progress(const NarrationProgress(NarrationPhase.receiving, received: 13, total: 20));
    pn.setNarrationDucking(true, depthDb: 12);
    c.read(workspaceProvider.notifier).show(PanelId.playlist);
    c.read(narrationDraftProvider.notifier).set('');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa'), ('dark', 'fa'), ('light', 'en')]) {
    testWidgets('narration · $theme · $lang', (tester) async {
      await pumpShell(tester, lang: lang, theme: theme);
      await tellStory(tester, lang);
      expect(find.byType(NarrationPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(Mm6App), matchesGoldenFile('../../docs/design/narration_${theme}_$lang.png'));
    });
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    testWidgets('VoiceStudio settings and install · $theme · $lang', (tester) async {
      host.installed = false;
      service.now = NarrationStatus.offline;
      await pumpShell(tester, lang: lang, theme: theme);
      final context = tester.element(find.byType(HintBar));
      unawaited(showMm6SettingsDialog(context));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(NarrationSettingsSection));
      await tester.pumpAndSettle();
      await expectLater(
        find.descendant(of: find.byType(SettingsDialog), matching: find.byType(Mm6Dialog)),
        matchesGoldenFile('../../docs/design/voicestudio_settings_${theme}_$lang.png'),
      );
      Navigator.of(tester.element(find.byType(SettingsDialog))).pop();
      await tester.pumpAndSettle();
      unawaited(showVoiceStudioInstallDialog(context));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Mm6Dialog),
        matchesGoldenFile('../../docs/design/voicestudio_install_${theme}_$lang.png'),
      );
    });
  }
}
