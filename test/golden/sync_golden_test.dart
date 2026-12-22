// Goldens of "Devices & sync" and of the app on a phone; they are also the
// documentation pictures in docs/design.
// Update with: flutter test --update-goldens test/golden

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/features/phone/phone_home.dart';
import 'package:edner_records_6/features/phone/phone_library.dart';
import 'package:edner_records_6/features/sync/sync_agent.dart';
import 'package:edner_records_6/features/sync/sync_dialogs.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';

import '../helpers/fake_sync.dart';
import '../helpers/test_app.dart';

class _Playing extends PhonePlayer {
  @override
  PhonePlaying build() => PhonePlaying(file: fakeFiles()[2], playing: true, at: 74, length: 201);
}

void main() {
  Future<void> shot(String name) =>
      expectLater(find.byType(Directionality).first, matchesGoldenFile('../../docs/design/$name.png'));

  void window(WidgetTester tester, Size size, [double pixel = 1]) {
    tester.view.devicePixelRatio = pixel;
    tester.view.physicalSize = size * pixel;
    addTearDown(tester.view.reset);
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    testWidgets('devices · $theme · $lang', (tester) async {
      window(tester, const Size(1440, 1400));
      await prepareAssets(tester);
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, theme: theme, more: {'sync.on': true}),
          extraOverrides: syncOverrides(FakeSync(busySync())),
        ),
      );
      await settleAll(tester);
      final context = tester.element(find.byType(HintBar));
      unawaited(showSyncDialog(context));
      await tester.pump(const Duration(milliseconds: 300));
      final show = L10n.of(context).syncShowCode;
      await tester.tap(find.byWidgetPredicate((w) => w is Mm6Button && w.label == show));
      await tester.pump(const Duration(milliseconds: 300));
      await shot('sync_${theme}_$lang');
    });

    testWidgets('phone · $theme · $lang', (tester) async {
      window(tester, const Size(390, 800), 2);
      await prepareAssets(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, theme: theme, more: {'sync.on': true}),
          home: const SyncAgent(child: PhoneHome()),
          extraOverrides: [
            ...syncOverrides(FakeSync(busySync()), files: fakeFiles()),
            phonePlayerProvider.overrideWith(_Playing.new),
          ],
        ),
      );
      await settleAll(tester);
      await shot('phone_songs_${theme}_$lang');
      final l = L10n.of(tester.element(find.byType(PhoneHome)));
      await tester.tap(find.text(l.phoneDevices));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await shot('phone_devices_${theme}_$lang');
    });
  }
}
