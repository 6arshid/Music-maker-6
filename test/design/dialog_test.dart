import 'dart:async';

import 'package:flutter/material.dart' show DefaultMaterialLocalizations, Theme;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/theme/theme.dart';
import 'package:edner_records_6/design/dialog.dart';

void main() {
  // A phone on its side, as the studio sees it, with and without a keyboard.
  Future<Rect> field(WidgetTester tester, double keyboard) async {
    tester.view
      ..physicalSize = const Size(932, 480)
      ..devicePixelRatio = 1
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    final page = GlobalKey();
    await tester.pumpWidget(
      Theme(
        data: buildTheme(Mm6Colors.dark, const Locale('en')),
        child: WidgetsApp(
          color: Mm6Colors.dark.bg,
          localizationsDelegates: const [DefaultMaterialLocalizations.delegate, DefaultWidgetsLocalizations.delegate],
          home: SizedBox.expand(key: page),
          pageRouteBuilder: <T>(settings, builder) =>
              PageRouteBuilder<T>(settings: settings, pageBuilder: (context, _, _) => builder(context)),
        ),
      ),
    );
    unawaited(
      showTextInputDialog(
        page.currentContext!,
        title: 'Name of the song',
        initial: 'Untitled',
        okLabel: 'Save',
        cancelLabel: 'Cancel',
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Save')).bottom, lessThanOrEqualTo(480 - keyboard));
    return tester.getRect(find.byType(EditableText));
  }

  testWidgets('what is typed stays above the keyboard', (tester) async {
    final free = await field(tester, 0);
    expect(free.center.dy, closeTo(240, 80));
    await tester.pumpWidget(const SizedBox());
    final typing = await field(tester, 300);
    expect(typing.top, greaterThanOrEqualTo(0));
    expect(typing.bottom, lessThanOrEqualTo(180));
  });
}
