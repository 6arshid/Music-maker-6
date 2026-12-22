import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/sync/sync_files.dart';
import 'package:edner_records_6/services/sync/sync_plan.dart';

String h(String c) => c.codeUnitAt(0).toRadixString(16).padLeft(2, '0') * 32;

SyncIndex index(
  Map<String, String> files, {
  Map<String, int> at = const {},
  Set<String> unsure = const {},
  Set<SyncFolder> absent = const {},
}) => SyncIndex(
  files: {
    for (final e in files.entries)
      syncKey(e.key): SyncFile(path: e.key, size: 10, modified: at[e.key] ?? 1000, hash: h(e.value)),
  },
  unsure: unsure.map(syncKey).toSet(),
  absent: absent,
);

void main() {
  SyncPlan plan(
    SyncIndex here,
    SyncIndex there,
    Map<String, String> last, {
    bool removeHere = false,
    bool removeThere = false,
  }) => planSync(
    here: here,
    there: there,
    base: {for (final e in last.entries) syncKey(e.key): h(e.value)},
    folders: SyncFolder.defaults,
    removeHere: removeHere,
    removeThere: removeThere,
  );
  List<String> steps(SyncPlan p) => [for (final s in p.steps) '$s'];
  const a = 'Projects/A.mm6';
  const b = 'Projects/B.mm6';
  const none = SyncIndex(files: {});

  test('new files go to the other side, equal ones are only remembered', () {
    final p = plan(index({a: '1', b: '2'}), index({b: '2', 'Exports/c.wav': '3'}), const {});
    expect(steps(p), unorderedEquals(['copy $a from here', 'copy Exports/c.wav from there']));
    expect(p.agreed, {syncKey(b): h('2')});
    expect(p.bytes, 20);
  });

  test('the side that changed a file wins over the one that did not', () {
    expect(steps(plan(index({a: '2'}), index({a: '1'}), {a: '1'})), ['copy $a from here (newer)']);
    expect(steps(plan(index({a: '1'}), index({a: '2'}), {a: '1'})), ['copy $a from there (newer)']);
  });

  test('changed on both: the later one keeps the name, from either side', () {
    final x = index({a: '2'}, at: {a: 2000});
    final y = index({a: '3'}, at: {a: 3000});
    expect(steps(plan(x, y, {a: '1'})), ['conflict $a, older here']);
    expect(steps(plan(y, x, {a: '1'})), ['conflict $a, older there']);
    // Also the first time, and at the same moment both sides choose the same.
    final z = index({a: '3'}, at: {a: 2000});
    final one = plan(x, z, const {}).steps.single as ConflictStep;
    final other = plan(z, x, const {}).steps.single as ConflictStep;
    expect(one.newer.hash, other.newer.hash);
    expect(one.olderOn, other.olderOn.other);
  });

  test('a deletion is followed only where that is allowed, and does not come back', () {
    final has = index({a: '1'});
    expect(plan(none, has, {a: '1'}).steps, isEmpty);
    expect(plan(none, has, {a: '1'}).agreed, isEmpty);
    expect(steps(plan(none, has, {a: '1'}, removeThere: true)), ['remove $a there']);
    expect(plan(none, has, {a: '1'}, removeHere: true).steps, isEmpty);
    expect(steps(plan(has, none, {a: '1'}, removeHere: true)), ['remove $a here']);
    expect(plan(none, none, {a: '1'}).agreed, {syncKey(a): null});
  });

  test('a change after the other side deleted the file brings it back', () {
    expect(steps(plan(index({a: '2'}), none, {a: '1'}, removeHere: true)), ['copy $a from here']);
  });

  test('another name is taken over, not copied', () {
    final p = plan(index({b: '1'}), index({a: '1'}), {a: '1'});
    expect(steps(p), ['move $a to $b there']);
    expect(p.bytes, 0);
    // Not when the other side has changed it: then both stay.
    expect(
      steps(plan(index({b: '1'}), index({a: '2'}), {a: '1'})),
      unorderedEquals(['copy $b from here', 'copy $a from there']),
    );
    // Nor when the old name is still there: that is a copy.
    expect(steps(plan(index({a: '1', b: '1'}), index({a: '1'}), {a: '1'})), ['copy $b from here']);
  });

  test('what cannot be read is neither copied nor taken for deleted', () {
    final p = plan(index(const {}, unsure: {a}), index({a: '1'}), {a: '1'}, removeThere: true);
    expect(p.steps, isEmpty);
    expect(p.agreed, isEmpty);
  });

  test('a folder that is gone as a whole is a missing drive', () {
    final gone = index(const {}, absent: {SyncFolder.projects});
    final p = plan(gone, index({a: '1', 'Exports/c.wav': '3'}), {a: '1'}, removeThere: true);
    expect(steps(p), ['copy Exports/c.wav from there']);
    expect(p.skipped, {SyncFolder.projects});
    // The first time there is nothing to lose yet.
    expect(steps(plan(gone, index({a: '1'}), const {})), ['copy $a from there']);
  });

  test('folders that do not take part are left alone', () {
    final p = planSync(
      here: index({a: '1', 'Narration/take.wav': '2'}),
      there: none,
      base: const {},
      folders: {SyncFolder.exports},
    );
    expect(p.steps, isEmpty);
  });

  test('upper and lower case name the same file', () {
    const upper = 'Projects/Song.mm6';
    const lower = 'Projects/song.mm6';
    expect(plan(index({upper: '1'}), index({lower: '1'}), const {}).steps, isEmpty);
    // It keeps the name it has over there.
    expect(steps(plan(index({upper: '2'}), index({lower: '1'}), {lower: '1'})), ['copy $lower from here (newer)']);
  });

  group('paths from another device', () {
    test('only name files in the folders', () {
      for (final good in [a, 'Shared/a/b/c.txt', 'Projects/آهنگ من.mm6', 'Exports/a (2).wav', 'Projects/v1.2.mm6']) {
        expect(isSafeSyncPath(good), isTrue, reason: good);
      }
      for (final bad in [
        '',
        'Projects',
        'Projects/',
        '/Projects/a',
        'Other/a.mm6',
        'projects/a.mm6',
        '../Projects/a',
        'Projects/../a',
        'Projects/./a',
        r'Projects\..\a',
        r'Projects/a\b',
        'Projects//a',
        'Projects/a:b',
        'Projects/C:/x',
        'Projects/a.',
        'Projects/a ',
        'Projects/nul',
        'Projects/CON.mm6',
        'Projects/a\u0000b',
        'Projects/.hidden',
        'Projects/a.part',
        'Projects/Song.mm6.saving',
        'Projects/desktop.ini',
        'Projects/${'x' * 300}',
      ]) {
        expect(isSafeSyncPath(bad), isFalse, reason: bad);
      }
    });

    test('a name beside another one', () {
      expect(besidePath(a, 'Phone', (_) => false), 'Projects/A (Phone).mm6');
      expect(besidePath(a, 'Phone', (x) => x.endsWith('(Phone).mm6')), 'Projects/A (Phone 2).mm6');
      expect(besidePath('Shared/a.b/file', r'x/:*\y', (_) => false), 'Shared/a.b/file (x    y)');
      expect(isSafeSyncPath(besidePath(a, '..', (_) => false)), isTrue);
    });
  });
}
