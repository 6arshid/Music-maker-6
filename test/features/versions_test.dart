import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/project/versions.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/song_settings.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mm6_versions_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Project withTracks(int n) => Project.initial().copyWith(
    arrangement: Project.initial().arrangement.withMarkers([
      for (var i = 0; i < n; i++) Marker(id: 900 + i, tick: i * ppq, name: 'M$i'),
    ]),
  );

  test('a version is kept, read back and not repeated when nothing changed', () async {
    final store = VersionStore(tmp.path);
    final now = DateTime.utc(2026, 12, 19, 10);
    final dir = store.dirOf('k');
    final a = VersionStore.recordSync(
      dir,
      withTracks(1),
      const SongSettings(tempo: 98),
      kind: VersionKind.auto,
      at: now,
    );
    expect(a, isNotNull);
    expect(
      VersionStore.recordSync(
        dir,
        withTracks(1),
        const SongSettings(tempo: 98),
        kind: VersionKind.auto,
        at: now.add(const Duration(minutes: 5)),
      ),
      isNull,
      reason: 'the same music again',
    );
    final b = VersionStore.recordSync(
      dir,
      withTracks(2),
      const SongSettings(tempo: 98),
      kind: VersionKind.auto,
      at: now.add(const Duration(minutes: 10)),
    );
    expect(b, isNotNull);
    final list = await store.list('k');
    expect([for (final v in list) v.at.toUtc()], [now.add(const Duration(minutes: 10)), now], reason: 'newest first');
    final back = await store.read(list.last);
    expect(back.project.arrangement.markers.length, 1);
    expect(back.song.tempo, 98);
  });

  test('saving right after an automatic version marks it as saved', () async {
    final store = VersionStore(tmp.path);
    final dir = store.dirOf('k');
    final now = DateTime.utc(2026, 12, 19, 10);
    VersionStore.recordSync(dir, withTracks(1), const SongSettings(), kind: VersionKind.auto, at: now);
    final v = VersionStore.recordSync(
      dir,
      withTracks(1),
      const SongSettings(),
      kind: VersionKind.saved,
      at: now,
      projectPath: 'C:/x.mm6',
    );
    expect(v!.kind, VersionKind.saved);
    final list = await store.list('k');
    expect(list.single.kind, VersionKind.saved);
    expect(list.single.projectPath, 'C:/x.mm6');
  });

  test('old versions are thinned, the last day stays whole', () async {
    final store = VersionStore(tmp.path);
    final dir = store.dirOf('k');
    final start = DateTime.utc(2026, 12, 1);
    // Every 20 minutes for 10 days: 720 versions.
    var i = 0;
    for (var t = start; t.isBefore(start.add(const Duration(days: 10))); t = t.add(const Duration(minutes: 20))) {
      VersionStore.recordSync(
        dir,
        withTracks(i++ % 7 + 1),
        SongSettings(tempo: 60.0 + i),
        kind: VersionKind.auto,
        at: t,
      );
    }
    final list = await store.list('k');
    expect(list.length, lessThanOrEqualTo(VersionStore.maxVersions));
    final last = list.first.at.toUtc();
    final lastDay = list.where((v) => last.difference(v.at.toUtc()) < const Duration(days: 1)).length;
    expect(lastDay, greaterThanOrEqualTo(71), reason: 'every version of the last day');
    expect(list.last.at.toUtc().isBefore(start.add(const Duration(days: 3))), isTrue, reason: 'old days keep one each');
  });

  test('an untitled project keeps its versions when it is saved', () async {
    final store = VersionStore(tmp.path);
    final from = VersionStore.keyOf(null, 'abc');
    final to = VersionStore.keyOf(p.join(tmp.path, 'Song.mm6'), '');
    VersionStore.recordSync(
      store.dirOf(from),
      withTracks(1),
      const SongSettings(),
      kind: VersionKind.auto,
      at: DateTime.utc(2026),
    );
    await store.adopt(from, to);
    expect((await store.list(to)).length, 1);
    expect(await store.list(from), isEmpty);
    expect(
      VersionStore.keyOf('C:/A/Song.mm6', ''),
      VersionStore.keyOf('c:/a/song.mm6', ''),
      reason: 'Windows paths ignore case',
    );
  });
}
