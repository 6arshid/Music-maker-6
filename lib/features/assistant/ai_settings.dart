import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/digits.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/spoken.dart';
import '../../l10n/app_localizations.dart';
import '../../services/mcp/mcp_server.dart';
import '../../services/open_link.dart';
import '../narration/narration_status.dart' show NarrationLed, NarrationTone, ltrPart;
import '../settings/settings_dialog.dart';
import 'ai_error_text.dart';
import 'ai_prefs.dart';
import 'assistant_panel.dart' show aiModelChoices, aiServiceName;
import 'mcp_state.dart';

/// Settings › AI · MCP: a key for each service, and the server that lets
/// other AI programs on this computer work in the app.
class AiSettings extends ConsumerStatefulWidget {
  const AiSettings({super.key});

  @override
  ConsumerState<AiSettings> createState() => _AiSettingsState();
}

class _AiSettingsState extends ConsumerState<AiSettings> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(aiKeyChecksProvider.notifier).checkNew();
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsNote(L10n.of(context).aiKeysNote),
      const SizedBox(height: Sp.x1),
      for (final s in AiService.values) _ServiceKey(key: ValueKey(s), service: s),
      const _McpSettings(),
    ],
  );
}

Widget _problem(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: Sp.x1),
  child: Text(text, style: context.type.sm.copyWith(color: context.colors.recordText)),
);

/// One service: its key, whether it works, and the model that is used.
class _ServiceKey extends ConsumerStatefulWidget {
  const _ServiceKey({super.key, required this.service});
  final AiService service;

  @override
  ConsumerState<_ServiceKey> createState() => _ServiceKeyState();
}

class _ServiceKeyState extends ConsumerState<_ServiceKey> {
  final _key = TextEditingController();

  AiService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    // An address is no secret: it stays in view, the usual one to start.
    if (_service.address) {
      final at = ref.read(aiPrefsProvider).keyOf(_service);
      _key.text = at.isEmpty ? _service.api : at;
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _save() {
    final key = _key.text.trim();
    if (key.isEmpty) return;
    ref.read(aiPrefsProvider.notifier).setKey(_service, key);
    ref.read(aiKeyChecksProvider.notifier).check(_service);
    // It is not shown again.
    if (!_service.address) _key.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final (has, model) = ref.watch(aiPrefsProvider.select((p) => (p.hasKey(_service), p.modelOf(_service))));
    final check = ref.watch(aiKeyChecksProvider.select((x) => x[_service]));
    final name = ltrPart(aiServiceName(l, _service));
    if (_service.keyless) return _builtin(context, l);
    final (text, tone) = !has
        ? (_service.address ? l.aiLocalNone : l.aiKeyNone, NarrationTone.idle)
        : check == null
        ? (l.aiKeySaved, NarrationTone.idle)
        : check.checking
        ? (l.aiKeyChecking, NarrationTone.busy)
        : check.good
        ? (_service.chats ? l.aiKeyGood(s.uiDigits('${check.models.length}')) : l.aiKeyWorks, NarrationTone.good)
        : (l.aiKeySaved, NarrationTone.problem);
    return SpokenGroup(
      label: _service.label,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Sp.x2),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                NarrationLed(tone),
                const SizedBox(width: Sp.x2),
                Text(aiServiceName(l, _service), style: t.body.copyWith(color: c.text1)),
                const SizedBox(width: Sp.x2),
                Expanded(
                  child: Text(
                    _service.address
                        ? l.aiLocalDoes
                        : !_service.chats
                        ? l.aiKeyDoesSound
                        : _service.speaks
                        ? l.aiKeyDoesAll
                        : l.aiKeyDoesMusic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.xs.copyWith(color: c.text3),
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Text(text, style: t.sm.copyWith(color: c.text2)),
              ],
            ),
            const SizedBox(height: Sp.x2),
            Row(
              children: [
                Expanded(
                  child: Mm6TextField(
                    controller: _key,
                    mono: true,
                    obscureText: !_service.address,
                    textDirection: TextDirection.ltr,
                    hintText: _service.address ? _service.api : (has ? '••••••••••••' : 'API key'),
                    semanticLabel: _service.address ? l.aiLocalAddressOf(name) : l.aiKeyOf(name),
                    onSubmitted: (_) => _save(),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: Sp.x1),
                Mm6Button(label: l.aiKeySave, dense: true, onPressed: _key.text.trim().isEmpty ? null : _save),
                const SizedBox(width: Sp.x1),
                if (has)
                  Mm6Button(
                    label: l.aiKeyRemove,
                    semanticLabel: l.aiKeyRemoveOf(name),
                    dense: true,
                    onPressed: () => ref.read(aiPrefsProvider.notifier).setKey(_service, ''),
                  )
                else
                  Mm6Link(
                    text: _service.address ? l.aiLocalGet : l.aiKeyGet,
                    style: t.sm,
                    onTap: () => ref.read(openLinkProvider)(Uri.parse(_service.keyPage)),
                  ),
              ],
            ),
            if (has && check?.error != null) _problem(context, aiErrorText(l, check!.error!, service: name)),
            if (_service.address)
              Padding(
                padding: const EdgeInsets.only(top: Sp.x1),
                child: Text(l.aiLocalNote, style: t.sm.copyWith(color: c.text3)),
              ),
            if (has && _service.chats) ...[
              const SizedBox(height: Sp.x2),
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: ExcludeSemantics(
                      child: Text(l.aiModel, style: t.sm.copyWith(color: c.text3)),
                    ),
                  ),
                  Expanded(
                    child: Mm6Dropdown<String>(
                      width: double.infinity,
                      semanticLabel: l.aiModelOf(name),
                      value: model,
                      options: aiModelChoices(check?.models ?? const [], model),
                      onChanged: (id) => ref.read(aiPrefsProvider.notifier).setModel(_service, id),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The built-in assistant: nothing to set, always there.
  Widget _builtin(BuildContext context, L10n l) {
    final c = context.colors;
    final t = context.type;
    return SpokenGroup(
      label: l.aiBuiltin,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Sp.x2),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const NarrationLed(NarrationTone.good),
                const SizedBox(width: Sp.x2),
                Text(l.aiBuiltin, style: t.body.copyWith(color: c.text1)),
                const SizedBox(width: Sp.x2),
                Expanded(
                  child: Text(
                    l.aiBuiltinDoes,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.xs.copyWith(color: c.text3),
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Text(l.aiBuiltinOn, style: t.sm.copyWith(color: c.text2)),
              ],
            ),
            const SizedBox(height: Sp.x1),
            Text(l.aiBuiltinNote, style: t.sm.copyWith(color: c.text3)),
          ],
        ),
      ),
    );
  }
}

class _McpSettings extends ConsumerStatefulWidget {
  const _McpSettings();

  @override
  ConsumerState<_McpSettings> createState() => _McpSettingsState();
}

class _McpSettingsState extends ConsumerState<_McpSettings> {
  final _port = TextEditingController();
  bool _badPort = false;

  /// What was copied last, and what to do with it.
  String? _copied;

  @override
  void initState() {
    super.initState();
    _port.text = '${ref.read(aiPrefsProvider).mcpPort}';
  }

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  void _applyPort() {
    final port = int.tryParse(Digits.toLatin(_port.text.trim()));
    final ok = ref.read(aiPrefsProvider.notifier).setMcpPort(port);
    setState(() {
      _badPort = !ok;
      _copied = null;
    });
    if (ok) _port.text = '$port';
  }

  Future<void> _copy(McpClient client) async {
    final l = L10n.of(context);
    final p = ref.read(aiPrefsProvider);
    await Clipboard.setData(
      ClipboardData(
        text: mcpSetup(client, port: p.mcpPort, token: p.mcpToken),
      ),
    );
    if (!mounted) return;
    final done = switch (client) {
      McpClient.claudeCode => l.mcpCopiedCommand,
      McpClient.other => l.mcpCopiedOther,
      _ => l.mcpCopiedConfig(ltrPart(client.file)),
    };
    announce(context, done);
    setState(() => _copied = done);
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final (on, port) = ref.watch(aiPrefsProvider.select((p) => (p.mcpOn, p.mcpPort)));
    final state = ref.watch(mcpServerProvider);
    final set = ref.read(aiPrefsProvider.notifier);
    final (text, tone) = switch (state.phase) {
      McpPhase.off => ('', NarrationTone.idle),
      McpPhase.starting => (l.mcpStarting, NarrationTone.busy),
      McpPhase.running when state.client.isEmpty => (l.mcpRunning, NarrationTone.good),
      McpPhase.running => (l.mcpClient(ltrPart(state.client)), NarrationTone.good),
      McpPhase.failed => (l.mcpFailed(s.uiDigits('$port')), NarrationTone.problem),
    };
    return Container(
      padding: const EdgeInsets.only(top: Sp.x2),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsRow(
            label: l.mcpServer,
            hint: l.mcpServerHint,
            child: Mm6Segmented<bool>(
              options: [(false, l.narrOff), (true, l.narrOn)],
              value: on,
              onChanged: set.setMcp,
            ),
          ),
          SettingsNote(l.mcpServerHint),
          if (on) ...[
            SettingsRow(
              label: l.audioStatus,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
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
            SettingsRow(
              label: l.mcpAddress,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text('${McpServer.addressFor(port)}', style: t.mono(12).copyWith(color: c.text2)),
              ),
            ),
            SettingsRow(
              label: l.mcpPort,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Mm6TextField(
                    controller: _port,
                    width: 80,
                    mono: true,
                    textDirection: TextDirection.ltr,
                    semanticLabel: l.mcpPort,
                    onSubmitted: (_) => _applyPort(),
                  ),
                  const SizedBox(width: Sp.x1),
                  Mm6Button(label: l.narrApply, dense: true, onPressed: _applyPort),
                ],
              ),
            ),
            if (_badPort) _problem(context, l.mcpPortBad),
            SettingsRow(
              label: l.mcpCopyFor,
              hint: l.mcpCopyForHint,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, x) in McpClient.values.indexed) ...[
                    if (i > 0) const SizedBox(width: Sp.x1),
                    Mm6Button(
                      label: x == McpClient.other ? l.mcpOther : x.label,
                      dense: true,
                      hint: l.mcpCopyForHint,
                      onPressed: () => _copy(x),
                    ),
                  ],
                ],
              ),
            ),
            if (_copied case final done?)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.x1),
                child: Text(done, style: t.sm.copyWith(color: c.accentText)),
              ),
            SettingsNote(l.mcpCopyForHint),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Mm6Button(
                label: l.mcpNewSecret,
                dense: true,
                hint: l.mcpNewSecretHint,
                onPressed: () {
                  set.newMcpToken();
                  setState(() => _copied = null);
                },
              ),
            ),
            const SizedBox(height: Sp.x2),
            SettingsNote(l.mcpWebNote),
          ],
        ],
      ),
    );
  }
}
