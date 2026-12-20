import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/bidi.dart';
import '../../core/error_log.dart';
import '../../core/notice.dart';
import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../model/media.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/reveal.dart';
import '../../services/storage.dart';
import '../browser/browser_state.dart';
import '../narration/narration_prefs.dart';
import '../project/autosave.dart';
import '../project/document.dart';
import '../shortcuts/editor_commands.dart';
import 'settings_dialog.dart';

/// Looks for files nobody needs; replaced in tests.
final storageMeterProvider = Provider<Future<StorageReport> Function(StorageQuery)>((ref) => measureStorage);

/// What is in use right now, for [measureStorage].
StorageQuery storageQuery(WidgetRef ref) {
  final dirs = ref.read(appDirsProvider);
  final used = <String>{};
  final seen = Set<Project>.identity();
  void add(Project x) {
    if (seen.add(x)) used.addAll(x.mediaFiles.keys);
  }

  final history = ref.read(projectProvider.notifier).history;
  add(ref.read(projectProvider));
  for (final e in [...history.entries, ...history.redoEntries]) {
    add(e.before);
    add(e.after);
  }
  if (ref.read(clipboardProvider) case final CopiedClips copied) {
    for (final c in copied.clips) {
      if (c.sampleId case final id? when id.startsWith(fileScheme)) used.add(id.substring(fileScheme.length));
    }
  }
  final browser = ref.read(browserPrefsProvider);
  return StorageQuery(
    media: dirs.media,
    narration: dirs.narration,
    autosave: dirs.autosave,
    versions: dirs.versions,
    ownSession: ref.read(autosaveProvider).session,
    used: used,
    keepWithin: [
      for (final f in [...browser.favorites, ...browser.folders])
        // A folder that holds ours (Music, say) keeps nothing in it.
        if (!_holds(f, dirs.media) && !_holds(f, dirs.narration)) f,
    ],
    projects: [?ref.read(documentProvider).path, ...ref.read(recentProjectsProvider)],
    projectFolders: [dirs.projects, dirs.templates],
  );
}

bool _holds(String outer, String inner) => p.equals(outer, inner) || p.isWithin(outer, inner);

/// The room stored files take, and how to get it back.
class StorageSettings extends ConsumerStatefulWidget {
  const StorageSettings({super.key});

  @override
  ConsumerState<StorageSettings> createState() => _StorageSettingsState();
}

class _StorageSettingsState extends ConsumerState<StorageSettings> {
  StorageReport? _report;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_measure);
  }

  Future<void> _measure() async {
    if (!mounted) return;
    final report = await ref.read(storageMeterProvider)(storageQuery(ref));
    if (mounted) setState(() => _report = report);
  }

  /// [pick] chooses from a new look at the files: the project may have
  /// changed since the last one.
  Future<void> _clear(List<StoredFile> Function(StorageReport) pick, String folder, {bool ask = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final report = await ref.read(storageMeterProvider)(storageQuery(ref));
      if (!mounted) return;
      final files = pick(report);
      final l = L10n.of(context);
      if (ask && files.isNotEmpty) {
        final ok = await showConfirmDialog(
          context,
          title: l.setStorageTakesTitle,
          message: l.setStorageTakesMessage(
            ref.read(settingsProvider).uiDigits('${files.length}'),
            _size(StorageReport.sizeOf(files)),
          ),
          okLabel: l.setStorageDelete,
          cancelLabel: l.dialogCancel,
        );
        if (!ok || !mounted) return;
      }
      final freed = await deleteStored(files, folder);
      if (mounted) ref.read(appNoticeProvider.notifier).show(l.setStorageFreed(_size(freed)));
      await _measure();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _size(int bytes) {
    final mb = bytes / (1024 * 1024);
    final text = mb >= 1024
        ? '${(mb / 1024).toStringAsFixed(1)} GB'
        : (mb >= 10 || mb == 0 ? '${mb.round()} MB' : '${mb < 0.1 ? 0.1 : mb.toStringAsFixed(1)} MB');
    return ownDirection(ref.read(settingsProvider).uiDigits(text));
  }

  Widget _row(
    L10n l, {
    required String label,
    required String hint,
    required int? size,
    required List<StoredFile> unused,
    required VoidCallback onClear,
  }) => SettingsRow(
    label: label,
    hint: hint,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(switch (size) {
          null => l.setStorageMeasuring,
          0 => l.setStorageEmpty,
          _ when unused.isEmpty => l.setStorageAllUsed(_size(size)),
          _ => l.setStorageUnused(_size(size), _size(StorageReport.sizeOf(unused))),
        }, style: context.type.sm.copyWith(color: context.colors.text2)),
        const SizedBox(width: Sp.x2),
        Mm6Button(
          label: l.setStorageClear,
          semanticLabel: '$label: ${l.setStorageClear}',
          dense: true,
          onPressed: _busy || unused.isEmpty ? null : onClear,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final dirs = ref.watch(appDirsProvider);
    final narration = ref.watch(narrationPrefsProvider.select((x) => x.enabled));
    final errors = ref.watch(errorLogProvider).file;
    final hasErrors = errors.existsSync();
    final r = _report;
    final blocked = r != null && r.unreadable.isNotEmpty && (narration || r.unreadable.first.endsWith('.json'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(
          l,
          label: l.setStorageMedia,
          hint: l.setStorageMediaHint,
          size: r?.mediaSize,
          unused: r?.unusedMedia ?? const [],
          onClear: () => _clear((x) => x.unusedMedia, dirs.media),
        ),
        if (narration)
          _row(
            l,
            label: l.setStorageTakes,
            hint: l.setStorageTakesHint,
            size: r?.narrationSize,
            unused: r?.unusedTakes ?? const [],
            onClear: () => _clear((x) => x.unusedTakes, dirs.narration, ask: true),
          ),
        if (r != null && r.otherSession) SettingsNote(l.setStorageOther),
        if (blocked) SettingsNote(l.setStorageUnreadable(ownDirection(p.basename(r.unreadable.first)))),
        SettingsRow(
          label: l.setErrorLog,
          hint: l.setErrorLogHint,
          child: hasErrors
              ? Mm6Button(
                  label: onWeb ? l.webDownload : l.browserShowInFolder,
                  semanticLabel: '${l.setErrorLog}: ${onWeb ? l.webDownload : l.browserShowInFolder}',
                  dense: true,
                  onPressed: () => ref.read(revealFileProvider)(errors.path),
                )
              : Text(l.setErrorLogEmpty, style: context.type.sm.copyWith(color: context.colors.text2)),
        ),
      ],
    );
  }
}
