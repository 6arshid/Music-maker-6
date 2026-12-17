import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../mixer/mixer_state.dart';

/// What the parameter [target] of [p] is called, the way the controls name
/// the clips they make ("Kick · Volume"); '' when it has no name.
String targetName(L10n l, AppSettings s, Project p, String target) {
  int? n(String x) => int.tryParse(x);
  String? of(String? owner, String? field) => owner == null || field == null ? null : '$owner · $field';
  final plugin = pluginOfTarget(target);
  if (plugin != null) {
    final use = p.pluginUse(plugin.key);
    return of(use?.name, use?.params[plugin.param]?.name) ?? '';
  }
  return switch (target.split(':')) {
        [tempoTarget] => l.transportTempo,
        [swingTarget] => l.rackSwing,
        ['ch', final id, final f] => of(p.channelById(n(id) ?? -1)?.name, switch (f) {
          'vol' => l.csVolume,
          'pan' => l.csPan,
          'pitch' => l.csPitch,
          'attack' => l.csAttack,
          'decay' => l.csDecay,
          'sustain' => l.csSustain,
          'release' => l.csRelease,
          'cutoff' => l.csCutoff,
          'res' => l.csResonance,
          _ => null,
        }),
        ['ins', final i, final f] when (n(i) ?? -1) >= 0 && n(i)! < p.mixer.inserts.length => of(
          insertName(l, s, p.mixer[n(i)!], n(i)!),
          switch (f) {
            'vol' => l.csVolume,
            'pan' => l.mixPan,
            'width' => l.mixWidth,
            _ => null,
          },
        ),
        ['fxmix', final id] => of(p.mixer.effect(n(id) ?? -1)?.name, l.mixSlotMix),
        ['fx', final id, final k] => switch (p.mixer.effect(n(id) ?? -1)) {
          final fx? when (n(k) ?? -1) >= 0 && n(k)! < fx.spec.params.length => of(
            fx.spec.name,
            s.uiDigits(fx.spec.params[n(k)!].label(persian: s.isPersian)),
          ),
          _ => null,
        },
        _ => null,
      } ??
      '';
}
