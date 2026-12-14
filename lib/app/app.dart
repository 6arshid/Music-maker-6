import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings/app_settings.dart';
import '../core/theme/theme.dart';
import '../l10n/app_localizations.dart';
import 'shell.dart';
import 'ui_scale.dart';

class Mm6App extends ConsumerWidget {
  const Mm6App({super.key, this.home = const Shell()});

  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return MaterialApp(
      title: 'Music Maker 6',
      debugShowCheckedModeBanner: false,
      locale: s.locale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      themeMode: switch (s.theme) {
        ThemePref.dark => ThemeMode.dark,
        ThemePref.light => ThemeMode.light,
        ThemePref.system => ThemeMode.system,
      },
      theme: buildTheme(Mm6Colors.light, s.locale),
      darkTheme: buildTheme(Mm6Colors.dark, s.locale),
      // Hand-tuned palettes are not interpolated; switch crisply.
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => UiScale(scale: s.uiScale, child: child!),
      home: home,
    );
  }
}
