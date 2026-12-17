import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/bidi.dart';
import '../../core/notice.dart';
import '../../design/dialog.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../services/file_dialogs.dart';
import '../../services/open_link.dart';
import '../../services/plugin_installer.dart';
import 'plugin_library.dart';

bool _hasExtension(String path, List<String> extensions) {
  final ext = p.extension(path).toLowerCase();
  return ext.length > 1 && extensions.contains(ext.substring(1));
}

/// [path] looks like a plugin, or a ZIP file that may hold some.
bool isPluginPackage(String path) => _hasExtension(path, pluginExtensions);

/// Why a plugin file cannot be used, in the language of the app.
String pluginFileError(L10n l, String error) => error.contains('32-bit') ? l.plugOld : ownDirection(error);

/// Installs [paths], or a file the user picks, and looks for plugins
/// afterwards. An installer program is started when the user agrees.
Future<void> installPlugins(BuildContext context, WidgetRef ref, [List<String>? paths]) async {
  final lib = ref.read(pluginLibraryProvider);
  if (!lib.supported || lib.scanning) return;
  final l = L10n.of(context);
  final notice = ref.read(appNoticeProvider.notifier);
  final library = ref.read(pluginLibraryProvider.notifier);
  var files = paths;
  if (files == null) {
    final kind = FileKind(l.fileKindPlugin, const [...pluginExtensions, ...installerExtensions]);
    final picked = await ref.read(openFileDialogProvider)(kind);
    if (picked == null || !context.mounted) return;
    files = [picked];
  }
  if (files.length == 1 && _hasExtension(files.single, installerExtensions)) {
    return _startInstaller(context, ref, files.single);
  }
  final installer = PluginInstaller(ref.read(engineApiProvider), ref.read(pluginTargetsProvider));
  final result = await runWithProgress(context, l.plugInstalling, () => installer.install(files!));
  if (result.installed.isNotEmpty) {
    notice.show(l.plugInstallDone(result.installed.toSet().map(ownDirection).join(l.listSeparator)));
    await library.scan();
  }
  if (result.failures.isEmpty || !context.mounted) return;
  await showMessageDialog(
    context,
    title: l.plugInstallFailed,
    message: [
      if (result.installed.isNotEmpty)
        l.plugInstallDone(result.installed.toSet().map(ownDirection).join(l.listSeparator)),
      for (final f in result.failures.take(8)) _failure(l, f),
    ].join('\n'),
    okLabel: l.dialogOk,
  );
}

String _failure(L10n l, InstallFailure f) {
  final file = ownDirection(f.file);
  return switch (f.problem) {
    InstallProblem.nothing => l.plugInstallNothing(file),
    InstallProblem.archive => l.plugInstallArchive(file),
    InstallProblem.plugin => '$file: ${pluginFileError(l, f.detail)}',
    InstallProblem.write => l.plugInstallWrite(file, ownDirection(f.detail)),
  };
}

Future<void> _startInstaller(BuildContext context, WidgetRef ref, String path) async {
  final l = L10n.of(context);
  final name = ownDirection(p.basename(path));
  final notice = ref.read(appNoticeProvider.notifier);
  final open = ref.read(openLinkProvider);
  final start = await showChoiceDialog<bool>(
    context,
    title: l.plugInstallerTitle,
    message: l.plugInstallerMessage(name),
    closeLabel: l.dialogCancel,
    choices: [Choice(false, l.dialogCancel), Choice(true, l.plugInstallerStart, primary: true)],
  );
  if (start != true) return;
  await open(Uri.file(path)) ? notice.show(l.plugInstallerRunning) : notice.warn(l.plugInstallerFailed(name));
}
