import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings/app_settings.dart';
import '../core/theme/theme.dart';
import '../l10n/app_localizations.dart';
import '../services/native_window.dart';
import 'shell.dart';
import 'ui_scale.dart';

class Mm6App extends ConsumerWidget {
  const Mm6App({super.key, this.home = const Shell()});

  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final still = ref.watch(reduceMotionProvider);
    ThemeData theme(Mm6Colors colors) => buildTheme(colors, s.locale);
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
      theme: theme(s.highContrast ? Mm6Colors.lightContrast : Mm6Colors.light),
      darkTheme: theme(s.highContrast ? Mm6Colors.darkContrast : Mm6Colors.dark),
      // While Windows has a contrast theme.
      highContrastTheme: theme(Mm6Colors.lightContrast),
      highContrastDarkTheme: theme(Mm6Colors.darkContrast),
      // Hand-tuned palettes are not interpolated; switch crisply.
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(disableAnimations: still || mq.disableAnimations),
          child: UiScale(scale: s.uiScale, child: child!),
        );
      },
      home: home,
    );
  }
}
