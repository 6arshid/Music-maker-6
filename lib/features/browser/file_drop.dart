import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../design/hint.dart';
import '../../l10n/app_localizations.dart';
import '../../services/native_window.dart';
import '../plugins/plugin_install.dart';
import '../plugins/plugin_library.dart';
import '../project/document.dart';
import 'browser_actions.dart';
import 'browser_drop.dart';
import 'browser_model.dart';

/// Files dragged into the window from Explorer. Sounds go where browser
/// rows go (every [BrowserDropTarget] under [child]); a project, a MIDI
/// file or a plugin can be dropped anywhere. Nothing is taken while a dialog is open.
class FileDropArea extends ConsumerStatefulWidget {
  const FileDropArea({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<FileDropArea> createState() => _FileDropAreaState();
}

/// What dropping the files at a place would do.
typedef _Plan = ({BrowserDropTargetState? target, List<BrowserEntry> entries, List<String> plugins});

class _FileDropAreaState extends ConsumerState<FileDropArea> implements FileDragListener {
  late final HintNotifier _hints = ref.read(hintProvider.notifier);
  BrowserDropTargetState? _target;
  String? _hint;

  @override
  void initState() {
    super.initState();
    NativeFileDrag.listen(this);
  }

  @override
  void dispose() {
    NativeFileDrag.stop(this);
    super.dispose();
  }

  /// Null when nothing here takes the files.
  _Plan? _plan(List<String> paths, Offset global) {
    if (ModalRoute.of(context)?.isCurrent == false || ref.read(documentProvider).busy) return null;
    final entries = [for (final path in paths) ?BrowserEntry.at(path, folder: false)];
    for (final kind in const [EntryKind.project, EntryKind.midi]) {
      final file = entries.where((e) => e.kind == kind).firstOrNull;
      if (file != null) return (target: null, entries: [file], plugins: const []);
    }
    final plugins = paths.where(isPluginPackage).toList();
    if (plugins.isNotEmpty && ref.read(pluginLibraryProvider).supported) {
      return (target: null, entries: const [], plugins: plugins);
    }
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hits, global, View.of(context).viewId);
    for (final hit in hits.path) {
      if (hit.target case RenderMetaData(metaData: final BrowserDropTargetState target)) {
        final wanted = target.wanted(entries);
        if (wanted.isNotEmpty) return (target: target, entries: wanted, plugins: const []);
      }
    }
    return null;
  }

  Offset _logical(Offset physical) => physical / View.of(context).devicePixelRatio;

  void _show(_Plan? plan, Offset global) {
    if (_target != plan?.target) _target?.withdraw();
    _target = plan?.target;
    _target?.offer(plan!.entries, global);
    final l = L10n.of(context);
    final hint = plan == null || plan.target != null
        ? null
        : plan.plugins.isNotEmpty
        ? l.fileDropPlugin(plan.plugins.map(p.basenameWithoutExtension).join(l.listSeparator))
        : switch (plan.entries.single) {
            BrowserEntry(kind: EntryKind.project, :final path) => l.fileDropOpen(p.basenameWithoutExtension(path)),
            BrowserEntry(:final path) => l.fileDropMidi(p.basenameWithoutExtension(path)),
          };
    if (hint == _hint) return;
    if (_hint case final old?) _hints.clear(old);
    if (hint != null) _hints.show(hint);
    _hint = hint;
  }

  @override
  bool onFileDrag(List<String> paths, Offset at) {
    if (!mounted) return false;
    final global = _logical(at);
    final plan = _plan(paths, global);
    _show(plan, global);
    return plan != null;
  }

  @override
  void onFileDragLeave() {
    if (mounted) _show(null, Offset.zero);
  }

  @override
  void onFileDrop(List<String> paths, Offset at) {
    if (!mounted) return;
    final global = _logical(at);
    final plan = _plan(paths, global);
    _show(null, global);
    if (plan == null) return;
    if (plan.target case final target?) {
      target.take(plan.entries, global);
    } else if (plan.plugins.isNotEmpty) {
      unawaited(installPlugins(context, ref, plan.plugins));
    } else {
      unawaited(activateEntry(context, ref, plan.entries.single));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
