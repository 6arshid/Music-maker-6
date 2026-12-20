import 'dart:ui' show AppExitType;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show MenuBar, MenuItemButton, SubmenuButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/notice.dart';
import '../analysis/audio_tools_dialog.dart';
import '../generate/generate_dialog.dart';
import '../mixing/mix_dialog.dart';
import '../../core/os.dart';
import '../../core/theme/theme.dart';
import '../../design/icon.dart';
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';
import '../about/about_dialog.dart';
import '../channel_rack/rack_state.dart';
import '../design_board/design_board.dart';
import '../help/formats.dart';
import '../help/tour.dart';
import '../narration/narration_prefs.dart';
import '../piano_roll/piano_roll_state.dart';
import '../playlist/playlist_state.dart';
import '../project/version_history_dialog.dart';
import '../setlist/setlist_dialog.dart';
import '../setlist/setlist_model.dart';
import '../project/document.dart';
import '../project/project_actions.dart';
import '../project/templates.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/editor_commands.dart';
import '../shortcuts/run_command.dart';
import '../shortcuts/shortcuts_state.dart';
import '../sync/sync_dialogs.dart';
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart';
import '../workspace/workspace_view.dart' show panelTitle;
import 'transport_state.dart';

/// File / Edit / View / Options / Help.
class AppMenu extends ConsumerWidget {
  const AppMenu({super.key, required this.compact});

  /// One button that holds the five menus.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final narration = ref.watch(narrationPrefsProvider.select((p) => p.enabled));
    ProjectActions actions() => ProjectActions(context, ref);
    // An item is gone by the time its command runs: the menu bar stands in
    // for it.
    void run(AppCommand c) => runCommand(context, ref, c);
    final menus = [
      SubmenuButton(
        menuChildren: [
          _Item(AppCommand.newProject, l.menuNewProject, run),
          SubmenuButton(menuChildren: [_TemplateItems(actions)], child: Text(l.menuNewFromTemplate)),
          _Item(AppCommand.openProject, l.menuOpen, run),
          SubmenuButton(menuChildren: [_RecentItems(actions)], child: Text(l.menuOpenRecent)),
          const _MenuDivider(),
          _Item(AppCommand.saveProject, l.menuSave, run, enabled: _idle),
          _Item(AppCommand.saveProjectAs, l.menuSaveAs, run, enabled: _idle),
          Consumer(
            builder: (_, ref, _) => MenuItemButton(
              onPressed: _idle(ref) ? () => actions().saveAsTemplate() : null,
              child: Text(l.menuSaveAsTemplate),
            ),
          ),
          Consumer(
            builder: (_, ref, _) => MenuItemButton(
              onPressed: _idle(ref) ? () => showVersionHistoryDialog(context, ref) : null,
              child: Text(l.menuVersionHistory),
            ),
          ),
          MenuItemButton(onPressed: () => showSetlistDialog(context), child: Text(l.menuSetlists)),
          Consumer(
            builder: (_, ref, _) {
              final a = ref.watch(activeSetlistProvider);
              return MenuItemButton(
                onPressed: a == null || a.index >= a.setlist.items.length - 1
                    ? null
                    : () => stepSetlist(context, ref, 1),
                child: Text(l.menuNextSong),
              );
            },
          ),
          Consumer(
            builder: (_, ref, _) {
              final a = ref.watch(activeSetlistProvider);
              return MenuItemButton(
                onPressed: a == null || a.index <= 0 ? null : () => stepSetlist(context, ref, -1),
                child: Text(l.menuPreviousSong),
              );
            },
          ),
          // A web page keeps projects in the browser: this one is to keep.
          if (onWeb)
            Consumer(
              builder: (_, ref, _) => MenuItemButton(
                onPressed: _idle(ref) ? () => actions().downloadProject() : null,
                child: Text(l.menuDownloadProject),
              ),
            ),
          const _MenuDivider(),
          _Item(AppCommand.exportAudio, l.menuExportAudio, run),
          _Item(AppCommand.importMidi, l.menuImportMidi, run),
          _Item(AppCommand.exportMidi, l.menuExportMidi, run),
          Consumer(
            builder: (_, ref, _) => MenuItemButton(
              onPressed: _idle(ref) ? () => actions().exportDawProject() : null,
              child: Text(l.menuExportDawProject),
            ),
          ),
          // A web page can neither reach other devices nor close itself.
          if (!onWeb) ...[
            const _MenuDivider(),
            MenuItemButton(onPressed: () => showSyncDialog(context), child: Text(l.syncMenu)),
            const _MenuDivider(),
            MenuItemButton(
              // The system's own key.
              trailingIcon: defaultTargetPlatform == TargetPlatform.windows ? const _KeyText('Alt+F4') : null,
              onPressed: () => ServicesBinding.instance.exitApplication(AppExitType.cancelable),
              child: Text(l.menuExit),
            ),
          ],
        ],
        child: Text(l.menuFile),
      ),
      SubmenuButton(
        menuChildren: [
          _UndoItem(AppCommand.undo, run),
          _UndoItem(AppCommand.redo, run),
          const _MenuDivider(),
          for (final c in const [
            AppCommand.cut,
            AppCommand.copy,
            AppCommand.paste,
            AppCommand.duplicate,
            AppCommand.delete,
            AppCommand.selectAll,
          ])
            _Item(c, commandTitle(l, c), run, enabled: (r) => _canEdit(context, ref, r, c)),
          const _MenuDivider(),
          _Item(AppCommand.history, l.menuHistory, run),
        ],
        child: Text(l.menuEdit),
      ),
      SubmenuButton(
        menuChildren: [
          for (final id in PanelId.values)
            if (panelAvailable(id) && (id != PanelId.narration || narration))
              _Item(
                panelCommand(id),
                panelTitle(l, id),
                run,
                checked: (r) => r.watch(workspaceProvider.select((w) => w.isOpen(id))),
              ),
          const _MenuDivider(),
          _Item(
            AppCommand.maximizePanel,
            l.panelMaximize,
            run,
            checked: (r) => r.watch(workspaceProvider.select((w) => w.filling != null)),
          ),
          MenuItemButton(
            leadingIcon: const _Check(false),
            onPressed: ref.read(workspaceProvider.notifier).reset,
            child: Text(l.menuResetLayout),
          ),
          if (kDebugMode)
            MenuItemButton(
              leadingIcon: const _Check(false),
              onPressed: () => Navigator.of(context).push(DesignBoardRoute()),
              child: Text(l.menuDesignBoard),
            ),
        ],
        child: Text(l.menuView),
      ),
      SubmenuButton(
        menuChildren: [
          MenuItemButton(onPressed: () => showGenerateDialog(context), child: Text(l.genMenu)),
          MenuItemButton(onPressed: () => showMixDialog(context), child: Text(l.mixMenu)),
          MenuItemButton(
            onPressed: () {
              final sel = ref.read(playlistProvider).selection;
              final clip = ref.read(projectProvider).arrangement.clips.where((c) => c.isAudio && sel.contains(c.id));
              if (clip.isEmpty) {
                ref.read(appNoticeProvider.notifier).show(l.toolsSelectClip);
              } else {
                showAudioToolsDialog(context, clip.first.id);
              }
            },
            child: Text(l.toolsMenuSelected),
          ),
        ],
        child: Text(l.menuTools),
      ),
      SubmenuButton(
        menuChildren: [
          _Item(
            AppCommand.metronome,
            l.transportMetronome,
            run,
            checked: (r) => r.watch(transportProvider.select((t) => t.metronome)),
          ),
          _Item(
            AppCommand.countIn,
            l.transportCountIn,
            run,
            checked: (r) => r.watch(transportProvider.select((t) => t.countIn)),
          ),
          _Item(
            AppCommand.loop,
            l.transportLoop,
            run,
            checked: (r) => r.watch(transportProvider.select((t) => t.loop)),
          ),
          _Item(
            AppCommand.typingKeyboard,
            l.prTypingKeys,
            run,
            checked: (r) => r.watch(keyboardPianoProvider.select((k) => k.enabled)),
          ),
          const _MenuDivider(),
          _Item(AppCommand.shortcutList, l.menuKeys, run, checked: (_) => false),
          _Item(AppCommand.settings, l.menuSettings, run, checked: (_) => false),
        ],
        child: Text(l.menuOptions),
      ),
      SubmenuButton(
        menuChildren: [
          _Item(AppCommand.quickGuide, l.menuGuide, run),
          MenuItemButton(onPressed: () => showTour(context, ref), child: Text(l.tourMenu)),
          MenuItemButton(onPressed: () => showFormats(context, ref), child: Text(l.formatsMenu)),
          MenuItemButton(onPressed: () => actions().openSampleSong(), child: Text(l.menuSampleSong)),
          _Item(AppCommand.shortcutList, l.menuKeys, run),
          const _MenuDivider(),
          MenuItemButton(onPressed: () => showMm6AboutDialog(context), child: Text(l.menuAbout)),
        ],
        child: Text(l.menuHelp),
      ),
    ];
    return MenuBar(
      children: compact ? [SubmenuButton(menuChildren: menus, child: Text(l.menuAll))] : menus,
    );
  }
}

/// No project is being opened or saved.
bool _idle(WidgetRef ref) => !ref.watch(documentProvider.select((d) => d.busy));

/// Whether the editor in use has something for [c]. [menu] belongs to the
/// menu bar, [item] to the open item, which follows every change.
bool _canEdit(BuildContext context, WidgetRef menu, WidgetRef item, AppCommand c) {
  item
    ..watch(projectProvider)
    ..watch(clipboardProvider)
    ..watch(pianoRollProvider.select((v) => v.selection))
    ..watch(playlistProvider.select((v) => v.selection))
    ..watch(rackViewProvider.select((v) => v.selected));
  return editorIn(item.watch(activePanelProvider), context, menu)?.can(c) ?? false;
}

/// A command in a menu, with its current key. Built only while its menu is
/// open, so what it watches costs nothing the rest of the time.
class _Item extends ConsumerWidget {
  const _Item(this.command, this.label, this.run, {this.enabled, this.checked});

  final AppCommand command;
  final String label;
  final ValueChanged<AppCommand> run;

  /// Null = always.
  final bool Function(WidgetRef ref)? enabled;

  /// Null = no room for a check mark.
  final bool Function(WidgetRef ref)? checked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = ref.watch(shortcutsProvider.select((m) => m.label(command)));
    return MenuItemButton(
      leadingIcon: checked == null ? null : _Check(checked!(ref)),
      trailingIcon: key == null ? null : _KeyText(key),
      onPressed: enabled?.call(ref) ?? true ? () => run(command) : null,
      child: Text(label),
    );
  }
}

/// Undo and redo say what they take back.
class _UndoItem extends ConsumerWidget {
  const _UndoItem(this.command, this.run);

  final AppCommand command;
  final ValueChanged<AppCommand> run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(projectProvider);
    final l = L10n.of(context);
    final h = ref.read(projectProvider.notifier).history;
    final undo = command == AppCommand.undo;
    final what = undo ? h.undoLabel : h.redoLabel;
    return _Item(
      command,
      what == null ? (undo ? l.menuUndo : l.menuRedo) : (undo ? l.menuUndoWhat(what) : l.menuRedoWhat(what)),
      run,
      enabled: (_) => undo ? h.canUndo : h.canRedo,
    );
  }
}

class _TemplateItems extends ConsumerWidget {
  const _TemplateItems(this.actions);

  final ProjectActions Function() actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final own = ref.watch(userTemplatesProvider);
    return _Items([
      for (final t in BuiltinTemplate.forNew)
        MenuItemButton(onPressed: () => actions().newFromTemplate(t), child: Text(templateTitle(l, t))),
      if (own.isNotEmpty) ...[
        const _MenuDivider(),
        for (final path in own)
          MenuItemButton(
            onPressed: () => actions().newFromTemplateFile(path),
            child: Text(p.basenameWithoutExtension(path)),
          ),
      ],
    ]);
  }
}

class _RecentItems extends ConsumerWidget {
  const _RecentItems(this.actions);

  final ProjectActions Function() actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final recent = ref.watch(recentProjectsProvider);
    final clear = ref.read(recentProjectsProvider.notifier).clear;
    return _Items([
      if (recent.isEmpty) MenuItemButton(child: Text(l.menuRecentEmpty)),
      for (final path in recent)
        MenuItemButton(
          onPressed: () => actions().open(path),
          trailingIcon: Text(p.basename(p.dirname(path)), style: context.type.xs.copyWith(color: context.colors.text3)),
          child: Text(p.basenameWithoutExtension(path)),
        ),
      if (recent.isNotEmpty) ...[
        const _MenuDivider(),
        MenuItemButton(onPressed: clear, child: Text(l.menuRecentClear)),
      ],
    ]);
  }
}

/// Several items as one child of a menu.
class _Items extends StatelessWidget {
  const _Items(this.items);

  final List<Widget> items;

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: items);
}

class _Check extends StatelessWidget {
  const _Check(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 16, child: on ? Mm6Icon(Mm6Icons.check, size: 14, color: context.colors.accentText) : null);
}

class _KeyText extends StatelessWidget {
  const _KeyText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textDirection: TextDirection.ltr,
    style: context.type.mono(11).copyWith(color: context.colors.text3),
  );
}

/// A hairline between groups of menu items.
class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) => Container(
    height: 1,
    margin: const EdgeInsets.symmetric(vertical: Sp.x1),
    color: context.colors.hairline,
  );
}
