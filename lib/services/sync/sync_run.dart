import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/fs.dart';
import 'sync_client.dart';
import 'sync_files.dart';
import 'sync_node.dart';
import 'sync_plan.dart';
import 'sync_store.dart';

enum SyncPhase {
  connecting,

  /// Files are read here, or on the other device.
  comparing,
  copying,
}

@immutable
class SyncProgress {
  const SyncProgress(this.phase, {this.done = 0, this.total = 0, this.file, this.arriving = false});

  final SyncPhase phase;

  /// Bytes.
  final int done;
  final int total;

  /// The one under way, and whether it comes or goes.
  final String? file;
  final bool arriving;

  double? get value => total <= 0 ? null : (done / total).clamp(0, 1).toDouble();
}

/// A file that could not be brought along.
@immutable
class SyncProblem {
  const SyncProblem(this.path, this.why, [this.detail = '']);
  final String path;

  /// See [SyncStepException.why].
  final String why;
  final String detail;

  @override
  String toString() => '$path: $why $detail';
}

/// What a run did.
class SyncResult {
  final received = <String>[];
  final sent = <String>[];
  final moved = <String>[];
  final removed = <String>[];

  /// The names older versions got when both sides had changed a file.
  final conflicts = <String>[];

  /// Files open here that have a newer version on the other device.
  final held = <String>[];
  final problems = <SyncProblem>[];
  Set<SyncFolder> skipped = const {};

  bool get changed => received.isNotEmpty || sent.isNotEmpty || moved.isNotEmpty || removed.isNotEmpty;

  /// Everything is the same on both now.
  bool get complete => held.isEmpty && problems.isEmpty && skipped.isEmpty;
}

/// Makes this device and [peer] the same. Either side can do it; the other
/// one only answers. Throws [SyncException] when it cannot go on at all:
/// what was done until then stays, and the next run continues there.
/// [onHere] hears of each file that arrived, moved or went away on this
/// device, as soon as it did: a long file does not keep the others back.
Future<SyncResult> runSync(
  SyncNode node,
  SyncPeer peer, {
  required SyncCancel cancel,
  void Function(SyncProgress progress)? onProgress,
  void Function(String host)? onHost,
  void Function(String path)? onHere,
}) async {
  if (node.workingWith != null) throw const SyncException(SyncErrorKind.busy);
  final result = SyncResult();
  final agreed = <String, String?>{};
  SyncClient? client;
  var begun = false;
  node
    ..workingWith = peer.id
    ..workStarted = false;
  try {
    onProgress?.call(const SyncProgress(SyncPhase.connecting));
    final c = client = await SyncClient.toPeer(node, peer);
    onHost?.call(c.host);
    await c.begin(cancel);
    begun = node.workStarted = true;

    // Both sides read their files at the same time.
    onProgress?.call(const SyncProgress(SyncPhase.comparing));
    final read = {SyncSide.here: (0, 0), SyncSide.there: (0, 0)};
    void reading(SyncSide side, int done, int total) {
      read[side] = (done, total);
      final (h, ht) = read[SyncSide.here]!;
      final (t, tt) = read[SyncSide.there]!;
      onProgress?.call(SyncProgress(SyncPhase.comparing, done: h + t, total: ht + tt));
    }

    final folders = node.folders;
    final (here, there) =
        await (
          node.store.scan(onProgress: (d, t) => reading(SyncSide.here, d, t), stopped: () => cancel.cancelled),
          c.index(cancel, onProgress: (d, t) => reading(SyncSide.there, d, t)),
        ).wait.onError<ParallelWaitError<(SyncIndex?, Object?), (AsyncError?, AsyncError?)>>(
          (e, _) => throw e.errors.$2?.error ?? e.errors.$1!.error,
        );
    cancel.check();

    final plan = planSync(
      here: here,
      there: there.index,
      base: await node.memory.of(peer.id),
      folders: folders.intersection(there.folders),
      removeHere: node.removes,
      removeThere: there.removes,
    );
    agreed.addAll(plan.agreed);
    result.skipped = plan.skipped;
    await _Work(node, peer, c, there.index, cancel, agreed, result, onProgress, onHere).run(plan);
    return result;
  } on SyncStoreException catch (e) {
    throw SyncException(SyncErrorKind.failed, e.detail);
  } finally {
    node
      ..workingWith = null
      ..workStarted = false;
    await node.memory.agree(peer.id, agreed);
    await node.store.flush();
    if (client != null) {
      if (begun) {
        try {
          if (agreed.isNotEmpty) await client.agree(agreed);
          await client.end();
        } on Object {
          // It is gone. What it does not know was agreed, it finds out by
          // comparing.
        }
      }
      client.close();
    }
  }
}

class _Work {
  _Work(
    this.node,
    this.peer,
    this.client,
    this.there,
    this.cancel,
    this.agreed,
    this.result,
    this.onProgress,
    this.onHere,
  );

  final SyncNode node;
  final SyncPeer peer;
  final SyncClient client;
  final SyncIndex there;
  final SyncCancel cancel;
  final Map<String, String?> agreed;
  final SyncResult result;
  final void Function(SyncProgress)? onProgress;
  final void Function(String path)? onHere;

  int _done = 0;
  int _total = 0;
  final _told = Stopwatch()..start();

  Future<void> run(SyncPlan plan) async {
    _total = plan.bytes;
    for (final step in plan.steps) {
      cancel.check();
      final before = _done;
      try {
        switch (step) {
          case CopyStep(:final file, :final from, :final replaces):
            from == SyncSide.there ? await _get(file, replaces) : await _put(file.path, file, replaces);
          case MoveStep(:final file, :final to, :final on):
            if (on == SyncSide.here) {
              await node.store.move(file.path, to, file.hash);
              onHere?.call(file.path);
              onHere?.call(to);
            } else {
              await client.move(file.path, to, file.hash);
            }
            agreed[file.key] = null;
            agreed[syncKey(to)] = file.hash;
            result.moved.add(to);
          case RemoveStep(:final file, :final on):
            if (on == SyncSide.here) {
              await node.store.remove(file.path, file.hash);
              onHere?.call(file.path);
            } else {
              await client.remove(file.path, file.hash);
            }
            agreed[file.key] = null;
            result.removed.add(file.path);
          case ConflictStep():
            await _both(step);
        }
      } on SyncStepException catch (e) {
        _problem(step, e.why, e.detail);
      } on SyncStoreException catch (e) {
        _problem(step, e.error.name, e.detail, here: true);
      }
      // However it went, this much of the way is behind us.
      _done = before + step.bytes;
      _tell(null, false, always: true);
    }
  }

  void _problem(SyncStep step, String why, String detail, {bool here = false}) {
    final path = switch (step) {
      CopyStep(:final file) || MoveStep(:final file) || RemoveStep(:final file) => file.path,
      ConflictStep(:final newer) => newer.path,
    };
    // Open here: the user is asked. Open there, or changed in the meantime:
    // the next run sees to it.
    if (why == 'held' && here) {
      result.held.add(path);
    } else {
      result.problems.add(SyncProblem(path, why, detail));
    }
  }

  void _tell(String? file, bool arriving, {bool always = false}) {
    if (!always && _told.elapsedMilliseconds < 80) return;
    _told.reset();
    onProgress?.call(
      SyncProgress(
        SyncPhase.copying,
        done: _done < _total ? _done : _total,
        total: _total,
        file: file,
        arriving: arriving,
      ),
    );
  }

  Future<void> _get(SyncFile file, String? replaces) async {
    // Whether it can be put there at all, before it is sent.
    await node.store.check(file, replaces: replaces);
    if (await node.store.acceptFromOwn(file, replaces: replaces)) {
      _done += file.size;
    } else {
      _tell(file.path, true, always: true);
      await client.fetch(file, node.store.staged(file.hash), cancel, (n) {
        _done += n;
        _tell(file.path, true);
      });
      await node.store.accept(file, replaces: replaces);
    }
    agreed[file.key] = file.hash;
    result.received.add(file.path);
    onHere?.call(file.path);
  }

  Future<void> _put(String own, SyncFile file, String? replaces) async {
    final from = node.store.fileOf(own);
    if (from == null) throw const SyncStepException('failed', 'name');
    _tell(file.path, false, always: true);
    await client.put(
      file,
      fs.file(from),
      replaces: replaces,
      cancel: cancel,
      onBytes: (n) {
        _done += n;
        _tell(file.path, false);
      },
    );
    agreed[file.key] = file.hash;
    result.sent.add(file.path);
  }

  Future<void> _both(ConflictStep step) async {
    final ConflictStep(:older, :newer, :olderOn) = step;
    final label = olderOn == SyncSide.here ? node.self.name : peer.device.name;
    final aside = besidePath(older.path, label, (x) => node.store.has(x) || there.files.containsKey(syncKey(x)));
    if (olderOn == SyncSide.here) {
      await node.store.move(older.path, aside, older.hash);
      onHere?.call(aside);
      result.conflicts.add(aside);
      await _put(aside, older.at(aside), null);
      await _get(newer, null);
    } else {
      await client.move(older.path, aside, older.hash);
      result.conflicts.add(aside);
      await _get(older.at(aside), null);
      await _put(newer.path, newer, null);
    }
  }
}
