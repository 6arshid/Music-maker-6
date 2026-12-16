import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/editor_commands.dart';
import '../transport/transport_state.dart';
import '../workspace/spoken_names.dart';
import 'note_tools.dart';
import 'piano_roll_state.dart';

/// The piano roll's commands: they work on the channel it shows.
class PianoRollCommands implements EditorCommands {
  PianoRollCommands(this.ref, this.l);

  final WidgetRef ref;
  final L10n l;

  int? get _channel => ref.read(liveTargetProvider);
  PianoRollView get _v => ref.read(pianoRollProvider);
  PianoRollNotifier get _rn => ref.read(pianoRollProvider.notifier);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  AppNotice get _notice => ref.read(appNoticeProvider.notifier);

  List<Note> get _notes => switch (_channel) {
    final id? => ref.read(projectProvider).pattern.notesOf(id),
    null => const [],
  };

  /// The selected notes that (still) exist.
  List<Note> get selected {
    final sel = _v.selection;
    if (sel.isEmpty) return const [];
    return [
      for (final n in _notes)
        if (sel.contains(n)) n,
    ];
  }

  /// Grid of keyboard moves and quantizing: not finer than a half step.
  int get step => math.max(_v.snap.ticks, stepTicks ~/ 2);

  static const _tools = {
    AppCommand.toolDraw: RollTool.draw,
    AppCommand.toolPaint: RollTool.paint,
    AppCommand.toolSelect: RollTool.select,
    AppCommand.toolErase: RollTool.erase,
  };

  @override
  bool can(AppCommand c) => switch (c) {
    AppCommand.cut || AppCommand.copy || AppCommand.duplicate || AppCommand.delete => selected.isNotEmpty,
    AppCommand.paste => _channel != null && ref.read(clipboardProvider) is CopiedNotes,
    AppCommand.selectAll ||
    AppCommand.selectNext ||
    AppCommand.selectPrevious ||
    AppCommand.quantize => _notes.isNotEmpty,
    AppCommand.zoomIn || AppCommand.zoomOut || AppCommand.zoomFit => true,
    _ => _tools.containsKey(c),
  };

  @override
  void run(AppCommand c) {
    switch (c) {
      case AppCommand.cut:
        if (_copy()) deleteSelected(label: l.histCutNotes);
      case AppCommand.copy:
        _copy();
      case AppCommand.paste:
        _paste();
      case AppCommand.duplicate:
        _add(selected, l.prDuplicate);
      case AppCommand.delete:
        deleteSelected();
      case AppCommand.selectAll:
        _rn.select(_notes);
        saySelected();
      case AppCommand.selectNext:
        _selectBeside(1);
      case AppCommand.selectPrevious:
        _selectBeside(-1);
      case AppCommand.quantize:
        apply(l.prQuantize, (n) => quantize(n, step));
      case AppCommand.zoomIn:
        _rn.zoomStep(1.25, at: _anchor);
      case AppCommand.zoomOut:
        _rn.zoomStep(1 / 1.25, at: _anchor);
      case AppCommand.zoomFit:
        _fit();
      default:
        if (_tools[c] case final tool?) _rn.set((v) => v.copyWith(tool: tool));
    }
  }

  /// Tells a screen reader what is selected now.
  void saySelected() {
    final notes = selected;
    if (notes.isNotEmpty) say(ref, SpokenNames.of(ref, l).notes(notes));
  }

  /// Changes the selected notes (all notes when none is selected) and
  /// keeps the result selected.
  void apply(String label, List<Note> Function(List<Note>) f) {
    final id = _channel;
    if (id == null) return;
    final notes = _notes;
    final some = selected;
    final targets = some.isEmpty ? notes : some;
    if (targets.isEmpty) return;
    final changed = f(targets);
    final sel = _v.selection;
    final rest = some.isEmpty ? const <Note>[] : notes.where((n) => !sel.contains(n)).toList();
    _pn.setNotes(id, insertNotes(rest, changed), label: label);
    if (some.isNotEmpty) _rn.select(changed);
  }

  void deleteSelected({String? label}) {
    final id = _channel;
    final sel = _v.selection;
    if (id == null || selected.isEmpty) return;
    say(ref, label ?? l.prDeleteNotes);
    _pn.setNotes(id, [
      for (final n in _notes)
        if (!sel.contains(n)) n,
    ], label: label ?? l.prDeleteNotes);
    _rn.clearSelection();
  }

  bool _copy() {
    final notes = selected;
    if (notes.isEmpty) return false;
    ref.read(clipboardProvider.notifier).put(CopiedNotes([notes]));
    _notice.show(l.copiedNotes(ref.read(settingsProvider).uiDigits('${notes.length}')), lasting: AppNotice.brief);
    return true;
  }

  void _paste() {
    switch (ref.read(clipboardProvider)) {
      case null:
        _notice.show(l.pasteNothing);
      case CopiedClips():
        _notice.show(l.pasteNeedsNotes);
      case CopiedNotes(:final parts):
        _add(parts.firstWhere((p) => p.isNotEmpty, orElse: () => const []), l.histPasteNotes);
    }
  }

  /// Puts [notes] into the pattern: where they were, or behind the ones
  /// that are there already.
  void _add(List<Note> notes, String label) {
    final id = _channel;
    if (id == null || notes.isEmpty) return;
    final ts = ref.read(transportProvider);
    final have = _notes;
    final placed = placeNotes(
      have,
      notes,
      span: repeatSpanOf(notes, grid: step, beat: ts.ticksPerBeat, bar: ts.ticksPerBar),
      limit: maxPatternSteps * stepTicks,
    );
    if (placed.isEmpty) {
      _notice.warn(l.pasteNoRoom);
      return;
    }
    _pn.setNotes(id, insertNotes(have, placed), label: label);
    _rn
      ..select(placed)
      ..reveal(placed);
    saySelected();
  }

  void _selectBeside(int dir) {
    final notes = sortNotes(_notes);
    if (notes.isEmpty) return;
    final sel = _v.selection;
    final at = dir > 0 ? notes.lastIndexWhere(sel.contains) : notes.indexWhere(sel.contains);
    final next = at < 0 ? (dir > 0 ? 0 : notes.length - 1) : (at + dir).clamp(0, notes.length - 1);
    _rn
      ..select([notes[next]])
      ..reveal([notes[next]]);
    saySelected();
  }

  /// What stays in place while zooming: the selection.
  int? get _anchor {
    final notes = selected;
    return notes.isEmpty ? null : notes.map((n) => n.start).reduce(math.min);
  }

  void _fit() {
    final notes = _notes;
    _rn.fit(
      ref.read(projectProvider).pattern.lengthTicks,
      low: notes.isEmpty ? null : notes.map((n) => n.key).reduce(math.min),
      high: notes.isEmpty ? null : notes.map((n) => n.key).reduce(math.max),
    );
  }
}
