import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/bidi.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../l10n/app_localizations.dart';
import '../../services/file_dialogs.dart';
import '../settings/settings_dialog.dart';
import 'plugin_install.dart';
import 'plugin_library.dart';

/// Where plugins are looked for, what was found and what was switched off.
class PluginSettings extends ConsumerWidget {
  const PluginSettings({super.key});

  Future<void> _addFolder(WidgetRef ref) async {
    final n = ref.read(pluginLibraryProvider.notifier);
    final last = ref.read(pluginLibraryProvider).folders.lastOrNull;
    final path = await ref.read(folderDialogProvider)(initialDirectory: last);
    if (path == null) return;
    n.addFolder(path);
    await n.scan();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final lib = ref.watch(pluginLibraryProvider);
    final n = ref.read(pluginLibraryProvider.notifier);
    final progress = lib.progress;

    Widget path(String text) => Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.mono(11).copyWith(color: c.text2),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.plugInstalled,
          hint: l.plugScanHint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  progress == null
                      ? (lib.scanned ? l.plugFound(s.uiDigits('${lib.plugins.length}')) : l.plugNever)
                      : progress.total == 0
                      ? l.plugLooking
                      : l.plugScanning(
                          s.uiDigits('${progress.done + 1}'),
                          s.uiDigits('${progress.total}'),
                          ownDirection(progress.file),
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.sm.copyWith(color: c.text2),
                ),
              ),
              const SizedBox(width: Sp.x2),
              progress == null
                  ? Mm6Button(label: l.plugScan, dense: true, onPressed: () => unawaited(n.scan()))
                  : Mm6Button(label: l.plugStop, dense: true, onPressed: n.stopScan),
            ],
          ),
        ),
        SettingsRow(
          label: l.plugInstall,
          hint: l.plugInstallHint,
          child: Mm6Button(
            label: l.plugInstallPick,
            dense: true,
            onPressed: lib.scanning ? null : () => unawaited(installPlugins(context, ref)),
          ),
        ),
        SettingsRow(
          label: l.plugFolders,
          hint: l.plugFoldersHint,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [for (final f in lib.systemFolders) path(f)],
            ),
          ),
        ),
        SettingsRow(
          label: l.plugMyFolders,
          child: Mm6Button(
            label: l.plugAddFolder,
            dense: true,
            onPressed: lib.scanning ? null : () => unawaited(_addFolder(ref)),
          ),
        ),
        for (final f in lib.folders)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: Sp.x3, top: 2, bottom: 2),
            child: Row(
              children: [
                Expanded(child: path(f)),
                const SizedBox(width: Sp.x2),
                Mm6Button(
                  label: l.plugRemoveFolder,
                  semanticLabel: '${l.plugRemoveFolder}: $f',
                  dense: true,
                  onPressed: lib.scanning
                      ? null
                      : () {
                          n.removeFolder(f);
                          unawaited(n.scan());
                        },
                ),
              ],
            ),
          ),
        for (final x in lib.blocked)
          SettingsRow(
            label: '${l.plugSwitchedOff}: ${ownDirection(x.name)}',
            hint: l.plugSwitchedOffHint,
            child: Mm6Button(
              label: l.plugAllow,
              semanticLabel: '${l.plugAllow}: ${x.name}',
              dense: true,
              onPressed: () => n.unblock(x.ref),
            ),
          ),
        if (lib.failed.isNotEmpty) ...[
          SettingsRow(
            label: l.plugUnreadable(s.uiDigits('${lib.failed.length}')),
            child: Mm6Button(
              label: l.plugScanAll,
              dense: true,
              onPressed: lib.scanning ? null : () => unawaited(n.scan(all: true)),
            ),
          ),
          for (final f in lib.failed.take(8))
            SettingsNote('${ownDirection(p.basename(f.path))}: ${pluginFileError(l, f.error ?? '')}'),
        ],
      ],
    );
  }
}
