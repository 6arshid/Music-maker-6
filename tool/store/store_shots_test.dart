// Screenshots for the Microsoft Store and Google Play listings, drawn by the
// app itself (as the goldens in docs/design are), into store/screenshots.
// Not part of the test suite. Make them again with:
//   flutter test --update-goldens tool/store/store_shots_test.dart
// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/app/app.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/assistant/assistant_chat.dart';
import 'package:edner_records_6/features/assistant/mcp_state.dart';
import 'package:edner_records_6/features/assistant/ai_prefs.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/features/phone/phone_home.dart';
import 'package:edner_records_6/features/phone/phone_library.dart';
import 'package:edner_records_6/features/piano_roll/piano_roll_state.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/features/sync/sync_agent.dart';
import 'package:edner_records_6/features/sync/sync_dialogs.dart';
import 'package:edner_records_6/features/sync/sync_state.dart';
import 'package:edner_records_6/services/sync/sync_run.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/features/workspace/workspace_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';

import '../../test/helpers/fake_ai.dart';
import '../../test/helpers/fake_narration.dart';
import '../../test/helpers/fake_sync.dart';
import '../../test/helpers/fake_voicestudio.dart' show testWav;
import '../../test/helpers/test_app.dart';

/// Desktop: 1600 × 900 points at 1.2 → 1920 × 1080 pixels.
const _desk = Size(1600, 900);
const double _deskPixel = 1.2;

/// Phone upright: 405 × 720 points at 8/3 → 1080 × 1920 pixels (9:16).
const _phone = Size(405, 720);

/// Phone on its side, for the studio: 960 × 540 points at 2 → 1920 × 1080.
const _phoneSide = Size(960, 540);

/// Devices at work, with nothing gone wrong.
SyncState _sync() {
  final s = busySync();
  return s.copyWith(
    devices: [
      s.devices[0],
      SyncDeviceState(
        fakePeer(2, 'Laptop'),
        near: true,
        result: SyncResult()..received.addAll(['Projects/Night Drive.mm6', 'Exports/Night Drive.wav']),
      ),
      s.devices[2],
    ],
  );
}

class _Mcp extends McpServerNotifier {
  @override
  McpState build() => ref.watch(aiPrefsProvider.select((p) => p.mcpOn))
      ? const McpState(McpPhase.running, client: 'Claude Code')
      : const McpState(McpPhase.off);
}

class _Playing extends PhonePlayer {
  @override
  PhonePlaying build() => PhonePlaying(file: fakeFiles()[2], playing: true, at: 74, length: 201);
}

const _talk = {
  'en': (
    'Make a calm beat with electric piano, 8 bars',
    'I will start with drums and chords in A minor.',
    '**Ready**: 8 bars at 84 BPM.\n- Drums: kick, snare and hats\n- Electric piano: Am7, Fmaj7, C, G\nPress Space to hear it. Shall I add a bass?',
    'Yes, and a short spoken intro',
  ),
  'fa': (
    'یک بیت آرام با پیانوی الکتریک بساز، ۸ میزان',
    'با درام و آکوردهای لا مینور شروع می‌کنم.',
    '**آماده است**: ۸ میزان با سرعت ۸۴.\n- درام: کیک، اسنیر و هت\n- پیانوی الکتریک: Am7، Fmaj7، C، G\nبرای شنیدن Space را بزنید. بیس هم اضافه کنم؟',
    'بله، و یک مقدمهٔ گفتاری کوتاه',
  ),
};

const _script = {
  'en': [
    'Good evening. Tonight\'s story begins by the sea, in a house nobody had lived in for years.',
    'The wind had been still for three days.',
    'Then, without a sound, the lanterns went out one after another.',
    'Nobody moved.',
  ],
  'fa': [
    'شب بخیر. قصهٔ امشب کنار دریا شروع می‌شود، در خانه‌ای که سال‌ها کسی در آن زندگی نکرده بود.',
    'سه روز بود که باد نمی‌وزید.',
    'بعد فانوس‌ها بی‌صدا یکی پس از دیگری خاموش شدند.',
    'هیچ‌کس تکان نخورد.',
  ],
};

void main() {
  late ProviderContainer c;
  late BuildContext context;

  void view(WidgetTester tester, Size size, double pixel) {
    tester.view.devicePixelRatio = pixel;
    tester.view.physicalSize = size * pixel;
    addTearDown(tester.view.reset);
  }

  Future<void> shot(String path) =>
      expectLater(find.byType(Mm6App), matchesGoldenFile('../../store/screenshots/$path.png'));

  Future<void> pumpDesk(
    WidgetTester tester,
    String lang,
    String theme, {
    EngineApi? engine,
    Map<String, Object> more = const {},
    List<Override> overrides = const [],
  }) async {
    view(tester, _desk, _deskPixel);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang, theme: theme, more: {'input.folder': r'D:\Audio\Recordings', ...more}),
        engine: engine ?? FakeEngineApi(),
        extraOverrides: overrides,
      ),
    );
    await settleAll(tester);
    context = tester.element(find.byType(HintBar));
    c = ProviderScope.containerOf(context);
  }

  /// The sample song of Help › Open the sample song.
  Future<void> loadSong(WidgetTester tester) async {
    final start = builtinTemplate(BuiltinTemplate.song, L10n.of(context));
    c.read(documentProvider.notifier).load(start.project, start.song);
    await tester.pumpAndSettle();
    c.read(playlistProvider.notifier).fit(start.project.arrangement.end, 8);
    await settleAll(tester);
  }

  Future<void> frames(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// The piano roll on the pattern with most notes of [channel], zoomed to
  /// them.
  Future<void> rollOn(WidgetTester tester, int channel, {bool fill = true}) async {
    final pn = c.read(projectProvider.notifier);
    final p = c.read(projectProvider);
    final ch = p.channels[channel];
    var best = 0;
    for (var i = 0; i < p.patterns.length; i++) {
      final n = p.patterns[i].notes[ch.id]?.length ?? 0;
      if (n > (p.patterns[best].notes[ch.id]?.length ?? 0)) best = i;
    }
    pn.selectPattern(best);
    c.read(rackViewProvider.notifier).select(ch.id);
    final ws = c.read(workspaceProvider.notifier)..show(PanelId.pianoRoll);
    if (fill && c.read(workspaceProvider).filling != PanelId.pianoRoll) ws.toggleMaximize(PanelId.pianoRoll);
    await frames(tester);
    final pattern = c.read(projectProvider).patterns[best];
    final keys = pattern.notes[ch.id]!.map((n) => n.key);
    c
        .read(pianoRollProvider.notifier)
        .fit(pattern.lengthTicks, low: keys.reduce(math.min), high: keys.reduce(math.max));
    await settleAll(tester);
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    final dir = 'windows/$lang';

    testWidgets('desk 1: the sample song · $lang', (tester) async {
      await pumpDesk(tester, lang, theme);
      await loadSong(tester);
      await shot('$dir/01_studio');
    });

    testWidgets('desk 2: piano roll · $lang', (tester) async {
      await pumpDesk(tester, lang, theme);
      await loadSong(tester);
      await rollOn(tester, 12);
      await shot('$dir/02_piano_roll');
    });

    testWidgets('desk 3: instruments and automation · $lang', (tester) async {
      await pumpDesk(tester, lang, theme);
      await loadSong(tester);
      final p = c.read(projectProvider);
      final auto = p.arrangement.clips.firstWhere((k) => k.kind == ClipKind.automation);
      c.read(workspaceProvider.notifier).close(PanelId.mixer);
      final wn = c.read(windowsProvider.notifier);
      void at(WindowKind kind, int id, Rect rect) => wn
        ..open(kind, id, size: rect.size, min: const Size(200, 100))
        ..reshape(id, (_) => rect);
      at(WindowKind.channel, p.channels[8].id, const Rect.fromLTWH(8, 8, 1076, 802));
      at(WindowKind.automation, auto.id, const Rect.fromLTWH(1092, 8, 500, 420));
      await frames(tester);
      await shot('$dir/03_instruments');
      wn.closeAll();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('desk 4: mixer effects · $lang', (tester) async {
      final engine = FakeEngineApi()
        ..spectrumShape = ((i, n) => -34 - 30 * i / n + 9 * math.sin(i / 9) * math.exp(-2.5 * i / n))
        ..readouts = Float32List.fromList([6.5, -9, -15.5, 1, 0, 0, 0, 0])
        ..pitch = const PitchDto(hz: 442.3, clarity: 0.95, level: 0.3)
        ..scope = Float32List.fromList([
          for (var k = 0; k < 4096; k++) ...[0.62 * math.sin(k / 15), 0.48 * math.sin(k / 15 + 0.7)],
        ]);
      await pumpDesk(tester, lang, theme, engine: engine);
      await loadSong(tester);
      final pn = c.read(projectProvider.notifier);
      final windows = c.read(windowsProvider.notifier);
      void show(int slot, int kind, Rect rect, [Map<int, double> params = const {}]) {
        final id = pn.addEffect(3, slot + 2, kind);
        pn.setEffectParams(id, params);
        windows.open(WindowKind.effect, id, size: fxWindowSize(kind), min: fxWindowMinSize(kind));
        windows.reshape(id, (_) => rect);
      }

      c.read(mixerSelectionProvider.notifier).select(3);
      final b = ContourP.band;
      show(0, FxKind.contour, const Rect.fromLTWH(8, 8, 760, 440), {
        b(0, ContourP.on): 1,
        b(0, ContourP.freq): 40,
        b(1, ContourP.gain): 3,
        b(3, ContourP.gain): -4.5,
        b(3, ContourP.q): 1.8,
        b(5, ContourP.gain): 3.5,
        b(6, ContourP.gain): 2,
      });
      show(1, FxKind.press, const Rect.fromLTWH(776, 8, 816, 300), {PressP.threshold: -24, PressP.makeup: 3});
      show(2, FxKind.prism, const Rect.fromLTWH(776, 316, 816, 360));
      for (var k = 0; k < 6; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await shot('$dir/04_mixer_effects');
      windows.closeAll();
      await tester.pump();
    });

    testWidgets('desk 5: the assistant · $lang', (tester) async {
      final ai = FakeAi();
      await pumpDesk(
        tester,
        lang,
        theme,
        more: {'ai.claude.apiKey': 'c', 'narration.enabled': true},
        overrides: [
          ...narrationOverrides(FakeNarration(), FakeHost(), files: {}),
          ...ai.overrides,
          mcpServerProvider.overrideWith(_Mcp.new),
        ],
      );
      final (ask, plan, done, more) = _talk[lang]!;
      AiToolCall call(String name, Map<String, Object?> a) => AiToolCall(id: name, name: name, arguments: a);
      ai.script.addAll([
        (_, _, _) => AiTurn(
          text: plan,
          calls: [
            call('set_song', {'tempo': 84}),
            call('add_channels', {
              'channels': [
                {'name': 'Keys', 'sound': 'orbit:Electric Piano'},
              ],
            }),
            call('write_pattern', {
              'bars': 2,
              'parts': [
                {'channel': 1, 'grid': 'x---x---x---x---'},
              ],
            }),
          ],
          stop: AiStop.tools,
        ),
        says(done),
        waits(),
      ]);
      c.read(workspaceProvider.notifier).show(PanelId.assistant);
      c.read(assistantChatProvider.notifier).send(ask);
      await tester.pumpAndSettle();
      c.read(assistantChatProvider.notifier).send(more);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shot('$dir/05_ai_assistant');
      c.read(assistantChatProvider.notifier).stop();
      await tester.pumpAndSettle();
    });

    testWidgets('desk 6: narration · $lang', (tester) async {
      final service = FakeNarration();
      await pumpDesk(
        tester,
        lang,
        theme,
        more: {'narration.enabled': true},
        overrides: [...narrationOverrides(service, FakeHost(), files: {})],
      );
      final pn = c.read(projectProvider.notifier);
      final jobs = c.read(narrationJobsProvider.notifier);
      pn.setNarrationSettings((s) => s.copyWith(voiceId: 'p-1', voiceName: 'Default'));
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
      for (final i in [0, 1, 2]) {
        jobs.generate([ids[i]]);
        for (var n = 0; n < 6; n++) {
          await tester.pump();
        }
      }
      pn.insertNarration([ids[0], ids[1], ids[2]], from: 0, tempo: 120);
      pn.setNarrationDucking(true, depthDb: 12);
      c.read(workspaceProvider.notifier).show(PanelId.playlist);
      c.read(narrationDraftProvider.notifier).set('');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shot('$dir/06_narration');
    });

    testWidgets('desk 7: devices and sync · $lang', (tester) async {
      await pumpDesk(tester, lang, theme, more: {'sync.on': true}, overrides: [...syncOverrides(FakeSync(_sync()))]);
      await loadSong(tester);
      unawaited(showSyncDialog(context));
      await tester.pump(const Duration(milliseconds: 300));
      final show = L10n.of(context).syncShowCode;
      await tester.tap(find.byWidgetPredicate((w) => w is Mm6Button && w.label == show));
      await tester.pump(const Duration(milliseconds: 300));
      await shot('$dir/07_devices_sync');
    });

    // The phone.
    final phone = 'android/$lang';

    Future<void> pumpPhone(WidgetTester tester) async {
      view(tester, _phone, 8 / 3);
      await prepareAssets(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, theme: theme, more: {'sync.on': true}),
          home: const SyncAgent(child: PhoneHome()),
          extraOverrides: [
            ...syncOverrides(FakeSync(_sync()), files: fakeFiles()),
            phonePlayerProvider.overrideWith(_Playing.new),
          ],
        ),
      );
      await settleAll(tester);
      context = tester.element(find.byType(PhoneHome));
      c = ProviderScope.containerOf(context);
    }

    testWidgets('phone 1: songs and devices · $lang', (tester) async {
      await pumpPhone(tester);
      await shot('$phone/01_songs');
      await tester.tap(find.text(L10n.of(context).phoneDevices));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await shot('$phone/05_devices');
    });

    testWidgets('phone 2: the studio on its side · $lang', (tester) async {
      await pumpPhone(tester);
      await loadSong(tester);
      view(tester, _phoneSide, 2);
      await tester.tap(find.text(L10n.of(context).phoneStudio));
      await tester.pump(const Duration(milliseconds: 300));
      await settleAll(tester);
      await shot('$phone/02_studio_beat');
      await rollOn(tester, 12);
      await shot('$phone/03_studio_piano_roll');
      c.read(workspaceProvider.notifier).toggleMaximize(PanelId.playlist);
      await frames(tester);
      c.read(playlistProvider.notifier).fit(c.read(projectProvider).arrangement.end, 8);
      await settleAll(tester);
      await shot('$phone/04_studio_playlist');
      c.read(workspaceProvider.notifier).toggleMaximize(PanelId.mixer);
      await settleAll(tester);
      await shot('$phone/06_studio_mixer');
    });
  }
}
