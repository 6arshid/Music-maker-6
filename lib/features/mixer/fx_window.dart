import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../l10n/app_localizations.dart';
import '../../model/automation.dart' show fxMixTarget;
import '../../model/plugin.dart' show effectPluginKey;
import '../../model/project_notifier.dart';
import '../automation/auto_control.dart';
import '../plugins/plugin_panel.dart';
import '../plugins/plugin_state.dart';
import '../workspace/window_frame.dart';
import '../workspace/windows_state.dart';
import 'fx_editors.dart';
import 'mixer_state.dart';

/// Opens the window of an effect; of a plugin, its own one if it has one.
void openEffectEditor(WidgetRef ref, int effectId) {
  final fx = ref.read(projectProvider).mixer.effect(effectId);
  if (fx == null) return;
  if (fx.plugin != null) {
    unawaited(ref.read(pluginLinkProvider).show(effectPluginKey(effectId)));
    return;
  }
  ref
      .read(windowsProvider.notifier)
      .open(WindowKind.effect, effectId, size: fxWindowSize(fx.kind), min: fxWindowMinSize(fx.kind));
}

/// The window of a mixer effect: its switch, its mix and its editor.
class EffectWindow extends ConsumerWidget {
  const EffectWindow({super.key, required this.place});

  final WindowPlace place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = place.window.id;
    final at = ref.watch(projectProvider.select((p) => p.mixer.locate(id)));
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(id)));
    if (at == null || fx == null) return const SizedBox.shrink();
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final insertLabel = ref.watch(projectProvider.select((p) => insertName(l, s, p.mixer[at.$1], at.$1)));
    final title = fx.plugin?.name ?? fxTitle(fx.spec, persian: context.type.isPersian);

    return WindowFrame(
      place: place,
      min: fxWindowMinSize(fx.kind),
      label: l.fxWindowHint(title, insertLabel),
      header: [
        Mm6Button(
          icon: Mm6Icons.power,
          iconSize: 13,
          selected: fx.enabled,
          hint: l.mixEffectPower,
          semanticLabel: l.mixEffectPower,
          height: 20,
          minWidth: 22,
          onPressed: () => pn.setEffectEnabled(id, !fx.enabled),
        ),
        const SizedBox(width: Sp.x2),
        WindowTitle(title, detail: '${insertNumber(s, at.$1)} · $insertLabel', dim: !fx.enabled),
        const SizedBox(width: Sp.x2),
        AutoControl(
          target: fxMixTarget(id),
          name: '${fx.name} · ${l.mixSlotMix}',
          value: fx.mix,
          onChanged: (v) => pn.setEffectMix(id, v),
          onChangeEnd: (_) => pn.seal(),
          builder: (context, b) => Mm6Knob(
            value: b.value,
            automated: b.automated,
            defaultValue: 1,
            size: 20,
            label: l.mixSlotMix,
            showLabel: false,
            valueText: (v) => s.uiDigits('${(v * 100).round()}%'),
            onChanged: b.onChanged,
            onChangeEnd: b.onChangeEnd,
          ),
        ),
      ],
      child: fx.plugin == null ? FxEditor(effectId: id) : PluginPanel(pluginKey: effectPluginKey(id)),
    );
  }
}
