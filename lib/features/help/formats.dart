import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../services/file_dialogs.dart';
import '../../services/import/foreign_project.dart';
import '../project/bring_over.dart';
import '../project/project_actions.dart';

/// Which files of other programs can be used here, and how.
Future<void> showFormats(BuildContext context, WidgetRef ref) async {
  final open = await showMm6Dialog<bool>(context, (_) => const _FormatsDialog());
  if ((open ?? false) && context.mounted) await ProjectActions(context, ref).open();
}

class _FormatsDialog extends StatelessWidget {
  const _FormatsDialog();

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Mm6Dialog(
      title: l.formatsTitle,
      closeLabel: l.settingsClose,
      width: 620,
      bottom: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x3),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Mm6Button(
            label: l.tourOpenProject,
            primary: true,
            tone: Mm6ButtonTone.accent,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: FormatsTable(onOpen: () => Navigator.of(context).pop(true)),
      ),
    );
  }
}

/// The formats as a table: program on one side, extensions on the other.
/// [onOpen]: the user wants to open what a program has exported.
class FormatsTable extends StatelessWidget {
  const FormatsTable({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;

    Widget head(String text) => Padding(
      padding: const EdgeInsets.only(top: Sp.x3, bottom: Sp.x1),
      child: Text(t.isPersian ? text : text.toUpperCase(), style: t.label.copyWith(color: c.accentText)),
    );
    Widget row(String program, List<String> extensions) => Container(
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(program, style: t.sm.copyWith(color: c.text1)),
          ),
          const SizedBox(width: Sp.x3),
          Text(
            [for (final e in extensions) '.$e'].join('  '),
            textDirection: TextDirection.ltr,
            style: t.mono(12).copyWith(color: c.text2),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.formatsNote, style: t.sm.copyWith(color: c.text2)),
        head(l.formatsOpen),
        for (final program in ForeignProgram.values)
          row(program == ForeignProgram.dawProject ? l.formatsDaw : program.title, [
            for (final e in foreignExtensions)
              if (ForeignProgram.of('x.$e') == program) e,
          ]),
        Container(
          padding: const EdgeInsets.only(top: Sp.x1),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.hairline)),
          ),
          child: Text(l.formatsZip, style: t.xs.copyWith(color: c.text2)),
        ),
        head(l.formatsAdd),
        row(l.formatsPreset, presetExtensions),
        row(l.formatsScore, scoreExtensions),
        row(l.formatsMidi, midiExtensions),
        head(l.formatsExport),
        Container(
          padding: const EdgeInsets.only(top: Sp.x2),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.hairline)),
          ),
          child: Wrap(
            spacing: Sp.x2,
            runSpacing: Sp.x2,
            children: [
              for (final program in ClosedProgram.values)
                Mm6Button(
                  label: program.title,
                  dense: true,
                  hint: l.formatsHow(program.title),
                  onPressed: () async {
                    if (await showBringOver(context, program) && context.mounted) onOpen();
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
