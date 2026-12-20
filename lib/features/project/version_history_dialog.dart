import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/pick_list.dart';
import '../../l10n/app_localizations.dart';
import 'project_actions.dart';
import 'versions.dart';

/// File › Version history (Time Travel): every kept version of the open
/// project. A version can be heard, made the open project again (one undo
/// step; later versions stay), or saved as a project of its own.
Future<void> showVersionHistoryDialog(BuildContext context, WidgetRef ref) async {
  // Untitled work gets a version now, so that the list is never empty.
  await ref.read(versionKeeperProvider).keep(VersionKind.auto);
  if (!context.mounted) return;
  await showMm6Dialog<void>(context, (_) => const VersionHistoryDialog());
  ref.read(versionPreviewProvider).end();
}

class VersionHistoryDialog extends ConsumerStatefulWidget {
  const VersionHistoryDialog({super.key});

  static const rowHeight = 40.0;

  @override
  ConsumerState<VersionHistoryDialog> createState() => _VersionHistoryDialogState();
}

class _VersionHistoryDialogState extends ConsumerState<VersionHistoryDialog> {
  List<VersionInfo>? _versions;
  int _chosen = 0;
  VersionInfo? _playing;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = ref.read(versionStoreProvider);
    final list = await store.list(ref.read(versionKeeperProvider).key);
    if (mounted) setState(() => _versions = list);
  }

  Future<VersionContent?> _read(VersionInfo v) async {
    try {
      return await ref.read(versionStoreProvider).read(v);
    } on Object {
      if (mounted) setState(() => _error = L10n.of(context).versionUnreadable);
      return null;
    }
  }

  Future<void> _listen(VersionInfo v) async {
    final preview = ref.read(versionPreviewProvider);
    if (_playing == v) {
      preview.end();
      setState(() => _playing = null);
      return;
    }
    final content = await _read(v);
    if (content == null || !mounted) return;
    preview.begin(content);
    setState(() => _playing = v);
  }

  Future<void> _restore(VersionInfo v) async {
    final content = await _read(v);
    if (content == null || !mounted) return;
    ProjectActions(context, ref).restoreVersion(content);
    setState(() => _playing = null);
    await _load();
  }

  Future<void> _saveAs(VersionInfo v) async {
    final content = await _read(v);
    if (content == null || !mounted) return;
    ref.read(versionPreviewProvider).end();
    setState(() => _playing = null);
    await ProjectActions(context, ref).saveVersionAs(content);
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String _when(L10n l, DateTime t) {
    final now = DateTime.now();
    final time = '${_two(t.hour)}:${_two(t.minute)}';
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    if (day == today) return l.versionToday(time);
    if (day == today.subtract(const Duration(days: 1))) return l.versionYesterday(time);
    return '${t.year}-${_two(t.month)}-${_two(t.day)} $time';
  }

  String _kind(L10n l, VersionKind k) => switch (k) {
    VersionKind.saved => l.versionKindSaved,
    VersionKind.auto => l.versionKindAuto,
    VersionKind.restored => l.versionKindRestored,
  };

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final list = _versions;
    final chosen = list == null || list.isEmpty ? null : list[_chosen.clamp(0, list.length - 1)];
    return Mm6Dialog(
      title: l.versionTitle,
      closeLabel: l.settingsClose,
      width: 560,
      top: Padding(
        padding: const EdgeInsets.only(bottom: Sp.x2),
        child: Text(_error ?? l.versionIntro, style: t.sm.copyWith(color: _error == null ? c.text2 : c.recordText)),
      ),
      bottom: Padding(
        padding: const EdgeInsets.only(top: Sp.x3),
        child: Wrap(
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          children: [
            Mm6Button(
              label: chosen != null && _playing == chosen ? l.versionStop : l.versionListen,
              selected: chosen != null && _playing == chosen,
              onPressed: chosen == null ? null : () => _listen(chosen),
            ),
            Mm6Button(label: l.versionRestore, onPressed: chosen == null ? null : () => _restore(chosen)),
            Mm6Button(label: l.versionSaveAs, onPressed: chosen == null ? null : () => _saveAs(chosen)),
          ],
        ),
      ),
      child: SizedBox(
        height: 380,
        child: list == null
            ? const SizedBox.shrink()
            : list.isEmpty
            ? Center(
                child: Text(l.versionNone, style: t.sm.copyWith(color: c.text3)),
              )
            : PickList(
                label: l.versionTitle,
                autofocus: true,
                count: list.length,
                chosen: _chosen,
                rowHeight: VersionHistoryDialog.rowHeight,
                rowsAbove: 6,
                nameOf: (i) => '${_when(l, list[i].at)} ${_kind(l, list[i].kind)}',
                onChoose: (i) => setState(() => _chosen = i),
                rowBuilder: (context, i) {
                  final v = list[i];
                  final on = i == _chosen;
                  return Container(
                    padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x4),
                    decoration: BoxDecoration(
                      color: on ? c.surface2 : null,
                      border: Border(bottom: BorderSide(color: c.hairline.withValues(alpha: 0.5))),
                    ),
                    child: Row(
                      children: [
                        Container(width: 3, height: 24, color: _playing == v ? c.accent : (on ? c.text3 : null)),
                        const SizedBox(width: Sp.x3),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.uiDigits(_when(l, v.at)), maxLines: 1, style: t.sm.copyWith(color: c.text1)),
                              Text(
                                s.uiDigits(l.versionSummary(v.bars, v.tracks, v.channels)),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.xs.copyWith(color: c.text3),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _kind(l, v.kind),
                          style: t.xs.copyWith(color: v.kind == VersionKind.saved ? c.accentText : c.text2),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
