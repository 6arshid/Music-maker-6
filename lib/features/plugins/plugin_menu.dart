import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../design/dropdown.dart';
import '../../l10n/app_localizations.dart';
import 'plugin_library.dart';

/// The menu entry with the plugins of this computer, effects or
/// [instruments]; nothing where plugins cannot be used.
List<Mm6MenuEntry> pluginPickerEntries(
  BuildContext context,
  WidgetRef ref, {
  bool instruments = false,
  required void Function(InstalledPlugin) pick,
}) {
  final lib = ref.read(pluginLibraryProvider);
  if (!lib.supported) return const [];
  final l = L10n.of(context);
  final list = [
    for (final x in lib.plugins)
      if (instruments ? x.instrument : x.effect) x,
  ];
  final byVendor = <String, List<InstalledPlugin>>{};
  for (final x in list) {
    byVendor.putIfAbsent(x.vendor, () => []).add(x);
  }
  Mm6MenuEntry entry(InstalledPlugin x, {bool vendor = true}) => Mm6MenuEntry(
    label: vendor && x.vendor.isNotEmpty ? '${x.name} — ${x.vendor}' : x.name,
    onSelected: () => pick(x),
  );
  final vendors = byVendor.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [
    Mm6MenuEntry(
      label: l.plugTitle,
      children: [
        // In a long list one finds one's way by maker.
        if (list.length <= 16)
          for (final x in list) entry(x)
        else
          for (final v in vendors)
            if (v.isEmpty)
              for (final x in byVendor[v]!) entry(x)
            else
              Mm6MenuEntry(label: v, children: [for (final x in byVendor[v]!) entry(x, vendor: false)]),
        if (list.isEmpty) Mm6MenuEntry(label: lib.scanned ? l.plugMenuNone : l.plugNever),
        Mm6MenuEntry(label: l.plugMenuScan, onSelected: lib.scanning ? null : () => lookForPlugins(context, ref)),
      ],
    ),
  ];
}

/// Looks for plugins and says how many there are.
Future<void> lookForPlugins(BuildContext context, WidgetRef ref) async {
  final l = L10n.of(context);
  final notice = ref.read(appNoticeProvider.notifier);
  final s = ref.read(settingsProvider);
  final library = ref.read(pluginLibraryProvider.notifier);
  notice.show(l.plugLooking);
  final n = await library.scan();
  if (n != null) notice.show(n == 0 ? l.plugMenuNone : l.plugFound(s.uiDigits('$n')));
}
