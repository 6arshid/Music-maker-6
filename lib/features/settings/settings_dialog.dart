import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/digits.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../l10n/app_localizations.dart';

Future<void> showMm6SettingsDialog(BuildContext context) => showMm6Dialog(context, (_) => const SettingsDialog());

class SettingsDialog extends ConsumerWidget {
  const SettingsDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Mm6Dialog(
      title: l.settingsTitle,
      closeLabel: l.settingsClose,
      width: 600,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x2, Sp.x4, Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSection(number: 1, title: l.settingsSectionGeneral),
            SettingsRow(
              label: l.settingsLanguage,
              hint: l.settingsLanguageHint,
              child: Mm6Segmented<String>(
                options: [('en', l.langEnglish), ('fa', l.langPersian)],
                value: s.languageCode,
                onChanged: n.setLanguage,
              ),
            ),
            if (s.isPersian)
              SettingsRow(
                label: l.settingsDisplayDigits,
                hint: l.settingsDisplayDigitsHint,
                child: Mm6Segmented<bool>(
                  options: [(false, l.settingsDigitsPersian), (true, l.settingsDigitsLatin)],
                  value: s.latinDigitsInDisplays,
                  onChanged: n.setLatinDigitsInDisplays,
                ),
              ),
            SettingsSection(number: 2, title: l.settingsSectionAppearance),
            SettingsRow(
              label: l.settingsTheme,
              child: Mm6Segmented<ThemePref>(
                options: [
                  (ThemePref.dark, l.settingsThemeDark),
                  (ThemePref.light, l.settingsThemeLight),
                  (ThemePref.system, l.settingsThemeSystem),
                ],
                value: s.theme,
                onChanged: n.setTheme,
              ),
            ),
            SettingsRow(
              label: l.settingsScale,
              hint: l.settingsScaleHint,
              child: _ScaleStepper(settings: s, notifier: n),
            ),
            SettingsSection(number: 3, title: l.settingsSectionAudio),
            _Note(l.settingsAudioLater),
            SettingsSection(number: 4, title: l.settingsSectionNarration),
            _Note(l.settingsNarrationLater),
          ],
        ),
      ),
    );
  }
}

/// "01  GENERAL" section rule.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, required this.number, required this.title});
  final int number;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final lang = Localizations.localeOf(context).languageCode;
    final num = number.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.only(top: Sp.x4, bottom: Sp.x2),
      child: Row(
        children: [
          Text(
            Digits.localize(num, lang),
            style: t.mono(11, weight: FontWeight.w600).copyWith(color: c.accentText),
          ),
          const SizedBox(width: Sp.x2),
          Text(t.isPersian ? title : title.toUpperCase(), style: t.label.copyWith(color: c.text2)),
          const SizedBox(width: Sp.x3),
          Expanded(child: Container(height: 1, color: c.hairline)),
        ],
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.label, required this.child, this.hint});
  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget row = Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.x1 + 2),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: context.type.body.copyWith(color: c.text1)),
          ),
          child,
        ],
      ),
    );
    if (hint != null) row = Hint(message: hint!, child: row);
    return row;
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Sp.x1),
    child: Text(text, style: context.type.sm.copyWith(color: context.colors.text3)),
  );
}

class _ScaleStepper extends StatelessWidget {
  const _ScaleStepper({required this.settings, required this.notifier});
  final AppSettings settings;
  final SettingsNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pct = (settings.uiScale * 100).round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Mm6Button(
          icon: Mm6Icons.minus,
          semanticLabel: '-5%',
          iconSize: 14,
          onPressed: settings.uiScale > AppSettings.minScale
              ? () => notifier.setUiScale(settings.uiScale - 0.05)
              : null,
        ),
        Container(
          width: 64,
          height: 26,
          margin: const EdgeInsets.symmetric(horizontal: Sp.x1),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: Radii.controlBr,
            border: Border.all(color: c.hairline),
          ),
          child: Text(settings.uiDigits('$pct%'), style: context.type.mono(12).copyWith(color: c.text1)),
        ),
        Mm6Button(
          icon: Mm6Icons.plus,
          semanticLabel: '+5%',
          iconSize: 14,
          onPressed: settings.uiScale < AppSettings.maxScale
              ? () => notifier.setUiScale(settings.uiScale + 0.05)
              : null,
        ),
        const SizedBox(width: Sp.x1),
        Mm6Button(label: settings.uiDigits('100%'), dense: true, onPressed: () => notifier.setUiScale(1.0)),
      ],
    );
  }
}
