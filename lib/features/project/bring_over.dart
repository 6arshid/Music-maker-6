import 'package:flutter/widgets.dart';

import '../../core/digits.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../services/import/foreign_project.dart';

/// Tells how a song of [program] gets here although its projects cannot be
/// read. [name]: the file that was to be opened. True when the user wants
/// to open what [program] has exported.
Future<bool> showBringOver(BuildContext context, ClosedProgram program, {String? name}) async =>
    await showMm6Dialog<bool>(context, (_) => _BringOverDialog(program: program, name: name)) ?? false;

/// The way from [program] to here, a step at a time. The menus are named
/// as they are written there, in English.
List<String> bringOverSteps(L10n l, ClosedProgram program) => switch (program) {
  ClosedProgram.cubase => [l.closedCubase, l.closedDaw, l.closedOlder],
  ClosedProgram.studioOne => [l.closedStudioOne, l.closedDaw, l.closedOlder],
  ClosedProgram.garageBand => [l.closedGarageAudio, l.closedGarageNotes, l.closedDrop],
  ClosedProgram.logic => [l.closedLogicNotes, l.closedLogicAudio, l.closedDrop],
  ClosedProgram.proTools => [l.closedProTools, l.closedDrop],
};

class _BringOverDialog extends StatelessWidget {
  const _BringOverDialog({required this.program, this.name});

  final ClosedProgram program;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final lang = Localizations.localeOf(context).languageCode;
    return Mm6Dialog(
      title: l.closedTitle(program.title),
      closeLabel: l.settingsClose,
      width: 560,
      bottom: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x3),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          children: [
            Mm6Button(label: l.settingsClose, onPressed: () => Navigator.of(context).pop(false)),
            Mm6Button(
              label: l.closedChoose,
              primary: true,
              tone: Mm6ButtonTone.accent,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x4, Sp.x4, Sp.x2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (name != null) ...[Text(name!, style: t.title.copyWith(color: c.text1)), const SizedBox(height: Sp.x1)],
            Text(l.closedIntro(program.title), style: t.body.copyWith(color: c.text2)),
            const SizedBox(height: Sp.x3),
            for (final (i, step) in bringOverSteps(l, program).indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: Sp.x3),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.hairline)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text(
                        Digits.localize('${i + 1}', lang),
                        style: t.mono(20, weight: FontWeight.w500).copyWith(color: c.accentText, height: 1.2),
                      ),
                    ),
                    Expanded(
                      child: Text(step, style: t.body.copyWith(color: c.text1)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
