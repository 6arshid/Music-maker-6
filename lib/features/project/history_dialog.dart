import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';

/// Edit › History: every undo step; clicking one goes back (or forward) to
/// the state right after it.
Future<void> showHistoryDialog(BuildContext context) => showMm6Dialog<void>(context, (_) => const HistoryDialog());

class HistoryDialog extends ConsumerStatefulWidget {
  const HistoryDialog({super.key});

  static const rowHeight = 28.0;

  @override
  ConsumerState<HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends ConsumerState<HistoryDialog> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final done = ref.read(projectProvider.notifier).history.entries.length;
    _scroll = ScrollController(initialScrollOffset: math.max(0, done - 8) * HistoryDialog.rowHeight);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    ref.watch(projectProvider);
    final pn = ref.read(projectProvider.notifier);
    final h = pn.history;
    final done = h.entries;
    final undone = h.redoEntries;
    final count = 1 + done.length + undone.length;
    return Mm6Dialog(
      title: l.historyTitle,
      closeLabel: l.settingsClose,
      width: 460,
      child: SizedBox(
        height: 440,
        child: ListView.builder(
          controller: _scroll,
          itemCount: count,
          itemExtent: HistoryDialog.rowHeight,
          itemBuilder: (context, i) {
            final entry = i == 0 ? null : (i <= done.length ? done[i - 1] : undone[i - done.length - 1]);
            final current = i == done.length;
            final future = i > done.length;
            final label = entry?.label ?? (h.trimmed ? l.historyOlder : l.historyStart);
            return MouseRegion(
              cursor: current ? MouseCursor.defer : SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: current ? null : () => pn.jumpToHistory(i),
                child: Container(
                  padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x4),
                  decoration: BoxDecoration(
                    color: current ? c.surface2 : null,
                    border: Border(bottom: BorderSide(color: c.hairline.withValues(alpha: 0.5))),
                  ),
                  child: Row(
                    children: [
                      Container(width: 3, height: 16, color: current ? c.accent : null),
                      const SizedBox(width: Sp.x3),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.sm.copyWith(color: future ? c.text3 : c.text1),
                        ),
                      ),
                      if (entry != null) Text(s.uiDigits(_time(entry.at)), style: t.mono(11).copyWith(color: c.text3)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
