import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../l10n/app_localizations.dart';
import '../../services/ai/ai_service.dart';
import '../../services/file_dialogs.dart';
import '../../services/narration/voicestudio_app.dart';
import '../../services/open_link.dart';
import '../settings/settings_dialog.dart';
import 'narration_state.dart';
import 'narration_status.dart';
import 'voicestudio_install_dialog.dart';

/// Settings › Narration: the switch for the whole feature and, while it is
/// on, which service speaks and the connection to it (for VoiceStudio its
/// program, address and API key).
class NarrationSettingsSection extends ConsumerWidget {
  const NarrationSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final (on, cloud) = ref.watch(narrationPrefsProvider.select((p) => (p.enabled, p.cloud)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.narrEnable,
          hint: l.narrEnableHint,
          child: Mm6Segmented<bool>(
            options: [(false, l.narrOff), (true, l.narrOn)],
            value: on,
            onChanged: ref.read(narrationPrefsProvider.notifier).setEnabled,
          ),
        ),
        if (!on)
          SettingsNote(l.narrEnableHint)
        else ...[
          SettingsRow(
            label: l.narrService,
            hint: l.narrServiceHint,
            child: Mm6Dropdown<AiService?>(
              width: 220,
              semanticLabel: l.narrService,
              value: cloud,
              options: [
                (null, 'VoiceStudio'),
                for (final s in AiService.values)
                  if (s.speaks) (s, s.label),
              ],
              onChanged: ref.read(narrationPrefsProvider.notifier).setCloud,
            ),
          ),
          NarrationServiceWatch(child: cloud == null ? const _ServiceSettings() : const _CloudSettings()),
        ],
      ],
    );
  }
}

/// The state of a service on the internet; its key is in the AI section.
class _CloudSettings extends ConsumerWidget {
  const _CloudSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final prefs = ref.watch(narrationPrefsProvider);
    final v = ref.watch(narrationServiceProvider);
    final (text, tone) = narrationStatusText(l, ref.watch(settingsProvider), v, prefs, DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.audioStatus,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NarrationLed(tone),
                const SizedBox(width: Sp.x2),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.sm.copyWith(color: tone == NarrationTone.problem ? c.recordText : c.text2),
                  ),
                ),
              ],
            ),
          ),
        ),
        SettingsNote(l.narrCloudNote(prefs.serviceName)),
      ],
    );
  }
}

class _ServiceSettings extends ConsumerStatefulWidget {
  const _ServiceSettings();

  @override
  ConsumerState<_ServiceSettings> createState() => _ServiceSettingsState();
}

class _ServiceSettingsState extends ConsumerState<_ServiceSettings> {
  late final _address = TextEditingController(text: ref.read(narrationPrefsProvider).address);
  late final _key = TextEditingController(text: ref.read(narrationPrefsProvider).apiKey);
  bool _badAddress = false;

  NarrationServiceNotifier get _service => ref.read(narrationServiceProvider.notifier);
  NarrationPrefsNotifier get _prefs => ref.read(narrationPrefsProvider.notifier);

  @override
  void initState() {
    super.initState();
    // The program is shown here also while VoiceStudio is running.
    Future.microtask(() {
      if (mounted) _service.refresh(locate: true);
    });
  }

  @override
  void dispose() {
    _address.dispose();
    _key.dispose();
    super.dispose();
  }

  void _applyAddress() {
    final ok = _prefs.setAddress(_address.text);
    setState(() => _badAddress = !ok);
    if (ok) _address.text = ref.read(narrationPrefsProvider).address;
  }

  void _useThisComputer() {
    _address.clear();
    _applyAddress();
  }

  Future<void> _chooseProgram() async {
    final l = L10n.of(context);
    final host = ref.read(voiceStudioHostProvider);
    final current = ref.read(narrationServiceProvider).install?.executable ?? '';
    final path = await ref.read(openFileDialogProvider)(
      FileKind(l.narrProgramKind, host.isWindows ? const ['exe'] : (host.isMacOS ? const ['app'] : const [])),
      initialDirectory: current.isEmpty ? null : p.dirname(current),
    );
    if (path != null && mounted) await _service.useProgram(path);
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final prefs = ref.watch(narrationPrefsProvider);
    final v = ref.watch(narrationServiceProvider);
    final answers = v.status?.answers ?? false;
    final canStart = prefs.isLocal && ref.read(voiceStudioHostProvider).canRunLocally;

    Widget gap([double w = Sp.x1]) => SizedBox(width: w);
    Widget note(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(bottom: Sp.x1),
      child: Text(text, style: t.sm.copyWith(color: color ?? c.text3)),
    );

    Widget statusText() {
      Widget line(DateTime now) {
        final (text, tone) = narrationStatusText(l, s, v, prefs, now);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NarrationLed(tone),
            gap(Sp.x2),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.sm.copyWith(color: tone == NarrationTone.problem ? c.recordText : c.text2),
              ),
            ),
          ],
        );
      }

      return v.launching ? EverySecond(builder: (_, now) => line(now)) : line(DateTime.now());
    }

    final install = v.install;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.audioStatus,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: statusText()),
                gap(Sp.x2),
                if (v.launching)
                  Mm6Button(label: l.narrStopWaiting, dense: true, onPressed: _service.stopWaiting)
                else ...[
                  if (canStart && !answers && install != null) ...[
                    Mm6Button(
                      label: l.narrStart,
                      dense: true,
                      primary: true,
                      tone: Mm6ButtonTone.accent,
                      onPressed: _service.launch,
                    ),
                    gap(),
                  ],
                  if (canStart && !answers && install == null && v.located) ...[
                    Mm6Button(
                      label: l.narrInstall,
                      dense: true,
                      primary: true,
                      tone: Mm6ButtonTone.accent,
                      onPressed: () => showVoiceStudioInstallDialog(context),
                    ),
                    gap(),
                  ],
                  Mm6Button(
                    label: l.narrCheckAgain,
                    dense: true,
                    onPressed: v.checking ? null : () => _service.refresh(locate: true, reload: true),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (v.launchFailed) note(l.narrStartFailed, color: c.recordText),
        if (v.catalogError case final e? when v.ready)
          note(l.narrCatalogFailed(narrationErrorText(l, e, service: prefs.serviceName)), color: c.recordText)
        else if (v.catalog case final cat? when v.ready)
          note(l.narrCatalogInfo(s.uiDigits('${cat.voices.length}'), s.uiDigits('${cat.presets.length}'))),
        if (canStart)
          SettingsRow(
            label: l.narrProgram,
            hint: l.narrProgramHint,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: install == null
                      ? Text(v.located ? l.narrProgramNone : '…', style: t.sm.copyWith(color: c.text3))
                      : Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            install.location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.mono(11).copyWith(color: c.text2),
                          ),
                        ),
                ),
                gap(Sp.x2),
                if (prefs.appPath.isNotEmpty) ...[
                  Mm6Button(label: l.narrProgramAuto, dense: true, onPressed: () => _service.useProgram('')),
                  gap(),
                ],
                Mm6Button(label: l.narrProgramChoose, dense: true, onPressed: _chooseProgram),
              ],
            ),
          ),
        SettingsRow(
          label: l.narrAddress,
          hint: l.narrAddressHint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mm6TextField(
                controller: _address,
                width: 220,
                mono: true,
                textDirection: TextDirection.ltr,
                hintText: narrationAddress(const NarrationPrefs()),
                semanticLabel: l.narrAddress,
                onSubmitted: (_) => _applyAddress(),
              ),
              gap(),
              Mm6Button(label: l.narrApply, dense: true, onPressed: _applyAddress),
              if (prefs.address.isNotEmpty) ...[
                gap(),
                Mm6Button(label: l.narrThisComputer, dense: true, onPressed: _useThisComputer),
              ],
            ],
          ),
        ),
        if (_badAddress) note(l.narrAddressBad(ltrPart('192.168.1.20:3900')), color: c.recordText),
        SettingsRow(
          label: l.narrApiKey,
          hint: l.narrApiKeyHint,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mm6TextField(
                controller: _key,
                width: 220,
                mono: true,
                obscureText: true,
                textDirection: TextDirection.ltr,
                semanticLabel: l.narrApiKey,
                onSubmitted: _prefs.setApiKey,
              ),
              gap(),
              Mm6Button(label: l.narrApply, dense: true, onPressed: () => _prefs.setApiKey(_key.text)),
            ],
          ),
        ),
        const SizedBox(height: Sp.x1),
        note(l.narrAboutService),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Mm6Link(
            text: l.aboutVoiceStudioLink,
            style: t.sm,
            onTap: () => ref.read(openLinkProvider)(Uri.parse(VoiceStudioLinks.repo)),
          ),
        ),
      ],
    );
  }
}
