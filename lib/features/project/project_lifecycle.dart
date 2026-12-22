import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../services/native_window.dart';
import '../help/tour.dart';
import '../plugins/plugin_library.dart';
import '../workspace/saved_layout.dart';
import '../workspace/workspace_state.dart';
import 'autosave.dart';
import 'versions.dart';
import 'document.dart';
import 'project_actions.dart';

/// Whether the shell runs its startup tasks: crash recovery, autosave, the
/// project named on the command line and the tour.
/// Off in widget tests.
final startupTasksProvider = Provider<bool>((ref) => true);

/// A file to open at startup (a double-clicked `.mm6`, or one opened with
/// the app); set by main().
final startupFileProvider = Provider<String?>((ref) => null);

enum _Recover { recover, discard, later }

/// Owns the project's life around the shell: the window title, the
/// unsaved-changes question when the app closes, autosave and crash
/// recovery, and the file to open at startup.
class ProjectLifecycle extends ConsumerStatefulWidget {
  const ProjectLifecycle({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ProjectLifecycle> createState() => _ProjectLifecycleState();
}

class _ProjectLifecycleState extends ConsumerState<ProjectLifecycle> {
  late final AppLifecycleListener _lifecycle;
  bool _exiting = false;

  bool get _tasks => ref.read(startupTasksProvider);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    if (_tasks) WidgetsBinding.instance.addPostFrameCallback((_) => _startup());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<AppExitResponse> _onExitRequested() async {
    if (_exiting || !mounted) return AppExitResponse.cancel;
    _exiting = true;
    try {
      if (ref.read(documentProvider).busy) return AppExitResponse.cancel;
      if (!await ProjectActions(context, ref).confirmDiscard()) return AppExitResponse.cancel;
      ref.read(autosaveProvider).shutdown();
      try {
        final saved = SavedLayout.save(
          ref.read(sharedPreferencesProvider),
          ref.read(workspaceProvider.notifier).lasting,
        );
        await saved.timeout(const Duration(seconds: 2));
      } on Exception {
        // A layout that cannot be saved must not keep the app open.
      }
      return AppExitResponse.exit;
    } finally {
      _exiting = false;
    }
  }

  Future<void> _startup() async {
    if (ref.read(pluginLibraryProvider.notifier).newlyBlocked case final culprit?) {
      ref.read(appNoticeProvider.notifier).warn(L10n.of(context).plugBlockedNotice(culprit.name));
    }
    final left = await ref.read(autosaveProvider).start();
    ref.read(versionKeeperProvider).start();
    for (final w in left) {
      if (!mounted) return;
      if (await _offerRecovery(w)) return;
    }
    final file = ref.read(startupFileProvider);
    if (!mounted) return;
    if (file != null) {
      await ProjectActions(context, ref).open(file);
    } else if (left.isEmpty) {
      await showTourAtStart(context, ref);
    }
  }

  /// Offers work left by a crash; true when it was recovered.
  Future<bool> _offerRecovery(LeftWork w) async {
    final l = L10n.of(context);
    final s = ref.read(settingsProvider);
    final t = w.savedAt;
    String two(int v) => v.toString().padLeft(2, '0');
    final when = s.uiDigits('${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}');
    final name = w.projectPath == null ? l.docUntitled : p.basenameWithoutExtension(w.projectPath!);
    final choice = await showChoiceDialog<_Recover>(
      context,
      title: l.recoverTitle,
      message: l.recoverMessage(name, when),
      closeLabel: l.recoverLater,
      choices: [
        Choice(_Recover.discard, l.recoverDiscard, leading: true),
        Choice(_Recover.later, l.recoverLater),
        Choice(_Recover.recover, l.recoverRecover, primary: true),
      ],
    );
    if (!mounted) return false;
    switch (choice) {
      case _Recover.discard:
        AutosaveController.forget(w);
        return false;
      case _Recover.recover:
        try {
          final work = await AutosaveController.read(w);
          if (!mounted) return false;
          ref.read(documentProvider.notifier).load(work.project, work.song, path: work.path, unsaved: true);
          AutosaveController.forget(w);
          ref.read(appNoticeProvider.notifier).show(l.recoverDone(name));
          return true;
        } on Object catch (e) {
          if (mounted) {
            await showMessageDialog(
              context,
              title: l.recoverTitle,
              message: l.recoverFailed('$e'),
              okLabel: l.dialogOk,
            );
          }
          return false;
        }
      case _Recover.later || null:
        return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = ref.watch(documentProvider);
    final l = L10n.of(context);
    if (_tasks) {
      unawaited(
        ref.read(nativeTitleProvider).set('${doc.dirty ? '*' : ''}${doc.name ?? l.docUntitled} — Edner records 6'),
      );
    }
    return widget.child;
  }
}
