import 'package:flutter/foundation.dart';

/// One undoable edit: the project before and after, with a label for the
/// Edit menu and the history list. Projects are immutable and share
/// structure, so keeping both states is cheap.
@immutable
class HistoryEntry<T> {
  const HistoryEntry({required this.label, required this.before, required this.after, this.mergeKey, required this.at});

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
  History({this.limit = 500, this.mergeWindow = const Duration(milliseconds: 1500)});

  final int limit;
  final Duration mergeWindow;
  final List<HistoryEntry<T>> _undo = [];
  final List<HistoryEntry<T>> _redo = [];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.label;
  List<HistoryEntry<T>> get entries => List.unmodifiable(_undo);

  void record(String label, T before, T after, {Object? mergeKey, DateTime? now}) {
    final t = now ?? DateTime.now();
    _redo.clear();
    if (mergeKey != null && _undo.isNotEmpty) {
      final last = _undo.last;
      if (last.mergeKey == mergeKey && t.difference(last.at) <= mergeWindow) {
        _undo[_undo.length - 1] = HistoryEntry(
          label: label,
          before: last.before,
          after: after,
          mergeKey: mergeKey,
          at: t,
        );
        return;
      }
    }
    _undo.add(HistoryEntry(label: label, before: before, after: after, mergeKey: mergeKey, at: t));
    if (_undo.length > limit) _undo.removeAt(0);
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

  /// Ends merging so the next edit starts a new step (e.g. on drag end).
  void seal() {
    if (_undo.isEmpty) return;
    final last = _undo.last;
    _undo[_undo.length - 1] = HistoryEntry(label: last.label, before: last.before, after: last.after, at: last.at);
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}
