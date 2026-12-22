// The code another camera reads, the view of the devices, and the phone.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/shell.dart';
import 'package:edner_records_6/core/theme/theme.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/qr_code.dart';
import 'package:edner_records_6/features/phone/phone_home.dart';
import 'package:edner_records_6/features/phone/phone_library.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/sync/scan_page.dart';
import 'package:edner_records_6/features/sync/sync_agent.dart';
import 'package:edner_records_6/features/sync/sync_dialogs.dart';
import 'package:edner_records_6/features/sync/sync_state.dart';
import 'package:edner_records_6/features/sync/sync_view.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/sync/sync_client.dart';
import 'package:edner_records_6/services/sync/sync_pairing.dart';

import '../../helpers/fake_sync.dart';
import '../../helpers/semantics.dart';
import '../../helpers/test_app.dart';

class _Player implements SongPlayer {
  final asked = <String>[];
  final states = StreamController<({bool playing, bool ended})>.broadcast();
  final at = StreamController<Duration>.broadcast();

  @override
  Stream<({bool playing, bool ended})> get state => states.stream;
  @override
  Stream<Duration> get position => at.stream;
  @override
  Future<Duration?> open(String file) async {
    asked.add('open $file');
    return const Duration(seconds: 200);
  }

  @override
  Future<void> play() async {
    asked.add('play');
    states.add((playing: true, ended: false));
  }

  @override
  Future<void> pause() async {
    asked.add('pause');
    states.add((playing: false, ended: false));
  }

  @override
  Future<void> seek(Duration to) async => asked.add('seek ${to.inSeconds}');
  @override
  Future<void> close() async => asked.add('close');
}

void main() {
  final link = SyncLink(
    device: fakeDevice(5, 'استودیوی خانه', SyncDeviceKind.computer),
    hosts: const ['192.168.100.200', '10.0.0.17'],
    port: 47610,
    token: 'abcdefghijklmnopqrstuv',
  );

  void window(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Finder button(String label) => find.byWidgetPredicate((w) => w is Mm6Button && w.label == label);

  group('the code', () {
    testWidgets('that is drawn can be read, in both themes', (tester) async {
      window(tester, const Size(400, 300));
      for (final colors in [Mm6Colors.dark, Mm6Colors.light]) {
        final key = GlobalKey();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: colors.bg,
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(216),
                    painter: QrPainter(qrImage('$link'), dark: Mm6Colors.light.text1, light: Mm6Colors.light.surface1),
                  ),
                ),
              ),
            ),
          ),
        );
        final grey = await tester.runAsync(() async {
          final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
          // A camera gives rows that are longer than the picture is wide.
          final stride = image.width + 32;
          final out = Uint8List(stride * image.height);
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              out[y * stride + x] = rgba.getUint8((y * image.width + x) * 4 + 1);
            }
          }
          return (bytes: out, stride: stride, width: image.width, height: image.height);
        });
        final text = readQrCode(grey!);
        expect(text, '$link');
        expect(SyncLink.parse(text!)?.device, link.device);
      }
    });

    test('nothing in a picture without one', () {
      expect(readQrCode((bytes: Uint8List(320 * 240), stride: 320, width: 320, height: 240)), isNull);
    });
  });

  group('the view of the devices', () {
    late FakeSync sync;
    late BuildContext context;

    Future<void> pump(WidgetTester tester, {String lang = 'en', SyncState? state, bool on = true}) async {
      window(tester, const Size(1440, 1700));
      await prepareAssets(tester);
      sync = FakeSync(state ?? busySync());
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, more: {'sync.on': on}),
          extraOverrides: syncOverrides(sync),
        ),
      );
      await settleAll(tester);
      context = tester.element(find.byType(HintBar));
      unawaited(showSyncDialog(context));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    for (final lang in ['en', 'fa']) {
      testWidgets('shows how things stand, and everything has a name · $lang', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, lang: lang);
        final l = L10n.of(context);
        expect(sync.asked, ['opened']);
        expect(find.byType(Mm6QrCode), findsNWidgets(1), reason: 'the page has its own, pairing none: it has devices');
        expect(find.text('Pixel 9'), findsOneWidget);
        expect(find.textContaining('Night Drive'), findsWidgets);
        expect(find.text(l.syncErrFailed), findsOneWidget);
        expect(find.text('Living room'), findsOneWidget);
        expect(spokenProblems(tester), isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(sync.asked, ['opened', 'closed']);
        handle.dispose();
      });
    }

    testWidgets('its buttons do what they say', (tester) async {
      await pump(tester);
      final l = L10n.of(context);
      await tester.tap(button(l.syncStop));
      await tester.tap(button(l.syncNow).first);
      await tester.tap(button(l.syncShowCode));
      await tester.pump();
      expect(find.byType(Mm6QrCode), findsNWidgets(2));
      expect(sync.asked, ['opened', 'stop', 'now ${'2' * 16}']);

      // Asking a device nearby shows a number to compare.
      await tester.tap(button(l.syncConnect));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('402 715'), findsOneWidget);
      await tester.tap(button(l.syncCompareYes));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(sync.same, isTrue);
      expect(sync.asked.last, 'number 192.168.1.31:47610');
      expect(find.text('402 715'), findsNothing);
    });

    testWidgets('a device that asks is answered; when it gives up the number goes away', (tester) async {
      await pump(
        tester,
        state: const SyncState(power: SyncPower.on, name: 'Desk'),
      );
      final gone = Completer<void>();
      var answer = showNumberDialog(context, fakeDevice(1, 'Pixel 9'), '123456', withdrawn: gone.future);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('123 456'), findsOneWidget);
      gone.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(await answer, isFalse);

      answer = showNumberDialog(context, fakeDevice(1, 'Pixel 9'), '123456', withdrawn: Completer<void>().future);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      expect(await answer, isFalse);
    });

    testWidgets('a link from outside asks first, and says why it did not work', (tester) async {
      await pump(tester, state: const SyncState(), on: false);
      final l = L10n.of(context);
      final ref = context as WidgetRef;
      unawaited(offerLink(context, ref, 'https://example.com'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(l.syncConnectTitle.toUpperCase()), findsNothing);

      unawaited(offerLink(context, ref, '$link'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(l.syncConnectTitle.toUpperCase()), findsOneWidget);
      expect(sync.asked, ['opened']);
      sync.fails = SyncErrorKind.refused;
      await tester.tap(button(l.syncConnect).last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(sync.asked.last, 'link استودیوی خانه');
      expect(find.text(l.syncErrRefused), findsOneWidget);
    });
  });

  group('the phone', () {
    late FakeSync sync;
    late _Player player;

    Future<L10n> pump(
      WidgetTester tester, {
      String lang = 'en',
      Size size = const Size(390, 800),
      List<PhoneFile>? files,
    }) async {
      window(tester, size);
      await prepareAssets(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      sync = FakeSync(busySync());
      player = _Player();
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, more: {'sync.on': true}),
          home: const SyncAgent(child: PhoneHome()),
          extraOverrides: [
            ...syncOverrides(sync, files: files ?? fakeFiles()),
            songPlayerProvider.overrideWithValue(() => player),
          ],
        ),
      );
      await settleAll(tester);
      return L10n.of(tester.element(find.byType(PhoneHome)));
    }

    for (final (lang, size) in [
      ('en', const Size(390, 800)),
      ('fa', const Size(390, 800)),
      ('fa', const Size(320, 480)),
    ]) {
      testWidgets('every page fits and everything has a name · $lang · ${size.width.round()}', (tester) async {
        final handle = tester.ensureSemantics();
        final l = await pump(tester, lang: lang, size: size);
        expect(spokenProblems(tester), isEmpty);
        await tester.tap(find.bySemanticsLabel(l.phoneMoreFor('Night Drive')).first);
        await tester.pump();
        expect(button(l.phoneOpenStudio), findsOneWidget);
        for (final page in [l.phoneDevices, l.phoneOptions]) {
          await tester.tap(find.text(page));
          await tester.pump(const Duration(milliseconds: 300));
          expect(spokenProblems(tester), isEmpty);
        }
        expect(find.byType(SyncView), findsNothing);
        handle.dispose();
      });
    }

    testWidgets('without songs it leads to the devices', (tester) async {
      final l = await pump(tester, files: const []);
      expect(find.text(l.phoneEmpty), findsOneWidget);
      await tester.tap(button(l.phoneConnect));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SyncView), findsOneWidget);
      expect(button(l.syncScan), findsOneWidget);
    });

    testWidgets('plays a song, jumps in it and stops at its end', (tester) async {
      final l = await pump(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(PhoneHome)));
      await tester.scrollUntilVisible(
        find.bySemanticsLabel(l.phonePlay('Take 4')),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      final handle = tester.ensureSemantics();
      await tester.tap(find.bySemanticsLabel(l.phonePlay('Take 4')));
      await tester.pump();
      await tester.pump();
      expect(player.asked, ['open C:/none/Recordings/Take 4.wav', 'play']);
      expect(c.read(phonePlayerProvider).playing, isTrue);
      player.at.add(const Duration(seconds: 50));
      await tester.pump();
      await tester.pump();
      expect(find.text('0:50 / 3:20'), findsOneWidget);
      await c.read(phonePlayerProvider.notifier).seek(0.5);
      expect(player.asked.last, 'seek 100');
      player.states.add((playing: true, ended: true));
      await tester.pump();
      await tester.pump();
      expect(c.read(phonePlayerProvider).playing, isFalse);
      expect(find.text('0:00 / 3:20'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('searches', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(EditableText).first, 'باران');
      await tester.pump();
      expect(find.text('باران شب'), findsOneWidget);
      expect(find.text('Night Drive'), findsNothing);
    });

    testWidgets('opens the studio and comes back; changes that are dropped are gone', (tester) async {
      final l = await pump(tester, size: const Size(800, 390));
      final c = ProviderScope.containerOf(tester.element(find.byType(PhoneHome)));
      expect(c.read(libraryViewProvider), isTrue);
      await tester.tap(button(l.phoneStudio));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Shell), findsOneWidget);
      expect(c.read(libraryViewProvider), isFalse);
      expect(c.read(workspaceProvider).filling, PanelId.channelRack);
      await tester.tap(find.bySemanticsLabel(l.panelMixer).first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.read(workspaceProvider).filling, PanelId.mixer);
      await tester.tap(find.bySemanticsLabel(l.phoneLibrary));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Shell), findsNothing);
      expect(c.read(libraryViewProvider), isTrue);
      expect(sync.asked.last, 'changed');

      await tester.tap(button(l.phoneStudio));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      c.read(projectProvider.notifier).setStep(c.read(projectProvider).channels.first.id, 3, true);
      await tester.pump();
      expect(c.read(documentProvider).dirty, isTrue);
      await tester.tap(find.bySemanticsLabel(l.phoneLibrary));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Shell), findsOneWidget);
      await tester.tap(button(l.docDontSave));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Shell), findsNothing);
      expect(c.read(documentProvider).dirty, isFalse);
    });
  });
}
