import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../services/phone_link.dart';
import 'sync_dialogs.dart';
import 'sync_state.dart';
import 'sync_text.dart';

/// Keeps syncing alive for as long as the app is open, tells what it
/// brought, and takes the pairing links the app is opened with.
class SyncAgent extends ConsumerStatefulWidget {
  const SyncAgent({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SyncAgent> createState() => _SyncAgentState();
}

class _SyncAgentState extends ConsumerState<SyncAgent> {
  final _streams = <StreamSubscription<void>>[];
  AppLifecycleListener? _life;
  DateTime? _left;

  @override
  void initState() {
    super.initState();
    _streams.add(ref.read(syncProvider.notifier).news.listen(_tell));
    if (!onMobile) return;
    final phone = ref.read(phoneLinkProvider);
    _streams.add(phone.links.listen(_open));
    _life = AppLifecycleListener(onPause: () => _left = DateTime.now(), onResume: _back);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final link = await phone.firstLink();
      if (link != null) await _open(link);
    });
  }

  @override
  void dispose() {
    for (final s in _streams) {
      unawaited(s.cancel());
    }
    _life?.dispose();
    super.dispose();
  }

  void _tell(SyncNews news) {
    if (!mounted) return;
    ref.read(appNoticeProvider.notifier).show(newsText(L10n.of(context), ref.read(settingsProvider), news));
  }

  Future<void> _open(String link) async {
    if (mounted) await offerLink(context, ref, link);
  }

  void _back() {
    final left = _left;
    _left = null;
    if (left != null && DateTime.now().difference(left) > const Duration(seconds: 10)) {
      ref.read(syncProvider.notifier).resumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(syncProvider.select((s) => s.newer), (_, file) {
      if (file == null) return;
      final name = wireName(file.replaceAll(r'\', '/'));
      ref.read(appNoticeProvider.notifier).warn(L10n.of(context).syncNewer(name));
    });
    return widget.child;
  }
}
