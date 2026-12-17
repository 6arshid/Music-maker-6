import 'package:flutter/foundation.dart';

import 'sync_files.dart';

enum SyncSide {
  here,
  there;

  SyncSide get other => this == here ? there : here;
}

/// One thing to do to make both sides the same.
@immutable
sealed class SyncStep {
  const SyncStep();

  /// The bytes it sends over the network.
  int get bytes;
}

/// Copies [file] from one side to the other, where it replaces the content
/// [replaces] (null = there is no such file).
class CopyStep extends SyncStep {
  const CopyStep(this.file, {required this.from, this.replaces});
  final SyncFile file;
  final SyncSide from;
  final String? replaces;

  @override
  int get bytes => file.size;

  @override
  String toString() => 'copy ${file.path} from ${from.name}${replaces == null ? '' : ' (newer)'}';
}

/// [file] got the name [to] on the other side: it does here too.
class MoveStep extends SyncStep {
  const MoveStep(this.file, this.to, {required this.on});
  final SyncFile file;
  final String to;
  final SyncSide on;

  @override
  int get bytes => 0;

  @override
  String toString() => 'move ${file.path} to $to ${on.name}';
}

/// [file] was deleted on the other side: it goes to the older versions.
class RemoveStep extends SyncStep {
  const RemoveStep(this.file, {required this.on});
  final SyncFile file;
  final SyncSide on;

  @override
  int get bytes => 0;

  @override
  String toString() => 'remove ${file.path} ${on.name}';
}

/// Both sides changed the file. The newer one keeps the name; the older one
/// gets a name of its own, and both end up on both sides.
class ConflictStep extends SyncStep {
  const ConflictStep({required this.older, required this.newer, required this.olderOn});
  final SyncFile older;
  final SyncFile newer;
  final SyncSide olderOn;

  @override
  int get bytes => older.size + newer.size;

  @override
  String toString() => 'conflict ${newer.path}, older ${olderOn.name}';
}

@immutable
class SyncPlan {
  const SyncPlan({this.steps = const [], this.agreed = const {}, this.skipped = const {}});

  final List<SyncStep> steps;

  /// What both sides already have alike but the memory of the last time does
  /// not say: key → hash, or null for what is gone on both.
  final Map<String, String?> agreed;

  /// Folders left alone, because one side cannot reach its own.
  final Set<SyncFolder> skipped;

  int get bytes => steps.fold(0, (n, s) => n + s.bytes);
}

/// Compares two devices. [base] is what both had after the last time (key →
/// hash): it tells a new file from a deleted one, and an older version from
/// a different one.
///
/// Nothing is lost whatever comes out: two different versions are both kept,
/// and a deletion is only followed where [removeHere] or [removeThere]
/// allows it. Otherwise the file stays on the one side, and does not come
/// back on the other.
SyncPlan planSync({
  required SyncIndex here,
  required SyncIndex there,
  required Map<String, String> base,
  required Set<SyncFolder> folders,
  bool removeHere = false,
  bool removeThere = false,
}) {
  // A folder that has vanished with all its files is a drive that is not
  // connected, not a wish to delete everything.
  final known = {for (final k in base.keys) ?_folderOfKey(k)};
  final skipped = {
    for (final f in folders)
      if ((here.absent.contains(f) || there.absent.contains(f)) && known.contains(f)) f,
  };
  final inScope = folders.difference(skipped);

  final steps = <SyncStep>[];
  final agreed = <String, String?>{};
  final removed = <RemoveStep>[];
  // Deleted on one side and untouched on the other, by content.
  final gone = {SyncSide.here: <String, List<SyncFile>>{}, SyncSide.there: <String, List<SyncFile>>{}};
  final fresh = <CopyStep>[];

  final keys = {...here.files.keys, ...there.files.keys, ...base.keys}.toList()..sort();
  for (final key in keys) {
    if (!inScope.contains(_folderOfKey(key))) continue;
    if (here.unsure.contains(key) || there.unsure.contains(key)) continue;
    final h = here.files[key];
    final t = there.files[key];
    final b = base[key];
    if (h == null && t == null) {
      agreed[key] = null;
    } else if (h != null && t != null) {
      if (h.hash == t.hash) {
        if (b != h.hash) agreed[key] = h.hash;
      } else if (b == h.hash) {
        steps.add(CopyStep(t.at(h.path), from: SyncSide.there, replaces: h.hash));
      } else if (b == t.hash) {
        steps.add(CopyStep(h.at(t.path), from: SyncSide.here, replaces: t.hash));
      } else {
        // The same moment on both: the choice must not depend on who asks.
        final newerHere = h.modified != t.modified ? h.modified > t.modified : h.hash.compareTo(t.hash) > 0;
        steps.add(
          newerHere
              ? ConflictStep(older: t, newer: h, olderOn: SyncSide.there)
              : ConflictStep(older: h, newer: t, olderOn: SyncSide.here),
        );
      }
    } else {
      final side = h != null ? SyncSide.here : SyncSide.there;
      final file = (h ?? t)!;
      if (b == file.hash) {
        (gone[side.other]![file.hash] ??= []).add(file);
        removed.add(RemoveStep(file, on: side));
      } else {
        // New, or changed after the other side had deleted it.
        fresh.add(CopyStep(file, from: side));
      }
    }
  }

  // The same content vanished under one name and turned up under another:
  // the user renamed it.
  for (final copy in fresh) {
    final before = gone[copy.from]![copy.file.hash];
    if (before == null || before.isEmpty) {
      steps.add(copy);
      continue;
    }
    final old = before.removeLast();
    removed.removeWhere((r) => r.file.key == old.key);
    steps.add(MoveStep(old, copy.file.path, on: copy.from.other));
  }
  steps.addAll(removed.where((r) => r.on == SyncSide.here ? removeHere : removeThere));

  // Names first, so that what comes next finds them free; small files before
  // large ones, so that songs arrive before long recordings.
  int rank(SyncStep s) => switch (s) {
    MoveStep() => 0,
    RemoveStep() => 1,
    ConflictStep() => 2,
    CopyStep() => 2,
  };
  steps.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.bytes.compareTo(b.bytes);
  });
  return SyncPlan(steps: steps, agreed: agreed, skipped: skipped);
}

SyncFolder? _folderOfKey(String key) {
  for (final f in SyncFolder.values) {
    if (key.startsWith('${f.wire.toLowerCase()}/')) return f;
  }
  return null;
}
