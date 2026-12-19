import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/digits.dart';
import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/adjustable.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/spoken.dart';
import '../../engine/audio_device.dart';
import '../../engine/audio_input.dart';
import '../../engine/engine_sync.dart' show telemetryProvider;
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../services/file_dialogs.dart';
import '../assistant/ai_settings.dart';
import '../narration/voicestudio_settings.dart';
import '../plugins/plugin_library.dart';
import '../plugins/plugin_settings.dart';
import '../shortcuts/shortcuts_dialog.dart';
import 'storage_settings.dart';

/// Parts of the settings that something elsewhere in the app leads to.
enum SettingsPlace { ai }

/// Opens the settings, at [at] when given.
Future<void> showMm6SettingsDialog(BuildContext context, {SettingsPlace? at}) =>
    showMm6Dialog(context, (_) => SettingsDialog(at: at));

class SettingsDialog extends ConsumerWidget {
  const SettingsDialog({super.key, this.at});
  final SettingsPlace? at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final plugins = ref.watch(pluginLibraryProvider.select((x) => x.supported));
    return Mm6Dialog(
      title: l.settingsTitle,
      closeLabel: l.settingsClose,
      width: 600,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x2, Sp.x4, Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSection(number: 1, title: l.settingsSectionGeneral),
            SettingsRow(
              label: l.settingsLanguage,
              hint: l.settingsLanguageHint,
              child: Mm6Segmented<String>(
                options: [('en', l.langEnglish), ('fa', l.langPersian)],
                value: s.languageCode,
                onChanged: n.setLanguage,
              ),
            ),
            if (s.isPersian)
              SettingsRow(
                label: l.settingsDisplayDigits,
                hint: l.settingsDisplayDigitsHint,
                child: Mm6Segmented<bool>(
                  options: [(false, l.settingsDigitsPersian), (true, l.settingsDigitsLatin)],
                  value: s.latinDigitsInDisplays,
                  onChanged: n.setLatinDigitsInDisplays,
                ),
              ),
            SettingsRow(
              label: l.settingsKeys,
              hint: l.settingsKeysHint,
              child: Mm6Button(label: l.settingsKeysOpen, onPressed: () => showShortcutsDialog(context)),
            ),
            SettingsRow(
              label: l.settingsAutosave,
              hint: l.settingsAutosaveHint,
              child: Mm6Segmented<int>(
                options: [
                  for (final m in AppSettings.autosaveChoices)
                    (m, m == 0 ? l.settingsAutosaveOff : l.settingsAutosaveMinutes(s.uiDigits('$m'))),
                ],
                value: s.autosaveMinutes,
                onChanged: n.setAutosaveMinutes,
              ),
            ),
            SettingsSection(number: 2, title: l.settingsSectionAppearance),
            SettingsRow(
              label: l.settingsTheme,
              child: Mm6Segmented<ThemePref>(
                options: [
                  (ThemePref.dark, l.settingsThemeDark),
                  (ThemePref.light, l.settingsThemeLight),
                  (ThemePref.system, l.settingsThemeSystem),
                ],
                value: s.theme,
                onChanged: n.setTheme,
              ),
            ),
            SettingsRow(
              label: l.settingsContrast,
              hint: l.settingsContrastHint,
              child: Mm6Segmented<bool>(
                options: [(false, l.settingsContrastNormal), (true, l.settingsContrastHigh)],
                value: s.highContrast,
                onChanged: n.setHighContrast,
              ),
            ),
            SettingsRow(
              label: l.settingsScale,
              hint: l.settingsScaleHint,
              child: _ScaleStepper(settings: s, notifier: n),
            ),
            SettingsSection(number: 3, title: l.settingsSectionAudio),
            const AudioSettings(),
            const MidiSettings(),
            // A web page cannot record from an input, reach VoiceStudio or
            // the AI services (they go through dart:io), or load plug-ins.
            if (!onWeb) ...[
              SettingsSection(number: 4, title: l.setRecording),
              const RecordingSettings(),
              SettingsSection(number: 5, title: l.settingsSectionNarration),
              const NarrationSettingsSection(),
              _Arrive(
                here: at == SettingsPlace.ai,
                child: SettingsSection(number: 6, title: l.settingsSectionAi),
              ),
              const AiSettings(),
            ],
            if (plugins) ...[SettingsSection(number: 7, title: l.plugTitle), const PluginSettings()],
            SettingsSection(number: onWeb ? 4 : (plugins ? 8 : 7), title: l.setStorage),
            const StorageSettings(),
          ],
        ),
      ),
    );
  }
}

/// Scrolls to its [child] when the settings were opened for it.
class _Arrive extends StatefulWidget {
  const _Arrive({required this.here, required this.child});
  final bool here;
  final Widget child;

  @override
  State<_Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<_Arrive> {
  @override
  void initState() {
    super.initState();
    if (!widget.here) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// MIDI input device. Notes play on the channel selected in the rack.
class MidiSettings extends ConsumerStatefulWidget {
  const MidiSettings({super.key});

  @override
  ConsumerState<MidiSettings> createState() => _MidiSettingsState();
}

class _MidiSettingsState extends ConsumerState<MidiSettings> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(midiInputProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final m = ref.watch(midiInputProvider);
    final n = ref.read(midiInputProvider.notifier);
    final status = m.error != null
        ? l.midiError(m.error!)
        : m.openName != null
        ? l.midiOpen(m.openName!)
        : (m.ports.isEmpty ? l.midiNoDevices : l.midiClosed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.midiInput,
          hint: l.midiInputHint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mm6Dropdown<String?>(
                width: 240,
                semanticLabel: l.midiInput,
                value: m.openId,
                options: [(null, l.midiNone), for (final p in m.ports) (p.id, p.name)],
                onChanged: n.select,
              ),
              const SizedBox(width: Sp.x1),
              Mm6Button(label: l.midiRefresh, dense: true, onPressed: n.refresh),
            ],
          ),
        ),
        SettingsRow(
          label: l.audioStatus,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(status, style: context.type.sm.copyWith(color: m.error != null ? c.recordText : c.text2)),
          ),
        ),
      ],
    );
  }
}

/// Output device, buffer size and live status.
class AudioSettings extends ConsumerStatefulWidget {
  const AudioSettings({super.key});

  @override
  ConsumerState<AudioSettings> createState() => _AudioSettingsState();
}

class _AudioSettingsState extends ConsumerState<AudioSettings> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(audioDeviceProvider.notifier).refreshDevices());
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    final a = ref.watch(audioDeviceProvider);
    final n = ref.read(audioDeviceProvider.notifier);
    final st = a.status;
    final latency = a.bufferLatencyMs;
    final statusText = a.busy
        ? l.audioStarting
        : st == null
        ? l.audioEngineMissing
        : st.running
        ? l.audioRunning(
            st.deviceName ?? '',
            s.uiDigits('${st.sampleRate}'),
            latency == null ? l.audioBufferDefault : s.uiDigits('${latency.toStringAsFixed(1)} ms'),
          )
        : l.audioStopped;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.audioDevice,
          hint: l.audioDeviceHint,
          child: Mm6Dropdown<String?>(
            width: 280,
            semanticLabel: l.audioDevice,
            value: a.deviceId,
            options: [(null, l.audioSystemDefault), for (final d in a.devices) (d.id, d.name)],
            onChanged: a.busy ? null : n.selectDevice,
          ),
        ),
        SettingsRow(
          label: l.audioBufferSize,
          hint: l.audioBufferSizeHint,
          child: Mm6Dropdown<int?>(
            width: 160,
            mono: true,
            semanticLabel: l.audioBufferSize,
            value: a.bufferSize,
            options: [for (final b in bufferSizeOptions) (b, b == null ? l.audioBufferDefault : s.uiDigits('$b'))],
            onChanged: a.busy ? null : n.selectBufferSize,
          ),
        ),
        SettingsRow(
          label: l.audioStatus,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: a.running ? c.meterLow : c.text3,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
              const SizedBox(width: Sp.x2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  statusText,
                  style: context.type.sm.copyWith(color: c.text2),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: Sp.x2),
              Mm6Button(
                label: a.running ? l.audioRestart : l.audioStart,
                dense: true,
                onPressed: a.busy || st == null ? null : n.restart,
              ),
            ],
          ),
        ),
        if (st?.error != null) SettingsNote(l.audioError(st!.error!)),
      ],
    );
  }
}

/// Input device, recordings folder and latency compensation.
class RecordingSettings extends ConsumerStatefulWidget {
  const RecordingSettings({super.key});

  @override
  ConsumerState<RecordingSettings> createState() => _RecordingSettingsState();
}

class _RecordingSettingsState extends ConsumerState<RecordingSettings> {
  /// Dropdown value of "None" (input switched off).
  static const _none = '\u0000none';

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(audioInputProvider.notifier).refreshDevices());
  }

  Future<void> _chooseFolder(L10n l, AudioInputState a) async {
    final path = await ref.read(folderDialogProvider)(initialDirectory: a.folderPath);
    if (path != null) await ref.read(audioInputProvider.notifier).setFolder(path);
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final a = ref.watch(audioInputProvider);
    final n = ref.read(audioInputProvider.notifier);
    final st = a.status;
    final frame = ref.watch(telemetryProvider).value;
    final error = st?.error;
    final statusText = a.disabled
        ? l.setInputNone
        : st != null && st.open
        ? l.setInputStatus(st.deviceName ?? '', s.uiDigits('${st.sampleRate}'), s.uiDigits('${st.channels}'))
        : error != null
        ? l.setInputError(error)
        : l.setInputIdle;
    String ms(double secs) => s.uiDigits((secs * 1000).toStringAsFixed(1));
    final roundTrip = frame?.inputLatency ?? -1;
    final output = frame?.outputLatency ?? -1;
    final measured = a.open && roundTrip >= 0 && output >= 0
        ? l.setLatencyMeasured(ms(roundTrip - output < 0 ? 0 : roundTrip - output), ms(output))
        : l.setLatencyUnknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.setInputDevice,
          hint: l.setInputDeviceHint,
          child: Mm6Dropdown<String?>(
            width: 280,
            semanticLabel: l.setInputDevice,
            value: a.disabled ? _none : a.deviceId,
            options: [(null, l.audioSystemDefault), for (final d in a.devices) (d.id, d.name), (_none, l.setInputNone)],
            onChanged: a.busy ? null : (v) => v == _none ? n.disable() : n.selectDevice(v),
          ),
        ),
        SettingsRow(
          label: l.audioStatus,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: a.open ? c.meterLow : (error != null && !a.disabled ? c.record : c.text3),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
              const SizedBox(width: Sp.x2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Text(
                  statusText,
                  style: t.sm.copyWith(color: c.text2),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        SettingsRow(
          label: l.setRecordingsFolder,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    a.folderPath,
                    style: t.mono(11).copyWith(color: c.text2),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ),
              const SizedBox(width: Sp.x2),
              Mm6Button(label: l.setChooseFolder, dense: true, onPressed: () => _chooseFolder(l, a)),
            ],
          ),
        ),
        SettingsRow(
          label: l.setLatency,
          child: Text(measured, style: t.sm.copyWith(color: c.text2)),
        ),
        SettingsRow(
          label: l.setLatencyOffset,
          hint: l.setLatencyOffsetHint,
          child: _MsStepper(settings: s, value: a.offsetMs, onChanged: n.setOffsetMs),
        ),
      ],
    );
  }
}

/// Milliseconds: steps of 1, beyond ±20 of 5.
class _MsStepper extends StatelessWidget {
  const _MsStepper({required this.settings, required this.value, required this.onChanged});
  final AppSettings settings;
  final double value;
  final ValueChanged<double> onChanged;

  double get _step => value.abs() >= 20 ? 5 : 1;

  String _text(double ms) =>
      settings.uiDigits('${ms > 0 ? '+' : ''}${ms.toStringAsFixed(ms == ms.roundToDouble() ? 0 : 1)} ms');

  @override
  Widget build(BuildContext context) {
    final label = L10n.of(context).setLatencyOffset;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Mm6Stepper(
          label: label,
          width: 72,
          value: value,
          textOf: _text,
          next: (dir) => (value + dir * _step).clamp(-maxLatencyOffsetMs, maxLatencyOffsetMs).toDouble(),
          onChanged: onChanged,
          onReset: () => onChanged(0),
        ),
        const SizedBox(width: Sp.x1),
        Mm6Button(
          label: settings.uiDigits('0'),
          semanticLabel: '$label: ${_text(0)}',
          dense: true,
          onPressed: value == 0 ? null : () => onChanged(0),
        ),
      ],
    );
  }
}

/// "01  GENERAL" section rule.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, required this.number, required this.title});
  final int number;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final lang = Localizations.localeOf(context).languageCode;
    final num = number.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.only(top: Sp.x4, bottom: Sp.x2),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Text(
              Digits.localize(num, lang),
              style: t.mono(11, weight: FontWeight.w600).copyWith(color: c.accentText),
            ),
          ),
          const SizedBox(width: Sp.x2),
          Semantics(
            header: true,
            child: Text(t.isPersian ? title : title.toUpperCase(), style: t.label.copyWith(color: c.text2)),
          ),
          const SizedBox(width: Sp.x3),
          Expanded(child: Container(height: 1, color: c.hairline)),
        ],
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.label, required this.child, this.hint});
  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = SpokenGroup(
      label: label,
      hint: hint,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Sp.x1 + 2),
        child: Row(
          children: [
            Expanded(
              child: ExcludeSemantics(
                child: Text(label, style: context.type.body.copyWith(color: c.text1)),
              ),
            ),
            child,
          ],
        ),
      ),
    );
    return hint == null ? row : Hint(message: hint!, child: row);
  }
}

/// A line of explanation under a row.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Sp.x1),
    child: Text(text, style: context.type.sm.copyWith(color: context.colors.text3)),
  );
}

class _ScaleStepper extends StatelessWidget {
  const _ScaleStepper({required this.settings, required this.notifier});
  final AppSettings settings;
  final SettingsNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final label = L10n.of(context).settingsScale;
    String text(double scale) => settings.uiDigits('${(scale * 100).round()}%');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Mm6Stepper(
          label: label,
          value: settings.uiScale,
          textOf: text,
          next: (dir) =>
              ((settings.uiScale * 20).round() + dir).clamp(
                (AppSettings.minScale * 20).round(),
                (AppSettings.maxScale * 20).round(),
              ) /
              20,
          onChanged: notifier.setUiScale,
          onReset: () => notifier.setUiScale(1),
        ),
        const SizedBox(width: Sp.x1),
        Mm6Button(
          label: text(1),
          semanticLabel: '$label: ${text(1)}',
          dense: true,
          onPressed: () => notifier.setUiScale(1),
        ),
      ],
    );
  }
}
