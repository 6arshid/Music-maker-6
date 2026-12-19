import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bidi.dart';
import '../../core/digits.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/icon.dart';
import '../../l10n/app_localizations.dart';
import '../narration/narration_prefs.dart';
import '../project/project_actions.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_dialog.dart';
import '../shortcuts/shortcuts_state.dart';
import '../workspace/workspace_state.dart';
import 'formats.dart';

Future<void> showQuickGuide(BuildContext context) => showMm6Dialog<void>(context, (_) => const QuickGuide());

/// The way from an empty project to a finished track, a step at a time;
/// each step can open what it is about.
class QuickGuide extends ConsumerWidget {
  const QuickGuide({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final keys = ref.watch(shortcutsProvider);
    final narration = ref.watch(narrationPrefsProvider.select((p) => p.enabled));
    String key(AppCommand x) => ownDirection(keys.label(x) ?? commandTitle(l, x));
    void show(PanelId panel) {
      Navigator.of(context).pop();
      ref.read(workspaceProvider.notifier).show(panel);
    }

    final steps = <(String, String, PanelId?)>[
      (l.guideBeat, l.guideBeatText(key(AppCommand.playStop)), PanelId.channelRack),
      (l.guideSounds, l.guideSoundsText, PanelId.browser),
      (l.guideMelody, l.guideMelodyText, PanelId.pianoRoll),
      (l.guideSong, l.guideSongText, PanelId.playlist),
      (l.guideMix, l.guideMixText, PanelId.mixer),
      (l.guideMove, l.guideMoveText, null),
      if (narration) (l.guideNarration, l.guideNarrationText, PanelId.narration),
      if (panelAvailable(PanelId.assistant)) (l.guideAssistant, l.guideAssistantText, PanelId.assistant),
      (l.guideProjects, l.guideProjectsText, null),
      (l.guideSave, l.guideSaveText(key(AppCommand.saveProject)), null),
    ];
    final lang = Localizations.localeOf(context).languageCode;
    return Mm6Dialog(
      title: l.menuGuide,
      closeLabel: l.settingsClose,
      width: 680,
      bottom: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x3),
        child: Row(
          children: [
            Mm6Button(icon: Mm6Icons.keyboard, label: l.keysTitle, onPressed: () => showShortcutsDialog(context)),
            const SizedBox(width: Sp.x2),
            Mm6Button(
              icon: Mm6Icons.play,
              label: l.menuSampleSong,
              hint: l.guideSampleHint,
              onPressed: () async {
                final dialog = Navigator.of(context);
                if (await ProjectActions(context, ref).openSampleSong() && dialog.mounted) await dialog.maybePop();
              },
            ),
            const Spacer(),
            Mm6Button(
              label: l.guideStart,
              primary: true,
              tone: Mm6ButtonTone.accent,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x4, Sp.x4, Sp.x2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.guideIntro, style: t.body.copyWith(color: c.text2)),
            const SizedBox(height: Sp.x3),
            for (final (i, (title, text, panel)) in steps.indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: Sp.x3),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.hairline)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 40,
                      child: Text(
                        Digits.localize('${i + 1}', lang),
                        style: t.mono(20, weight: FontWeight.w500).copyWith(color: c.accentText, height: 1.2),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: t.title.copyWith(color: c.text1)),
                          const SizedBox(height: 2),
                          Text(text, style: t.body.copyWith(color: c.text2)),
                        ],
                      ),
                    ),
                    const SizedBox(width: Sp.x3),
                    if (panel != null)
                      Mm6Button(
                        label: l.guideShow,
                        dense: true,
                        semanticLabel: '${l.guideShow}: $title',
                        hint: keys.hint(l, l.guideShow, [panelCommand(panel)]),
                        onPressed: () => show(panel),
                      )
                    else if (title == l.guideProjects)
                      Mm6Button(
                        label: l.guideShow,
                        dense: true,
                        semanticLabel: '${l.guideShow}: $title',
                        hint: l.formatsTitle,
                        onPressed: () => showFormats(context, ref),
                      ),
                  ],
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: Sp.x3),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.hairline)),
              ),
              child: Text(l.guideHelp, style: t.sm.copyWith(color: c.text3)),
            ),
          ],
        ),
      ),
    );
  }
}
