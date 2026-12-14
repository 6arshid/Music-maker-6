// Renders the design board and the main shell in both themes and both
// languages into docs/design/ for design review.
//
// Regenerate after intentional visual changes:
//   flutter test --update-goldens test/golden
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/design/grain.dart';
import 'package:music_maker_6/design/logo.dart';
import 'package:music_maker_6/features/design_board/design_board.dart';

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
      await settleSvgs(tester);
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
      await settleSvgs(tester);
      await expectLater(
        find.byType(Directionality).first,
        matchesGoldenFile('../../docs/design/shell_${theme}_$lang.png'),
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
}
