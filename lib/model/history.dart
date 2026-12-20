import 'package:flutter/foundation.dart';

/// One undoable edit: the project before and after, with a label for the
/// Edit menu and the history list. Projects are immutable and share
/// structure, so keeping both states is cheap.
@immutable
class HistoryEntry<T> {
  const HistoryEntry({
    required this.id,
    required this.label,
    required this.before,
    required this.after,
    this.mergeKey,
    required this.at,
  });

  /// Unique within its history; a merged edit gets a new one, so "the state
  /// when the project was saved" can be told from any later state.
  final int id;
  final String label;
  final T before;
  final T after;

  /// Consecutive edits with the same key (e.g. one knob drag) merge into a
  /// single undo step.
  final Object? mergeKey;
  final DateTime at;
}

/// Undo/redo stack of [HistoryEntry]s with a size limit and merging.
class History<T> {
  History({this.limit = 0, this.mergeWindow = const Duration(milliseconds: 1500)});

  /// Most steps kept; 0 keeps every step (undo is unlimited).
  final int limit;
  final Duration mergeWindow;
  final List<HistoryEntry<T>> _undo = [];
  final List<HistoryEntry<T>> _redo = [];
  int _nextId = 1;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.label;

  /// Done steps, oldest first.
  List<HistoryEntry<T>> get entries => List.unmodifiable(_undo);

  /// Undone steps in redo order (the next redo first).
  List<HistoryEntry<T>> get redoEntries => List.unmodifiable(_redo.reversed);

  /// Names the current state: the id of the newest done step; 0 at the
  /// start of the history, or once old steps were dropped and everything
  /// left is undone, the id of the newest dropped step.
  int get topId => _undo.isEmpty ? _baseId : _undo.last.id;
  int _baseId = 0;

  /// True when the oldest steps were dropped to keep the limit: the
  /// starting state can no longer be reached.
  bool get trimmed => _baseId != 0;

  void record(String label, T before, T after, {Object? mergeKey, DateTime? now}) {
    final t = now ?? DateTime.now();
    _redo.clear();
    if (mergeKey != null && _undo.isNotEmpty) {
      final last = _undo.last;
      if (last.mergeKey == mergeKey && t.difference(last.at) <= mergeWindow) {
        _undo[_undo.length - 1] = HistoryEntry(
          id: _nextId++,
          label: label,
          before: last.before,
          after: after,
          mergeKey: mergeKey,
          at: t,
        );
        return;
      }
    }
    _undo.add(HistoryEntry(id: _nextId++, label: label, before: before, after: after, mergeKey: mergeKey, at: t));
    if (limit > 0 && _undo.length > limit) _baseId = _undo.removeAt(0).id;
  }

  /// Returns the state to restore, or null if there is nothing to undo.
  T? undo() {
    if (_undo.isEmpty) return null;
    final e = _undo.removeLast();
    _redo.add(e);
    return e.before;
  }

  T? redo() {
    if (_redo.isEmpty) return null;
    final e = _redo.removeLast();
    _undo.add(e);
    return e.after;
  }

  /// Undoes or redoes until [done] steps are done (0 = the start); returns
  /// the state to restore, or null when nothing moves.
  T? jumpTo(int done) {
    final target = done.clamp(0, _undo.length + _redo.length);
    if (target == _undo.length) return null;
    T? state;
    while (_undo.length > target) {
      state = undo();
    }
    while (_undo.length < target) {
      state = redo();
    }
    return state;
  }

  /// Ends merging so the next edit starts a new step (e.g. on drag end).
  void seal() {
    if (_undo.isEmpty) return;
    final last = _undo.last;
    _undo[_undo.length - 1] = HistoryEntry(
      id: last.id,
      label: last.label,
      before: last.before,
      after: last.after,
      at: last.at,
    );
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    _baseId = 0;
  }
}
