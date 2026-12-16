import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/dialog.dart';
import '../../design/pick_list.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';

/// Edit › History: every undo step; clicking one goes back (or forward) to
/// the state right after it.
Future<void> showHistoryDialog(BuildContext context) => showMm6Dialog<void>(context, (_) => const HistoryDialog());

class HistoryDialog extends ConsumerWidget {
  const HistoryDialog({super.key});

  static const rowHeight = 28.0;

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    ref.watch(projectProvider);
    final pn = ref.read(projectProvider.notifier);
    final h = pn.history;
    final done = h.entries;
    final undone = h.redoEntries;
    final now = done.length;
    final entries = [null, ...done, ...undone];
    String name(int i) => entries[i]?.label ?? (h.trimmed ? l.historyOlder : l.historyStart);
    return Mm6Dialog(
      title: l.historyTitle,
      closeLabel: l.settingsClose,
      width: 460,
      child: SizedBox(
        height: 440,
        child: PickList(
          label: l.historyTitle,
          autofocus: true,
          count: entries.length,
          chosen: now,
          rowHeight: rowHeight,
          rowsAbove: 8,
          nameOf: name,
          onChoose: pn.jumpToHistory,
          rowBuilder: (context, i) => Container(
            padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x4),
            decoration: BoxDecoration(
              color: i == now ? c.surface2 : null,
              border: Border(bottom: BorderSide(color: c.hairline.withValues(alpha: 0.5))),
            ),
            child: Row(
              children: [
                Container(width: 3, height: 16, color: i == now ? c.accent : null),
                const SizedBox(width: Sp.x3),
                Expanded(
                  child: Text(
                    name(i),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.sm.copyWith(color: i > now ? c.text3 : c.text1),
                  ),
                ),
                if (entries[i] case final e?) Text(s.uiDigits(_time(e.at)), style: t.mono(11).copyWith(color: c.text3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
