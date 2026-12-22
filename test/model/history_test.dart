import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/history.dart';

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

  test('every state has its own id: saved points can be told apart', () {
    final h = History<int>();
    expect(h.topId, 0);
    h.record('a', 0, 1);
    final a = h.topId;
    h.record('knob', 1, 2, mergeKey: 'k');
    final b = h.topId;
    h.record('knob', 2, 3, mergeKey: 'k');
    expect({0, a, b, h.topId}.length, 4, reason: 'a merged edit is a new state');
    final merged = h.topId;
    h.seal();
    expect(h.topId, merged, reason: 'sealing keeps the state');
    h.undo();
    expect(h.topId, a);
    h.undo();
    expect(h.topId, 0);
    h.redo();
    expect(h.topId, a);
  });

  test('jumpTo walks to any step and back', () {
    final h = History<int>();
    for (var i = 0; i < 5; i++) {
      h.record('s$i', i, i + 1);
    }
    expect(h.jumpTo(2), 2);
    expect(h.entries.map((e) => e.label), ['s0', 's1']);
    expect(h.redoEntries.map((e) => e.label), ['s2', 's3', 's4']);
    expect(h.jumpTo(2), isNull, reason: 'already there');
    expect(h.jumpTo(0), 0);
    expect(h.jumpTo(99), 5, reason: 'clamped to the newest step');
    expect(h.canRedo, isFalse);
  });

  test('dropping the oldest steps is reported', () {
    final h = History<int>(limit: 2);
    h.record('a', 0, 1);
    h.record('b', 1, 2);
    expect(h.trimmed, isFalse);
    h.record('c', 2, 3);
    expect(h.trimmed, isTrue);
    h.clear();
    expect(h.trimmed, isFalse);
  });

  test('after dropping steps, undoing everything is not the start state', () {
    final h = History<int>(limit: 2);
    h.record('a', 0, 1);
    final afterA = h.topId;
    h.record('b', 1, 2);
    h.record('c', 2, 3);
    expect(h.jumpTo(0), 1, reason: 'the oldest kept step is undone; "a" stays done');
    expect(h.topId, isNot(0), reason: 'state 1 is not the saved start state 0');
    expect(h.topId, afterA, reason: 'it is the state after "a"');
  });
}
