import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../instruments/channel_window.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/editor_commands.dart';
import '../workspace/workspace_state.dart';
import 'channel_rack.dart' show renameChannelDialog;
import 'mini_roll.dart' show isStepLike;
import 'rack_state.dart';

/// The Channel Rack's commands: they work on the selected channels and
/// their notes in the current pattern.
class RackCommands implements EditorCommands {
  RackCommands(this.context, this.ref) : l = L10n.of(context);

  final BuildContext context;
  final WidgetRef ref;
  final L10n l;

  RackViewNotifier get _vn => ref.read(rackViewProvider.notifier);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  Project get _project => ref.read(projectProvider);
  AppNotice get _notice => ref.read(appNoticeProvider.notifier);

  /// The selected channels that (still) exist, from top to bottom.
  List<Channel> get selected {
    final sel = ref.read(rackViewProvider).selected;
    if (sel.isEmpty) return const [];
    return [
      for (final c in _project.channels)
        if (sel.contains(c.id)) c,
    ];
  }

  List<Channel> get _shown => ref.read(rackViewProvider).shownOf(_project.channels);

  List<Note> _notesOf(Channel c) => _project.pattern.notesOf(c.id);

  @override
  bool can(AppCommand c) => switch (c) {
    AppCommand.cut || AppCommand.copy || AppCommand.delete => selected.any((x) => _notesOf(x).isNotEmpty),
    AppCommand.paste => selected.isNotEmpty && ref.read(clipboardProvider) is CopiedNotes,
    AppCommand.duplicate ||
    AppCommand.muteChannel ||
    AppCommand.soloChannel ||
    AppCommand.renameChannel ||
    AppCommand.channelSettings => selected.isNotEmpty,
    AppCommand.channelUp => selected.isNotEmpty && selected.first.id != _project.channels.first.id,
    AppCommand.channelDown => selected.isNotEmpty && selected.last.id != _project.channels.last.id,
    AppCommand.selectAll || AppCommand.selectNext || AppCommand.selectPrevious => _shown.isNotEmpty,
    _ => false,
  };

  @override
  void run(AppCommand c) {
    switch (c) {
      case AppCommand.selectAll:
        _vn.selectAll(_shown.map((x) => x.id));
        return;
      case AppCommand.selectNext:
        selectBeside(1);
        return;
      case AppCommand.selectPrevious:
        selectBeside(-1);
        return;
      default:
    }
    final some = selected;
    if (some.isEmpty) {
      if (c.scope == CommandScope.channelRack || _editing.contains(c)) _notice.show(l.selectChannelFirst);
      return;
    }
    final ids = {for (final x in some) x.id};
    switch (c) {
      case AppCommand.cut:
        if (_copy(some)) _clear(some, l.histCutNotes);
      case AppCommand.copy:
        _copy(some);
      case AppCommand.paste:
        _paste(some);
      case AppCommand.duplicate:
        final copies = _pn.cloneChannels(ids);
        _vn.selectAll(copies);
        _revealChannel(copies.lastOrNull);
      case AppCommand.delete:
        _clear(some, l.histClear);
      case AppCommand.muteChannel:
        _pn.toggleMutes(ids);
      case AppCommand.soloChannel:
        _pn.toggleSolos(ids);
      case AppCommand.channelUp:
        _pn.moveChannels(ids, -1);
        _revealChannel(some.first.id);
      case AppCommand.channelDown:
        _pn.moveChannels(ids, 1);
        _revealChannel(some.last.id);
      case AppCommand.channelSettings:
        openChannelWindow(ref, some.first.id);
      case AppCommand.renameChannel:
        renameChannelDialog(context, ref, some.first);
      default:
    }
  }

  static const _editing = {AppCommand.cut, AppCommand.copy, AppCommand.paste, AppCommand.duplicate, AppCommand.delete};

  void _clear(List<Channel> channels, String label) =>
      _pn.setNotesOf({for (final c in channels) c.id: const []}, label: label);

  bool _copy(List<Channel> channels) {
    final copied = CopiedNotes([for (final c in channels) _notesOf(c)]);
    if (copied.count == 0) return false;
    ref.read(clipboardProvider.notifier).put(copied);
    _notice.show(l.copiedNotes(ref.read(settingsProvider).uiDigits('${copied.count}')), lasting: AppNotice.brief);
    return true;
  }

  /// A channel gets the copied notes instead of its own: the notes of one
  /// channel go to every selected one, those of several channels to as many
  /// from the first selected one on.
  void _paste(List<Channel> some) {
    switch (ref.read(clipboardProvider)) {
      case null:
        _notice.show(l.pasteNothing);
      case CopiedClips():
        _notice.show(l.pasteNeedsNotes);
      case CopiedNotes(:final parts) when parts.length == 1:
        _pn.setNotesOf({for (final c in some) c.id: parts.first}, label: l.histPasteNotes);
      case CopiedNotes(:final parts):
        final shown = _shown;
        final from = math.max(0, shown.indexWhere((c) => c.id == some.first.id));
        final targets = shown.skip(from).take(parts.length).toList();
        _pn.setNotesOf({for (final (i, c) in targets.indexed) c.id: parts[i]}, label: l.histPasteNotes);
        _vn.selectAll(targets.map((c) => c.id));
    }
  }

  /// Selects the channel above or below ([extend]: as well); the first or
  /// last one when none is selected.
  void selectBeside(int dir, {bool extend = false}) {
    final shown = _shown;
    if (shown.isEmpty) return;
    final sel = ref.read(rackViewProvider).selected;
    bool chosen(Channel c) => sel.contains(c.id);
    final at = dir > 0 ? shown.lastIndexWhere(chosen) : shown.indexWhere(chosen);
    final next = at < 0 ? (dir > 0 ? 0 : shown.length - 1) : (at + dir).clamp(0, shown.length - 1);
    _vn
      ..selectAll({if (extend) ...sel, shown[next].id})
      ..reveal(next);
    final c = shown[next];
    announce(context, c.params.mute ? l.spokenMuted(c.name) : c.name);
  }

  void _revealChannel(int? id) {
    final i = _shown.indexWhere((c) => c.id == id);
    if (i >= 0) _vn.reveal(i);
  }

  /// Moves the step cursor along the selected channel (the first one when
  /// none is selected) and brings it up if it was hidden.
  void moveCursor(int dir, int steps) {
    final channel = selected.firstOrNull ?? _shown.firstOrNull;
    if (channel == null || steps <= 0) return;
    final v = ref.read(rackViewProvider);
    if (!v.selected.contains(channel.id)) _vn.select(channel.id);
    final at = v.cursor;
    final next = at == null ? (dir > 0 ? 0 : steps - 1) : (at + dir) % steps;
    _vn.setCursor(next);
    _revealChannel(channel.id);
    _announceStep(next, _project.pattern.stepNote(channel.id, next) != null);
  }

  void _announceStep(int step, bool on) {
    final name = l.stepN(ref.read(settingsProvider).uiDigits('${step + 1}'));
    announce(context, '$name · ${on ? l.fxOn : l.fxOff}');
  }

  /// Turns the step under the cursor on or off in the selected channels; a
  /// channel that plays a melody opens in the piano roll instead. False =
  /// there is no cursor.
  bool toggleStep(int steps) {
    final at = ref.read(rackViewProvider).cursor;
    final some = selected;
    if (at == null || at >= steps || some.isEmpty) return false;
    final pattern = _project.pattern;
    final inSteps = some.where((c) => isStepLike(pattern.notesOf(c.id)));
    if (inSteps.isEmpty) {
      ref.read(workspaceProvider.notifier).show(PanelId.pianoRoll);
      return true;
    }
    final on = inSteps.any((c) => pattern.stepNote(c.id, at) == null);
    for (final c in inSteps) {
      _pn.setStep(c.id, at, on, mergeKey: 'cursor');
    }
    _pn.seal();
    _announceStep(at, on);
    return true;
  }
}
