import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/fs.dart';
import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/pick_list.dart';
import '../../l10n/app_localizations.dart';
import '../../services/file_dialogs.dart';
import '../../src/rust/api/export.dart' as xport;
import '../project/document.dart';
import '../project/project_actions.dart';
import '../project/render_song.dart';
import 'setlist_export.dart';
import 'setlist_model.dart';

/// File › Setlists: songs in an order for rehearsing or a show. A song is
/// opened from here; File › Next song goes on through the list. "Export
/// the setlist" renders every song, one file each and all of them in one.
Future<void> showSetlistDialog(BuildContext context) => showMm6Dialog<void>(context, (_) => const SetlistDialog());

/// Opens song [index] of [s] (asks about unsaved changes first).
Future<bool> openSetlistSong(BuildContext context, WidgetRef ref, Setlist s, int index) async {
  if (index < 0 || index >= s.items.length) return false;
  final actions = ProjectActions(context, ref);
  final path = s.items[index].path;
  if (!fs.file(path).existsSync()) {
    ref.read(appNoticeProvider.notifier).warn(L10n.of(context).docErrNotFound(path));
    return false;
  }
  await actions.open(path);
  if (!context.mounted) return false;
  final opened = ref.read(documentProvider).path;
  if (opened == null || !p.equals(opened, path)) return false;
  ref.read(activeSetlistProvider.notifier).set((setlist: s, index: index));
  return true;
}

/// The next (or previous, [step] −1) song of the active setlist.
Future<void> stepSetlist(BuildContext context, WidgetRef ref, int step) async {
  final a = ref.read(activeSetlistProvider);
  if (a == null) return;
  await openSetlistSong(context, ref, a.setlist, a.index + step);
}

class SetlistDialog extends ConsumerStatefulWidget {
  const SetlistDialog({super.key});

  @override
  ConsumerState<SetlistDialog> createState() => _SetlistDialogState();
}

class _SetlistDialogState extends ConsumerState<SetlistDialog> {
  List<Setlist> _lists = const [];
  int _list = 0;
  int _song = 0;
  final Map<String, SongFacts?> _facts = {};
  String? _status;

  SetlistStore get _store => ref.read(setlistStoreProvider);
  Setlist? get _current => _lists.isEmpty ? null : _lists[_list.clamp(0, _lists.length - 1)];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload({String? choose}) async {
    final lists = await _store.list();
    if (!mounted) return;
    setState(() {
      _lists = lists;
      if (choose != null) _list = lists.indexWhere((s) => s.file == choose).clamp(0, lists.length);
      final active = ref.read(activeSetlistProvider);
      if (choose == null && active != null) {
        final i = lists.indexWhere((s) => s.file == active.setlist.file);
        if (i >= 0) {
          _list = i;
          _song = active.index;
        }
      }
    });
    _peekAll();
  }

  void _peekAll() {
    for (final it in _current?.items ?? const <SetlistItem>[]) {
      if (_facts.containsKey(it.path)) continue;
      _facts[it.path] = null;
      unawaited(
        peekSong(it.path).then((f) {
          if (mounted) setState(() => _facts[it.path] = f);
        }),
      );
    }
  }

  void _save(Setlist s) {
    _store.save(s);
    setState(() => _lists = [for (final x in _lists) x.file == s.file ? s : x]);
    final active = ref.read(activeSetlistProvider);
    if (active != null && active.setlist.file == s.file) {
      ref.read(activeSetlistProvider.notifier).set((setlist: s, index: active.index.clamp(0, s.items.length - 1)));
    }
    _peekAll();
  }

  Future<void> _new() async {
    final l = L10n.of(context);
    final name = await showTextInputDialog(
      context,
      title: l.setlistNew,
      initial: l.setlistDefaultName,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final s = _store.create(name);
    await _reload(choose: s.file);
  }

  Future<void> _rename() async {
    final s = _current;
    if (s == null) return;
    final l = L10n.of(context);
    final name = await showTextInputDialog(
      context,
      title: l.setlistRename,
      initial: s.name,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    _save(s.copyWith(name: name.trim()));
  }

  Future<void> _delete() async {
    final s = _current;
    if (s == null) return;
    final l = L10n.of(context);
    final ok = await showConfirmDialog(
      context,
      title: l.setlistDelete,
      message: l.setlistDeleteMessage(s.name),
      okLabel: l.setlistDelete,
      cancelLabel: l.dialogCancel,
    );
    if (!ok || !mounted) return;
    _store.delete(s);
    if (ref.read(activeSetlistProvider)?.setlist.file == s.file) ref.read(activeSetlistProvider.notifier).set(null);
    setState(() => _list = 0);
    await _reload();
  }

  Future<void> _add() async {
    final s = _current;
    if (s == null) return;
    final l = L10n.of(context);
    final files = await ref.read(openFilesDialogProvider)(
      FileKind(l.fileKindProject, projectExtensions),
      initialDirectory: ref.read(appDirsProvider).projects,
    );
    if (files.isEmpty || !mounted) return;
    _save(s.copyWith(items: List.unmodifiable([...s.items, for (final f in files) SetlistItem(path: f)])));
  }

  void _remove() {
    final s = _current;
    if (s == null || s.items.isEmpty) return;
    final i = _song.clamp(0, s.items.length - 1);
    _save(s.copyWith(items: List.unmodifiable([...s.items]..removeAt(i))));
    setState(() => _song = (i - 1).clamp(0, 1 << 20));
  }

  void _move(int d) {
    final s = _current;
    if (s == null) return;
    final i = _song;
    final j = i + d;
    if (i < 0 || j < 0 || i >= s.items.length || j >= s.items.length) return;
    _save(s.moved(i, j));
    setState(() => _song = j);
  }

  Future<void> _notes() async {
    final s = _current;
    if (s == null || s.items.isEmpty) return;
    final l = L10n.of(context);
    final i = _song.clamp(0, s.items.length - 1);
    final text = await showTextInputDialog(
      context,
      title: l.setlistNotes,
      initial: s.items[i].notes,
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
    );
    if (text == null || !mounted) return;
    final items = [...s.items];
    items[i] = items[i].copyWith(notes: text.trim());
    _save(s.copyWith(items: List.unmodifiable(items)));
  }

  Future<void> _open() async {
    final s = _current;
    if (s == null || s.items.isEmpty) return;
    final nav = Navigator.of(context);
    if (await openSetlistSong(context, ref, s, _song.clamp(0, s.items.length - 1)) && mounted) nav.maybePop();
  }

  Future<void> _export() async {
    final s = _current;
    if (s == null || s.items.isEmpty) return;
    final l = L10n.of(context);
    final folder = await ref.read(folderDialogProvider)(initialDirectory: ref.read(appDirsProvider).exports);
    if (folder == null || !mounted) return;
    if (!await ProjectActions(context, ref).confirmDiscard() || !mounted) return;
    final before = ref.read(documentProvider).path;
    final done = <String>[];
    final failed = <String>[];
    final doc = ref.read(documentProvider.notifier);
    final digits = ref.read(settingsProvider).uiDigits;
    for (var i = 0; i < s.items.length; i++) {
      final it = s.items[i];
      setState(() => _status = digits(l.setlistExporting(i + 1, s.items.length, it.title)));
      try {
        await doc.open(it.path);
        final base = p.join(folder, '${(i + 1).toString().padLeft(2, '0')} - ${it.title}');
        await renderSong(ref.read, base: base, formats: const [xport.ExportFormat.wav24]);
        done.add('$base.wav');
      } on Object {
        failed.add(it.title);
      }
      if (!mounted) return;
    }
    String? combined;
    if (done.length > 1) {
      combined = p.join(folder, '${s.name}.wav');
      try {
        joinWavs(done, combined, pauses: [for (final it in s.items) it.pause]);
      } on Object {
        combined = null;
      }
    }
    if (before != null) {
      try {
        await doc.open(before);
      } on Object {
        // It was there a minute ago; the user can open it again.
      }
    }
    if (!mounted) return;
    setState(
      () => _status = failed.isEmpty
          ? digits(
              combined == null
                  ? l.setlistExported(done.length)
                  : l.setlistExportedAll(done.length, p.basename(combined)),
            )
          : l.setlistExportFailed(failed.join(', ')),
    );
  }

  String _time(double secs) {
    final m = secs ~/ 60;
    final s = (secs % 60).round();
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final st = ref.watch(settingsProvider);
    final s = _current;
    final items = s?.items ?? const <SetlistItem>[];
    final active = ref.watch(activeSetlistProvider);
    final total = items.fold<double>(0, (sum, it) => sum + (_facts[it.path]?.seconds ?? 0) + it.pause);
    return Mm6Dialog(
      title: l.setlistTitle,
      closeLabel: l.settingsClose,
      width: 720,
      top: Padding(
        padding: const EdgeInsets.only(bottom: Sp.x2),
        child: Text(_status ?? l.setlistIntro, style: t.sm.copyWith(color: c.text2)),
      ),
      bottom: Padding(
        padding: const EdgeInsets.only(top: Sp.x3),
        child: Wrap(
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          children: [
            Mm6Button(label: l.setlistAddSongs, onPressed: s == null ? null : _add),
            Mm6Button(label: l.setlistRemoveSong, onPressed: items.isEmpty ? null : _remove),
            Mm6Button(label: l.setlistUp, onPressed: items.isEmpty || _song <= 0 ? null : () => _move(-1)),
            Mm6Button(
              label: l.setlistDown,
              onPressed: items.isEmpty || _song >= items.length - 1 ? null : () => _move(1),
            ),
            Mm6Button(label: l.setlistNotes, onPressed: items.isEmpty ? null : _notes),
            Mm6Button(label: l.setlistOpenSong, primary: true, onPressed: items.isEmpty ? null : _open),
            Mm6Button(label: l.setlistExport, onPressed: items.isEmpty ? null : _export),
          ],
        ),
      ),
      child: SizedBox(
        height: 380,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 200,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _lists.isEmpty
                        ? Center(
                            child: Text(l.setlistNone, style: t.sm.copyWith(color: c.text3)),
                          )
                        : PickList(
                            label: l.setlistTitle,
                            count: _lists.length,
                            chosen: _list,
                            rowHeight: 28,
                            nameOf: (i) => _lists[i].name,
                            onChoose: (i) => setState(() {
                              _list = i;
                              _song = 0;
                              _peekAll();
                            }),
                            rowBuilder: (context, i) => Container(
                              padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x2),
                              alignment: AlignmentDirectional.centerStart,
                              color: i == _list ? c.surface2 : null,
                              child: Text(_lists[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.sm),
                            ),
                          ),
                  ),
                  const SizedBox(height: Sp.x2),
                  Wrap(
                    spacing: Sp.x1,
                    runSpacing: Sp.x1,
                    children: [
                      Mm6Button(label: l.setlistNew, dense: true, onPressed: _new),
                      Mm6Button(label: l.setlistRename, dense: true, onPressed: s == null ? null : _rename),
                      Mm6Button(label: l.setlistDelete, dense: true, onPressed: s == null ? null : _delete),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              width: 1,
              color: c.hairline,
              margin: const EdgeInsets.symmetric(horizontal: Sp.x3),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (s != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Sp.x2),
                      child: Text(
                        st.uiDigits(l.setlistSummary(items.length, _time(total))),
                        style: t.xs.copyWith(color: c.text3),
                      ),
                    ),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Text(l.setlistEmpty, style: t.sm.copyWith(color: c.text3)),
                          )
                        : PickList(
                            label: s!.name,
                            count: items.length,
                            chosen: _song.clamp(0, items.length - 1),
                            rowHeight: 40,
                            nameOf: (i) => items[i].title,
                            onChoose: (i) => setState(() => _song = i),
                            rowBuilder: (context, i) {
                              final it = items[i];
                              final f = _facts[it.path];
                              final playing = active != null && active.setlist.file == s.file && active.index == i;
                              final missing = !fs.file(it.path).existsSync();
                              return Container(
                                padding: const EdgeInsetsDirectional.only(start: Sp.x2, end: Sp.x3),
                                decoration: BoxDecoration(
                                  color: i == _song ? c.surface2 : null,
                                  border: Border(bottom: BorderSide(color: c.hairline.withValues(alpha: 0.5))),
                                ),
                                child: Row(
                                  children: [
                                    Container(width: 3, height: 24, color: playing ? c.accent : null),
                                    const SizedBox(width: Sp.x2),
                                    SizedBox(
                                      width: 24,
                                      child: Text(st.uiDigits('${i + 1}'), style: t.mono(11).copyWith(color: c.text3)),
                                    ),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            it.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.sm.copyWith(color: missing ? c.recordText : c.text1),
                                          ),
                                          Text(
                                            missing
                                                ? l.setlistMissing
                                                : (it.notes.isEmpty ? p.dirname(it.path) : it.notes),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.xs.copyWith(color: c.text3),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (f != null)
                                      Text(
                                        st.uiDigits(
                                          '${f.key == null ? '' : '${f.key} · '}${f.tempo.toStringAsFixed(f.tempo % 1 == 0 ? 0 : 1)} BPM · ${_time(f.seconds)}',
                                        ),
                                        style: t.mono(11).copyWith(color: c.text2),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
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
