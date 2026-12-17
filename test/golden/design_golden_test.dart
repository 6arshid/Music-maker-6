// Renders the design board, the main shell and the effect editors in both
// themes and both languages into docs/design/ for design review.
//
// Regenerate after intentional visual changes:
//   flutter test --update-goldens test/golden
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/design/grain.dart';
import 'package:music_maker_6/design/logo.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/features/design_board/design_board.dart';
import 'package:music_maker_6/features/mixer/mixer_panel.dart';
import 'package:music_maker_6/features/mixer/mixer_state.dart';
import 'package:music_maker_6/features/workspace/windows_state.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  const variants = [('dark', 'en'), ('light', 'en'), ('dark', 'fa'), ('light', 'fa')];

  for (final (theme, lang) in variants) {
    testWidgets('design board · $theme · $lang', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 4000);
      addTearDown(tester.view.reset);
      await prepareAssets(tester);
      const key = ValueKey('board');
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, theme: theme),
          home: const Material(
            type: MaterialType.transparency,
            child: Align(
              alignment: Alignment.topCenter,
              child: RepaintBoundary(
                key: key,
                child: GrainBackground(child: DesignBoard()),
              ),
            ),
          ),
        ),
      );
      await settleAll(tester);
      // Shrink the surface to the board's real height.
      final h = tester.getSize(find.byKey(key)).height;
      tester.view.physicalSize = Size(1280, h);
      await tester.pumpAndSettle();
      await expectLater(find.byKey(key), matchesGoldenFile('../../docs/design/board_${theme}_$lang.png'));
    });

    testWidgets('shell · $theme · $lang', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      await prepareAssets(tester);
      await tester.pumpWidget(testApp(await testPrefs(lang: lang, theme: theme)));
      await settleAll(tester);
      await expectLater(
        find.byType(Directionality).first,
        matchesGoldenFile('../../docs/design/shell_${theme}_$lang.png'),
      );
    });

    testWidgets('effects · $theme · $lang', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      await prepareAssets(tester);
      // What the fake engine's effects "hear".
      final engine = FakeEngineApi()
        ..spectrumShape = ((i, n) => -34 - 30 * i / n + 9 * math.sin(i / 9) * math.exp(-2.5 * i / n))
        ..readouts = Float32List.fromList([6.5, -9, -15.5, 1, 0, 0, 0, 0])
        ..pitch = const PitchDto(hz: 442.3, clarity: 0.95, level: 0.3)
        ..scope = Float32List.fromList([
          for (var k = 0; k < 4096; k++) ...[0.62 * math.sin(k / 15), 0.48 * math.sin(k / 15 + 0.7)],
        ]);
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang, theme: theme),
          engine: engine,
        ),
      );
      await settleAll(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(MixerPanel)));
      final pn = c.read(projectProvider.notifier);
      final windows = c.read(windowsProvider.notifier);
      void show(int slot, int kind, Rect rect, [Map<int, double> params = const {}]) {
        final id = pn.addEffect(1, slot, kind);
        pn.setEffectParams(id, params);
        windows.open(WindowKind.effect, id, size: fxWindowSize(kind), min: fxWindowMinSize(kind));
        windows.reshape(id, (_) => rect);
      }

      final b = ContourP.band;
      show(0, FxKind.contour, const Rect.fromLTWH(8, 8, 700, 430), {
        b(0, ContourP.on): 1,
        b(0, ContourP.freq): 40,
        b(1, ContourP.gain): 3,
        b(3, ContourP.gain): -4.5,
        b(3, ContourP.q): 1.8,
        b(5, ContourP.gain): 3.5,
        b(6, ContourP.gain): 2,
      });
      show(1, FxKind.press, const Rect.fromLTWH(716, 8, 716, 300), {PressP.threshold: -24, PressP.makeup: 3});
      show(2, FxKind.nave, const Rect.fromLTWH(716, 316, 716, 210));
      show(3, FxKind.prism, const Rect.fromLTWH(8, 446, 700, 366));
      show(4, FxKind.trace, const Rect.fromLTWH(716, 534, 400, 278));
      show(5, FxKind.fork, const Rect.fromLTWH(1124, 534, 308, 278));
      // Let the live displays poll.
      for (var k = 0; k < 6; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await expectLater(
        find.byType(Directionality).first,
        matchesGoldenFile('../../docs/design/effects_${theme}_$lang.png'),
      );
      windows.closeAll();
      await tester.pump();
    });
  }

  for (final (theme, lang) in const [('dark', 'en'), ('light', 'fa')]) {
    testWidgets('shell in high contrast · $theme · $lang', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      await prepareAssets(tester);
      await tester.pumpWidget(
        testApp(await testPrefs(lang: lang, theme: theme, more: const {'settings.highContrast': true})),
      );
      await settleAll(tester);
      await expectLater(
        find.byType(Directionality).first,
        matchesGoldenFile('../../docs/design/shell_contrast_${theme}_$lang.png'),
      );
    });
  }

  // Source renders for the application icon (packed into app_icon.ico by
  // tool/make_ico.py).
  for (final size in const [16, 24, 32, 48, 64, 128, 256]) {
    testWidgets('app icon $size px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size.square(size.toDouble());
      addTearDown(tester.view.reset);
      const key = ValueKey('icon');
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox.square(
                dimension: 1, // replaced below
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: CustomPaint(
                size: Size.square(size.toDouble()),
                painter: Logo6Painter(
                  ink: const Color(0xFFECE6DC),
                  accent: const Color(0xFFFF6A2B),
                  background: const Color(0xFF131211),
                ),
              ),
            ),
          ),
        ),
      );
      await expectLater(find.byKey(key), matchesGoldenFile('../../assets/branding/icon_$size.png'));
    });
  }

  testWidgets('app icon on Android', (tester) async {
    // The system cuts the shape out of 108 units; the middle 66 are sure to
    // be seen.
    const side = 432.0;
    const mark = 250.0;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size.square(side);
    addTearDown(tester.view.reset);
    const key = ValueKey('icon');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Center(
            child: CustomPaint(
              size: const Size.square(mark),
              painter: Logo6Painter(ink: const Color(0xFFECE6DC), accent: const Color(0xFFFF6A2B)),
            ),
          ),
        ),
      ),
    );
    await expectLater(
      find.byKey(key),
      matchesGoldenFile('../../android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_foreground.png'),
    );
  });
}
