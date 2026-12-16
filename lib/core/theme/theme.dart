import 'package:flutter/material.dart';

import 'mm6_colors.dart';
import 'mm6_type.dart';

export 'mm6_colors.dart';
export 'mm6_type.dart';

/// 4 px spacing grid.
abstract final class Sp {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
  static const double x5 = 20;
  static const double x6 = 24;
  static const double x8 = 32;
}

abstract final class Radii {
  static const double control = 3;
  static const double panel = 6;
  static const BorderRadius controlBr = BorderRadius.all(Radius.circular(control));
  static const BorderRadius panelBr = BorderRadius.all(Radius.circular(panel));
}

/// Short, damped motion only (120–180 ms). No springs, no overshoot.
abstract final class Motion {
  static const fast = Duration(milliseconds: 120);
  static const normal = Duration(milliseconds: 150);
  static const slow = Duration(milliseconds: 180);
  static const curve = Curves.easeOutCubic;
}

extension Mm6ThemeContext on BuildContext {
  Mm6Colors get colors => Theme.of(this).extension<Mm6Colors>()!;
  Mm6Type get type => Theme.of(this).extension<Mm6Type>()!;

  /// [time], or none while animations are switched off in the system.
  Duration motion(Duration time) => MediaQuery.disableAnimationsOf(this) ? Duration.zero : time;
}

/// Material is only the host framework here (text input, licence page,
/// menus). Every visible default is overridden: no ripple, no elevation
/// shadows, no Material colour roles leaking into our widgets.
ThemeData buildTheme(Mm6Colors c, Locale locale) {
  final type = Mm6Type.forLocale(locale, c.text1);
  final scheme = ColorScheme(
    brightness: c.brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    secondary: c.accent,
    onSecondary: c.onAccent,
    error: c.record,
    onError: c.onAccent,
    surface: c.surface1,
    onSurface: c.text1,
    onSurfaceVariant: c.text2,
    surfaceContainerLowest: c.bg,
    surfaceContainerLow: c.surface1,
    surfaceContainer: c.surface1,
    surfaceContainerHigh: c.surface2,
    surfaceContainerHighest: c.surface3,
    outline: c.hairline,
    outlineVariant: c.hairline,
    shadow: const Color(0x00000000),
    surfaceTint: const Color(0x00000000),
  );

  TextStyle t(TextStyle s, [Color? color]) => s.copyWith(color: color ?? c.text1);

  final textTheme = TextTheme(
    displayLarge: t(type.display),
    displayMedium: t(type.display),
    displaySmall: t(type.heading),
    headlineLarge: t(type.heading),
    headlineMedium: t(type.heading),
    headlineSmall: t(type.title),
    titleLarge: t(type.title),
    titleMedium: t(type.body).copyWith(fontWeight: FontWeight.w500),
    titleSmall: t(type.sm).copyWith(fontWeight: FontWeight.w500),
    bodyLarge: t(type.body),
    bodyMedium: t(type.body),
    bodySmall: t(type.sm, c.text2),
    labelLarge: t(type.body),
    labelMedium: t(type.sm),
    labelSmall: t(type.xs, c.text2),
  );

  final menuStyle = MenuStyle(
    backgroundColor: WidgetStatePropertyAll(c.surface2),
    surfaceTintColor: const WidgetStatePropertyAll(Color(0x00000000)),
    elevation: const WidgetStatePropertyAll(0),
    shadowColor: const WidgetStatePropertyAll(Color(0x00000000)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: Sp.x1)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: Radii.controlBr,
        side: BorderSide(color: c.hairline),
      ),
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: c.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    fontFamily: type.family,
    fontFamilyFallback: type.fallback,
    textTheme: textTheme,
    splashFactory: NoSplash.splashFactory,
    splashColor: const Color(0x00000000),
    highlightColor: const Color(0x00000000),
    hoverColor: c.surface3.withValues(alpha: 0.6),
    focusColor: c.accent.withValues(alpha: 0.25),
    dividerColor: c.hairline,
    dividerTheme: DividerThemeData(color: c.hairline, thickness: 1, space: 1),
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withValues(alpha: 0.35),
      selectionHandleColor: c.accent,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(Radii.control),
      thumbColor: WidgetStatePropertyAll(c.hairline),
    ),
    tooltipTheme: TooltipThemeData(
      // The hint bar replaces tooltips; keep them for keyboard/a11y users only.
      waitDuration: const Duration(milliseconds: 900),
      decoration: BoxDecoration(
        color: c.surface3,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      textStyle: t(type.xs),
    ),
    menuTheme: MenuThemeData(style: menuStyle),
    menuBarTheme: MenuBarThemeData(
      style: menuStyle.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Color(0x00000000)),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: ButtonStyle(
        overlayColor: const WidgetStatePropertyAll(Color(0x00000000)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.hovered) || s.contains(WidgetState.focused) ? c.surface3 : const Color(0x00000000),
        ),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.text3 : c.text1),
        textStyle: WidgetStatePropertyAll(type.sm),
        minimumSize: const WidgetStatePropertyAll(Size(0, 28)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Sp.x3)),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
        splashFactory: NoSplash.splashFactory,
        visualDensity: VisualDensity.compact,
      ),
    ),
    appBarTheme: AppBarTheme(
      // Only the platform licence page uses an AppBar.
      backgroundColor: c.surface1,
      foregroundColor: c.text1,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: const Color(0x00000000),
      shape: Border(bottom: BorderSide(color: c.hairline)),
      titleTextStyle: t(type.title),
    ),
    cardTheme: CardThemeData(
      color: c.surface1,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.panelBr,
        side: BorderSide(color: c.hairline),
      ),
    ),
    listTileTheme: ListTileThemeData(
      dense: true,
      textColor: c.text1,
      iconColor: c.text2,
      tileColor: const Color(0x00000000),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    extensions: [c, type],
  );
}
