import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/hint.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';

/// Bottom bar: explains whatever control is under the pointer.
class HintBar extends ConsumerWidget {
  const HintBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final hint = ref.watch(hintProvider);
    final s = ref.watch(settingsProvider);
    final engine = ref.watch(engineApiProvider).info;

    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: Sp.x3),
      decoration: BoxDecoration(
        color: c.surface1,
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: Row(
        children: [
          Container(width: 6, height: 6, color: hint == null ? c.hairline : c.accent),
          const SizedBox(width: Sp.x2),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.fast,
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [...previous, ?current],
              ),
              child: Text(
                hint ?? l.hintIdle,
                key: ValueKey(hint),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.xs.copyWith(color: hint == null ? c.text3 : c.text1),
              ),
            ),
          ),
          Text(s.uiDigits('${(s.uiScale * 100).round()}%'), style: t.mono(10).copyWith(color: c.text3)),
          const SizedBox(width: Sp.x3),
          Container(width: 6, height: 6, color: engine == null ? c.record : c.meterLow),
          const SizedBox(width: Sp.x1 + 2),
          Text(
            engine == null ? l.aboutEngineUnavailable : 'ENGINE ${engine.version}',
            style: t.mono(10).copyWith(color: c.text3),
          ),
        ],
      ),
    );
  }
}
