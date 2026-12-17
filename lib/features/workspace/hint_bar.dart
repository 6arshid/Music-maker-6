import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/dialog.dart';
import '../../design/hint.dart';
import '../../design/pressable.dart';
import '../../design/spoken.dart';
import '../../engine/audio_device.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../automation/automation_state.dart';
import '../settings/settings_dialog.dart';
import '../sync/sync_status.dart';

/// Bottom bar: explains whatever control is under the pointer.
class HintBar extends ConsumerWidget {
  const HintBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final learning = ref.watch(midiLearnProvider);
    final notice = ref.watch(appNoticeProvider);
    // What turns up here by itself is read out; the hints are not (each
    // control says its own).
    ref.listen(appNoticeProvider, (_, next) {
      if (next != null) announce(context, next.text);
    });
    ref.listen(midiLearnProvider, (_, next) {
      if (next != null) announce(context, l.autoMidiLearning(next.name));
    });
    final hint = learning != null ? l.autoMidiLearning(learning.name) : (notice?.text ?? ref.watch(hintProvider));
    final s = ref.watch(settingsProvider);
    final engine = ref.watch(engineApiProvider).info;
    final audio = ref.watch(audioDeviceProvider);
    final status = audio.status;
    final ok = engine != null && audio.running;
    final statusText = engine == null
        ? l.aboutEngineUnavailable
        : audio.running && status != null
        ? 'ENGINE ${engine.version} · ${(status.sampleRate / 1000).toStringAsFixed(1)} kHz'
        : l.hintAudioOff;

    return SpokenGroup(
      label: l.spokenStatus,
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: Sp.x3),
        decoration: BoxDecoration(
          color: c.surface1,
          border: Border(top: BorderSide(color: c.hairline)),
        ),
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              color: learning != null || (notice?.warning ?? false) ? c.record : (hint == null ? c.hairline : c.accent),
            ),
            const SizedBox(width: Sp.x2),
            Expanded(
              child: AnimatedSwitcher(
                duration: context.motion(Motion.fast),
                layoutBuilder: (current, previous) =>
                    Stack(alignment: AlignmentDirectional.centerStart, children: [...previous, ?current]),
                child: Text(
                  hint ?? l.hintIdle,
                  key: ValueKey(hint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.xs.copyWith(color: hint == null ? c.text3 : c.text1),
                ),
              ),
            ),
            if (learning != null) ...[
              Mm6Link(text: l.autoMidiCancel, style: t.xs, onTap: () => ref.read(midiLearnProvider.notifier).cancel()),
              const SizedBox(width: Sp.x3),
            ],
            const SyncStatus(),
            Text(s.uiDigits('${(s.uiScale * 100).round()}%'), style: t.mono(10).copyWith(color: c.text3)),
            const SizedBox(width: Sp.x3),
            Hint(
              message: l.hintAudioStatus,
              child: Pressable(
                label: s.uiDigits(statusText),
                hint: l.hintAudioStatus,
                onPressed: () => showMm6SettingsDialog(context),
                builder: (context, _, focused) => Row(
                  children: [
                    Container(width: 6, height: 6, color: ok ? c.meterLow : c.record),
                    const SizedBox(width: Sp.x1 + 2),
                    Text(
                      s.uiDigits(statusText),
                      style: t
                          .mono(10)
                          .copyWith(
                            color: ok ? c.text3 : c.recordText,
                            decoration: focused ? TextDecoration.underline : null,
                            decorationColor: c.accent,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
