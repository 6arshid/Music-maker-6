import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bidi.dart';
import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../services/sync/sync_client.dart';
import '../../services/sync/sync_files.dart';
import '../../services/sync/sync_pairing.dart';
import '../../services/sync/sync_store.dart';
import '../project/document.dart';
import '../project/project_actions.dart';
import 'sync_prefs.dart';
import 'sync_state.dart';
import 'sync_text.dart';
import 'sync_view.dart';

/// Opens "Devices & sync".
Future<void> showSyncDialog(BuildContext context) => showMm6Dialog(
  context,
  (ctx) => Mm6Dialog(
    title: L10n.of(ctx).syncTitle,
    closeLabel: L10n.of(ctx).settingsClose,
    width: 640,
    child: const Padding(padding: EdgeInsets.fromLTRB(Sp.x4, Sp.x2, Sp.x4, Sp.x4), child: SyncView()),
  ),
);

/// Shows the number that the other screen has to show too. False when the
/// user says no, closes it, or the other side gives up.
Future<bool> showNumberDialog(BuildContext context, SyncDevice device, String number, {Future<void>? withdrawn}) async {
  final l = L10n.of(context);
  var open = true;
  final answer = showMm6Dialog<bool>(context, (ctx) {
    final c = ctx.colors;
    final t = ctx.type;
    unawaited(
      withdrawn?.then((_) {
        if (open && ctx.mounted) Navigator.of(ctx).pop(false);
      }),
    );
    return Mm6Dialog(
      title: l.syncCompareTitle,
      closeLabel: l.dialogCancel,
      width: 400,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: Sp.x4),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.displayBg, borderRadius: Radii.controlBr),
              child: Text(
                // Latin digits on both, whatever language each is in.
                '${number.substring(0, 3)} ${number.substring(3)}',
                textDirection: TextDirection.ltr,
                semanticsLabel: number.split('').join(' '),
                style: t.mono(28, weight: FontWeight.w600).copyWith(color: c.segmentOn, letterSpacing: 2),
              ),
            ),
            const SizedBox(height: Sp.x3),
            Text(l.syncCompareText(ownDirection(device.name)), style: t.body.copyWith(color: c.text1)),
            const SizedBox(height: Sp.x4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Mm6Button(label: l.syncCompareNo, height: 32, onPressed: () => Navigator.of(ctx).pop(false)),
                const SizedBox(width: Sp.x2),
                Mm6Button(
                  label: l.syncCompareYes,
                  height: 32,
                  primary: true,
                  tone: Mm6ButtonTone.accent,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  });
  final yes = await answer;
  open = false;
  return yes ?? false;
}

/// Runs [connect] and says in a dialog why it did not work.
Future<void> tryConnecting(BuildContext context, Future<void> Function() connect) async {
  try {
    await connect();
  } on SyncException catch (e) {
    // Said no here: no need to repeat it.
    if (e.kind == SyncErrorKind.stopped || !context.mounted) return;
    final l = L10n.of(context);
    await showMessageDialog(
      context,
      title: l.syncFailedTitle,
      message: syncErrorText(l, e.kind, e.detail),
      okLabel: l.dialogOk,
    );
  }
}

/// A pairing link that came from outside (the camera app, a web page):
/// nothing happens before the user says whose it is.
Future<void> offerLink(BuildContext context, WidgetRef ref, String text) async {
  final link = SyncLink.parse(text);
  if (link == null) return;
  final l = L10n.of(context);
  final yes = await showChoiceDialog<bool>(
    context,
    title: l.syncConnectTitle,
    message: l.syncConnectText(ownDirection(link.device.name)),
    closeLabel: l.dialogCancel,
    choices: [Choice(false, l.dialogCancel), Choice(true, l.syncConnect, primary: true)],
  );
  if (yes != true || !context.mounted) return;
  ref.read(syncPrefsProvider.notifier).setOn(true);
  await tryConnecting(context, () => ref.read(syncProvider.notifier).connectByLink(link));
}

enum _Newer { save, drop, cancel }

/// Loads the newer version of the open song; asks when it has changes.
Future<void> loadNewerVersion(BuildContext context, WidgetRef ref) async {
  final l = L10n.of(context);
  final sync = ref.read(syncProvider.notifier);
  if (ref.read(documentProvider).dirty) {
    final choice = await showChoiceDialog<_Newer>(
      context,
      title: l.docUnsavedTitle,
      message: l.syncNewerUnsaved,
      closeLabel: l.dialogCancel,
      choices: [
        Choice(_Newer.drop, l.syncNewerDrop, leading: true),
        Choice(_Newer.cancel, l.dialogCancel),
        Choice(_Newer.save, l.syncNewerSave, primary: true),
      ],
    );
    if (!context.mounted || choice == null || choice == _Newer.cancel) return;
    if (choice == _Newer.save) {
      // Both have changed it then, and a round keeps both.
      if (await ProjectActions(context, ref).save()) await sync.syncNow();
      return;
    }
  }
  await runWithProgress(context, l.docOpening, sync.loadNewer);
}

/// What other devices have replaced or deleted, to bring it back.
Future<void> showOlderVersions(BuildContext context) => showMm6Dialog(context, (_) => const _OlderDialog());

class _OlderDialog extends ConsumerStatefulWidget {
  const _OlderDialog();

  @override
  ConsumerState<_OlderDialog> createState() => _OlderDialogState();
}

class _OlderDialogState extends ConsumerState<_OlderDialog> {
  List<OlderVersion>? _all;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final all = await ref.read(syncStoreProvider).olderVersions();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _restore(OlderVersion v) async {
    final l = L10n.of(context);
    final notice = ref.read(appNoticeProvider.notifier);
    try {
      final path = await ref.read(syncStoreProvider).restore(v, l.syncRestoreLabel);
      notice.show(l.syncRestored(wireName(path)));
      ref.read(syncProvider.notifier).filesChanged();
    } on SyncStoreException catch (e) {
      notice.warn(l.syncRestoreFailed(e.detail));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final all = _all;
    return Mm6Dialog(
      title: l.syncOlderTitle,
      closeLabel: l.settingsClose,
      width: 560,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.syncOlderText, style: t.sm.copyWith(color: c.text2)),
            const SizedBox(height: Sp.x2),
            if (all != null && all.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Sp.x3),
                child: Text(l.syncOlderNone, style: t.body.copyWith(color: c.text3)),
              ),
            for (final v in all?.take(200) ?? const <OlderVersion>[])
              Container(
                padding: const EdgeInsets.symmetric(vertical: Sp.x2),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.hairline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            wireName(v.path),
                            overflow: TextOverflow.ellipsis,
                            style: t.body.copyWith(color: c.text1),
                          ),
                          Text(
                            [
                              if (SyncFolder.of(v.path) case final f?) folderName(l, f),
                              whenText(s, v.when),
                              sizeText(s, v.size),
                            ].join(' · '),
                            style: t.xs.copyWith(color: c.text3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Sp.x2),
                    Mm6Button(
                      label: l.syncRestore,
                      semanticLabel: '${l.syncRestore}: ${wireName(v.path)}',
                      onPressed: () => _restore(v),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
