import 'package:flutter/material.dart' show showLicensePage;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/logo.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';

abstract final class AboutInfo {
  static const developer = '6arshid';
  static const email = 'info@6arshid.com';
  static const website = 'www.6arshid.com';
  static final emailUri = Uri.parse('mailto:info@6arshid.com');
  static final websiteUri = Uri.parse('https://www.6arshid.com');
  static const repository = 'github.com/6arshid/edner-records-6';
  static final repositoryUri = Uri.parse('https://github.com/6arshid/edner-records-6/');
  static final voiceStudioUri = Uri.parse('https://github.com/debpalash/voicestudio');
}

/// App version from the platform package metadata.
final packageInfoProvider = FutureProvider<PackageInfo>((ref) => PackageInfo.fromPlatform());

Future<void> showMm6AboutDialog(BuildContext context) => showMm6Dialog(context, (_) => const AboutDialogView());

class AboutDialogView extends ConsumerWidget {
  const AboutDialogView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final version = ref.watch(packageInfoProvider).value?.version ?? '…';
    final engine = ref.watch(engineApiProvider).info;

    Widget row(String k, Widget v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(k, style: t.sm.copyWith(color: c.text2)),
          ),
          Expanded(
            child: Align(alignment: AlignmentDirectional.centerStart, child: v),
          ),
        ],
      ),
    );
    // Addresses and names are Latin text; keep them LTR inside RTL rows.
    Widget ltr(Widget w) => Directionality(textDirection: TextDirection.ltr, child: w);

    return Mm6Dialog(
      title: l.aboutTitle,
      closeLabel: l.settingsClose,
      width: 560,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Logo6(size: 72),
                const SizedBox(width: Sp.x5),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ltr(Text('Edner records 6', style: t.display.copyWith(fontFamily: Mm6Fonts.latin))),
                      const SizedBox(height: Sp.x1),
                      Text(l.aboutVersion(s.uiDigits(version)), style: t.mono(12).copyWith(color: c.text2)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Sp.x5),
            Container(height: 1, color: c.hairline),
            const SizedBox(height: Sp.x3),
            row(l.aboutDeveloper, ltr(Text(AboutInfo.developer, style: t.body.copyWith(fontWeight: FontWeight.w600)))),
            row(l.aboutEmail, ltr(Mm6Link(text: AboutInfo.email, onTap: () => launchUrl(AboutInfo.emailUri)))),
            row(
              l.aboutWebsite,
              ltr(
                Mm6Link(
                  text: AboutInfo.website,
                  onTap: () => launchUrl(AboutInfo.websiteUri, mode: LaunchMode.externalApplication),
                ),
              ),
            ),
            row(
              l.aboutEngine,
              ltr(
                Text(
                  engine == null
                      ? l.aboutEngineUnavailable
                      : l.aboutEngineValue(engine.name, engine.version, engine.ppq.toString()),
                  style: t.mono(12).copyWith(color: c.text1),
                ),
              ),
            ),
            const SizedBox(height: Sp.x4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Mm6Button(
                label: l.aboutLicenses,
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'Edner records 6',
                  applicationVersion: version,
                  applicationIcon: const Padding(padding: EdgeInsets.all(Sp.x2), child: Logo6(size: 48)),
                  applicationLegalese: '© 2026 ${AboutInfo.developer}',
                ),
              ),
            ),
            const SizedBox(height: Sp.x5),
            Container(height: 1, color: c.hairline),
            const SizedBox(height: Sp.x3),
            Text(l.aboutThanks, style: t.body.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: Sp.x2),
            Text(l.aboutContribute, style: t.body),
            const SizedBox(height: Sp.x1),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ltr(
                Mm6Link(
                  text: AboutInfo.repository,
                  onTap: () => launchUrl(AboutInfo.repositoryUri, mode: LaunchMode.externalApplication),
                ),
              ),
            ),
            const SizedBox(height: Sp.x4),
            Container(height: 1, color: c.hairline),
            const SizedBox(height: Sp.x3),
            Text(l.aboutVoiceStudioCredit, style: t.sm.copyWith(color: c.text2)),
            const SizedBox(height: Sp.x1),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Mm6Link(
                text: l.aboutVoiceStudioLink,
                style: t.sm,
                onTap: () => launchUrl(AboutInfo.voiceStudioUri, mode: LaunchMode.externalApplication),
              ),
            ),
            const SizedBox(height: Sp.x3),
            Text(l.aboutTrademarks, style: t.sm.copyWith(color: c.text2)),
            const SizedBox(height: Sp.x4),
            Text(l.aboutCopyright, style: t.xs.copyWith(color: c.text3)),
          ],
        ),
      ),
    );
  }
}
