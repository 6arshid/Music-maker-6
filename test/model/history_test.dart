import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/model/history.dart';

void main() {
  test('undo and redo walk the stack', () {
    final h = History<int>();
    h.record('a', 0, 1);
    h.record('b', 1, 2);
    expect(h.undoLabel, 'b');
    expect(h.undo(), 1);
    expect(h.undo(), 0);
    expect(h.undo(), isNull);
    expect(h.redo(), 1);
    expect(h.redoLabel, 'b');
    expect(h.redo(), 2);
    expect(h.canRedo, isFalse);
  });

  test('a new edit clears redo', () {
    final h = History<int>();
    h.record('a', 0, 1);
    h.undo();
    h.record('c', 0, 5);
    expect(h.canRedo, isFalse);
    expect(h.undo(), 0);
  });

  test('edits with the same merge key inside the window merge', () {
    final h = History<int>();
    final t0 = DateTime(2026);
    h.record('knob', 0, 1, mergeKey: 'vol', now: t0);
    h.record('knob', 1, 2, mergeKey: 'vol', now: t0.add(const Duration(milliseconds: 100)));
    h.record('knob', 2, 3, mergeKey: 'vol', now: t0.add(const Duration(milliseconds: 200)));
    expect(h.entries.length, 1);
    expect(h.undo(), 0);
    expect(h.redo(), 3);
  });

  test('merging stops after the window, a different key or seal()', () {
    final h = History<int>();
    final t0 = DateTime(2026);
    h.record('k', 0, 1, mergeKey: 'a', now: t0);
    h.record('k', 1, 2, mergeKey: 'a', now: t0.add(const Duration(seconds: 5)));
    h.record('k', 2, 3, mergeKey: 'b', now: t0.add(const Duration(seconds: 5)));
    h.seal();
    h.record('k', 3, 4, mergeKey: 'b', now: t0.add(const Duration(seconds: 5)));
    expect(h.entries.length, 4);
  });

  test('the stack is bounded', () {
    final h = History<int>(limit: 3);
    for (var i = 0; i < 10; i++) {
      h.record('e', i, i + 1);
    }
    expect(h.entries.length, 3);
    expect(h.entries.first.before, 7);
  });
}
