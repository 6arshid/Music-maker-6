import 'package:path/path.dart' as p;

import '../../core/bidi.dart';
import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../services/sync/sync_client.dart';
import '../../services/sync/sync_files.dart';
import '../../services/sync/sync_run.dart';
import '../../services/sync/web_share.dart';
import 'sync_state.dart';

String folderName(L10n l, SyncFolder f) => switch (f) {
  SyncFolder.projects => l.syncFoProjects,
  SyncFolder.exports => l.syncFoExports,
  SyncFolder.recordings => l.syncFoRecordings,
  SyncFolder.shared => l.syncFoShared,
  SyncFolder.templates => l.syncFoTemplates,
  SyncFolder.narration => l.syncFoNarration,
};

String syncErrorText(L10n l, SyncErrorKind e, [String detail = '']) => switch (e) {
  SyncErrorKind.unreachable => l.syncErrUnreachable,
  SyncErrorKind.stranger => detail == 'self' ? l.syncErrSelf : l.syncErrStranger,
  SyncErrorKind.unpaired => l.syncErrUnpaired,
  SyncErrorKind.busy => l.syncErrBusy,
  SyncErrorKind.version => l.syncErrVersion,
  SyncErrorKind.refused => l.syncErrRefused,
  SyncErrorKind.closed => l.syncErrClosed,
  SyncErrorKind.stopped || SyncErrorKind.failed => l.syncErrFailed,
};

/// The name of a file on the wire, kept in its own direction.
String wireName(String path) => ownDirection(p.url.basename(path));

String whenText(AppSettings s, DateTime t, [DateTime? now]) {
  String two(int v) => '$v'.padLeft(2, '0');
  final n = now ?? DateTime.now();
  final today = t.year == n.year && t.month == n.month && t.day == n.day;
  final time = '${two(t.hour)}:${two(t.minute)}';
  return ownDirection(s.uiDigits(today ? time : '${t.year}-${two(t.month)}-${two(t.day)} $time'));
}

String sizeText(AppSettings s, int bytes) {
  final text = bytes >= 1024 * 1024 * 1024
      ? '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB'
      : bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).ceil()} KB';
  return ownDirection(s.uiDigits(text));
}

/// How things stand with a device, in a line.
String deviceStatus(L10n l, AppSettings s, SyncDeviceState d) {
  if (d.progress case final x?) {
    final text = switch (x.phase) {
      SyncPhase.connecting => l.syncStConnecting,
      SyncPhase.comparing => l.syncStComparing,
      SyncPhase.copying =>
        x.file == null
            ? l.syncStComparing
            : x.arriving
            ? l.syncStReceiving(wireName(x.file!))
            : l.syncStSending(wireName(x.file!)),
    };
    return x.value == null ? text : '$text · ${ownDirection(s.uiDigits('${(x.value! * 100).floor()}%'))}';
  }
  if (d.error case final e?) return syncErrorText(l, e);
  final since = d.peer.synced;
  if (!d.near) return since == null ? l.syncStAway : l.syncStAwaySince(whenText(s, since));
  final complete = d.result?.complete ?? true;
  return since == null || !complete ? l.syncStNear : l.syncStSame(whenText(s, since));
}

/// What the user should know about the last time, a line each.
List<String> deviceRemarks(L10n l, AppSettings s, SyncResult r) {
  String list(Iterable<String> paths) {
    final shown = paths.take(3).map(wireName).join(l.localeName == 'fa' ? '، ' : ', ');
    final more = paths.length - 3;
    return more > 0 ? '$shown ${l.syncMore(s.uiDigits('$more'))}' : shown;
  }

  String why(SyncProblem x) => switch (x.why) {
    'held' => l.syncPrHeld,
    'changed' => l.syncPrChanged,
    'damaged' => l.syncPrDamaged,
    'path' || 'keeps' => l.syncPrPath,
    _ => l.syncPrFailed(ownDirection(x.detail.isEmpty ? x.why : x.detail)),
  };
  return [
    if (r.conflicts.isNotEmpty) l.syncKeptBoth(list(r.conflicts)),
    for (final f in r.skipped) l.syncSkipped(folderName(l, f)),
    if (r.problems.isNotEmpty) ...[
      l.syncProblems(s.uiDigits('${r.problems.length}')),
      for (final x in r.problems.take(4)) '${wireName(x.path)}: ${why(x)}',
      if (r.problems.length > 4) l.syncMore(s.uiDigits('${r.problems.length - 4}')),
    ],
  ];
}

String newsText(L10n l, AppSettings s, SyncNews n) => switch (n) {
  SyncDone(:final device, :final received, :final sent) => l.syncNewsDone(
    ownDirection(device),
    s.uiDigits('$received'),
    s.uiDigits('$sent'),
  ),
  SyncPaired(:final device) => l.syncNewsPaired(ownDirection(device)),
  SyncUpload(:final file) => l.syncNewsUpload(ownDirection(file)),
};

WebShareTexts webTexts(L10n l, String device) => WebShareTexts(
  language: l.localeName,
  title: 'Edner records 6',
  intro: l.webIntro(ownDirection(device)),
  songs: l.webSongs,
  recordings: l.syncFoRecordings,
  projects: l.syncFoProjects,
  files: l.syncFoShared,
  empty: l.webEmpty,
  save: l.webSave,
  send: l.webSend,
  sendHint: l.webSendHint,
  sending: l.webSending,
  sent: l.webSent,
  failed: l.webFailed,
);
