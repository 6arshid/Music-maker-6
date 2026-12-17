import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/pressable.dart';
import '../../l10n/app_localizations.dart';
import 'sync_dialogs.dart';
import 'sync_prefs.dart';
import 'sync_state.dart';
import 'sync_text.dart';

/// How syncing stands, in the hint bar. Nothing while it is off.
class SyncStatus extends ConsumerWidget {
  const SyncStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(syncPrefsProvider.select((p) => p.on));
    final web = ref.watch(syncProvider.select((s) => s.web.isNotEmpty));
    if (!on && !web) return const SizedBox.shrink();
    final l = L10n.of(context);
    final c = context.colors;
    final set = ref.watch(settingsProvider);
    final (near, all, value, busy, wrong) = ref.watch(
      syncProvider.select((s) {
        final running = s.devices.where((d) => d.busy).firstOrNull;
        return (
          s.devices.where((d) => d.near).length,
          s.devices.length,
          running?.progress?.value == null ? null : (running!.progress!.value! * 100).floor(),
          running != null,
          s.power == SyncPower.failed || s.newer != null,
        );
      }),
    );
    final name = on ? l.syncBarOn : l.syncBarWeb;
    final text = set.uiDigits(
      busy
          ? (value == null ? '$name …' : '$name $value%')
          : all == 0
          ? name
          : '$name $near/$all',
    );
    // Read out with the state of each device.
    final spoken = [
      l.syncTitle,
      for (final d in ref.read(syncProvider).devices) '${d.peer.device.name}: ${deviceStatus(l, set, d)}',
    ].join('. ');
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: Sp.x3),
      child: Hint(
        message: l.syncBarHint,
        child: Pressable(
          label: spoken,
          hint: l.syncBarHint,
          onPressed: () => showSyncDialog(context),
          builder: (context, hover, focused) => Row(
            children: [
              Mm6Icon(
                Mm6Icons.sync,
                size: 14,
                color: wrong ? c.record : (busy || near > 0 || web ? c.accent : c.text3),
              ),
              const SizedBox(width: Sp.x1),
              Text(
                text,
                style: context.type
                    .mono(10)
                    .copyWith(
                      color: hover ? c.text1 : c.text3,
                      decoration: focused ? TextDecoration.underline : null,
                      decorationColor: c.accent,
                      // The numbers are in Latin type, the word may not be.
                      fontFamilyFallback: const [Mm6Fonts.persian],
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
