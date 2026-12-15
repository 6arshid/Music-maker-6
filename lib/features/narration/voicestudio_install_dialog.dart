import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/progress.dart';
import '../../l10n/app_localizations.dart';
import '../../services/narration/voicestudio_app.dart';
import '../../services/open_link.dart';
import '../../services/reveal.dart';
import '../settings/settings_dialog.dart';
import 'narration_state.dart';
import 'narration_status.dart';

/// Gets the official installer; replaced in tests. Alive as long as the
/// install dialog watches it: closing it aborts what it is downloading.
final voiceStudioDownloaderProvider = Provider.autoDispose<VoiceStudioDownloader>((ref) {
  final d = VoiceStudioDownloader();
  ref.onDispose(d.close);
  return d;
});

/// What installing VoiceStudio means (size, license, model) and the
/// official ways to do it. Nothing is downloaded or run before the user
/// has confirmed that text and picked a way; the installing itself is done
/// by VoiceStudio's own installer.
Future<void> showVoiceStudioInstallDialog(BuildContext context) =>
    showMm6Dialog<void>(context, (_) => const VoiceStudioInstallDialog());

class VoiceStudioInstallDialog extends ConsumerStatefulWidget {
  const VoiceStudioInstallDialog({super.key});

  @override
  ConsumerState<VoiceStudioInstallDialog> createState() => _VoiceStudioInstallDialogState();
}

class _VoiceStudioInstallDialogState extends ConsumerState<VoiceStudioInstallDialog> {
  bool _agreed = false;

  VoiceStudioRelease? _release;
  InstallerException? _releaseError;

  NarrationCancel? _download;
  int _received = 0;
  int _total = 0;
  String? _file;
  String? _downloadError;

  String? _scriptError;
  String? _copied;

  /// An installer was started: say what to do next.
  bool _started = false;

  /// "Check again" found nothing.
  bool _checkedInVain = false;

  VoiceStudioHost get _host => ref.read(voiceStudioHostProvider);
  L10n get _l => L10n.of(context);

  @override
  void initState() {
    super.initState();
    if (_host.isWindows) Future.microtask(_askRelease);
  }

  @override
  void dispose() {
    _download?.cancel();
    super.dispose();
  }

  Future<void> _askRelease() async {
    if (!mounted) return;
    setState(() => _releaseError = null);
    try {
      final r = await ref.read(voiceStudioDownloaderProvider).latest(arch: _host.windowsArch);
      if (mounted) setState(() => _release = r);
    } on InstallerException catch (e) {
      if (mounted) setState(() => _releaseError = e);
    }
  }

  String _errorText(InstallerException e) => switch (e.error) {
    InstallerError.checksum => _l.narrInstErrChecksum,
    InstallerError.write => _l.narrInstErrWrite(ltrPart(e.detail)),
    InstallerError.noRelease || InstallerError.network => _l.narrInstErrNetwork(ltrPart(e.detail)),
    InstallerError.cancelled => '',
  };

  Future<void> _startDownload() async {
    final r = _release;
    if (r == null || _download != null) return;
    final cancel = NarrationCancel();
    setState(() {
      _download = cancel;
      _downloadError = null;
      _received = 0;
      _total = r.installerSize;
    });
    var shown = 0;
    try {
      final file = await ref
          .read(voiceStudioDownloaderProvider)
          .download(
            r,
            _host.downloadsDir,
            cancel: cancel,
            onProgress: (got, total) {
              _received = got;
              _total = total;
              // Chunks are small: redraw once per megabyte.
              if (mounted && got - shown >= 1 << 20) {
                shown = got;
                setState(() {});
              }
            },
          );
      if (mounted) setState(() => _file = file);
    } on InstallerException catch (e) {
      if (mounted && e.error != InstallerError.cancelled) setState(() => _downloadError = _errorText(e));
    } finally {
      if (mounted) setState(() => _download = null);
    }
  }

  Future<void> _openInstaller() async {
    final file = _file;
    if (file == null) return;
    try {
      await _host.openInstaller(file);
      if (mounted) setState(() => _started = true);
    } on Object catch (e) {
      if (mounted) setState(() => _downloadError = _l.narrInstErrRun(ltrPart('$e')));
    }
  }

  Future<void> _runScript() async {
    setState(() => _scriptError = null);
    if (await _host.isElevated()) {
      if (mounted) setState(() => _scriptError = _l.narrInstScriptAdmin);
      return;
    }
    try {
      await _host.runWindowsInstallScript();
      if (mounted) setState(() => _started = true);
    } on Object catch (e) {
      if (mounted) setState(() => _scriptError = _l.narrInstErrRun(ltrPart('$e')));
    }
  }

  Future<void> _openStore() async {
    final open = ref.read(openLinkProvider);
    final ok = await open(Uri.parse(VoiceStudioLinks.store)) || await open(Uri.parse(VoiceStudioLinks.storeWeb));
    if (mounted && ok) setState(() => _started = true);
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = text);
  }

  Future<void> _checkAgain() async {
    await ref.read(narrationServiceProvider.notifier).refresh(locate: true);
    if (!mounted) return;
    final v = ref.read(narrationServiceProvider);
    setState(() => _checkedInVain = v.install == null && !(v.status?.answers ?? false));
  }

  // ---- parts -----------------------------------------------------------------

  Widget _text(String text, {Color? color}) => Padding(
    padding: const EdgeInsets.only(bottom: Sp.x2),
    child: Text(text, style: context.type.sm.copyWith(color: color ?? context.colors.text2)),
  );

  Widget _fact(String label, Widget value) {
    final t = context.type;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(label, style: t.sm.copyWith(color: context.colors.text3)),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }

  Widget _command(String text) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: Sp.x2),
      padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: Sp.x2),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Text(text, style: context.type.mono(11).copyWith(color: c.text1, height: 1.6)),
      ),
    );
  }

  Widget _buttons(List<Widget> children) => Wrap(spacing: Sp.x2, runSpacing: Sp.x2, children: children);

  Widget _copyButton(String text) =>
      Mm6Button(label: _copied == text ? _l.narrInstCopied : _l.narrInstCopy, onPressed: () => _copy(text));

  /// A button that does something to the computer: needs the confirmation.
  Widget _act(String label, VoidCallback? onPressed) {
    final ready = _agreed && onPressed != null;
    return Mm6Button(
      label: label,
      selected: ready ? true : null,
      tone: ready ? Mm6ButtonTone.accent : Mm6ButtonTone.normal,
      hint: _agreed ? null : _l.narrInstAgreeFirst,
      onPressed: ready ? onPressed : null,
    );
  }

  List<Widget> _installer(AppSettings s) {
    final l = _l;
    final c = context.colors;
    String mb(int bytes) => s.uiDigits('${(bytes / (1 << 20)).round()}');
    final r = _release;
    final file = _file;
    if (file != null) {
      return [
        _text(l.narrInstDownloaded),
        _command(p.basename(file)),
        if (_downloadError != null) _text(_downloadError!, color: c.recordText),
        _buttons([
          _act(l.narrInstOpen, _openInstaller),
          Mm6Button(label: l.browserShowInFolder, onPressed: () => ref.read(revealFileProvider)(file)),
        ]),
      ];
    }
    if (_download != null) {
      return [
        _text(l.narrInstDownloading(mb(_received), mb(_total))),
        Mm6LedProgress(value: _total > 0 ? math.min(1, _received / _total) : null, semanticLabel: l.narrInstDownload),
        const SizedBox(height: Sp.x2),
        _buttons([Mm6Button(label: l.dialogCancel, onPressed: () => _download?.cancel())]),
      ];
    }
    return [
      if (r != null)
        _text(l.narrInstReleaseInfo(ltrPart(s.uiDigits(r.version)), mb(r.installerSize)))
      else if (_releaseError case final e?)
        _text(l.narrInstReleaseFailed(ltrPart(e.detail.isEmpty ? e.error.name : e.detail)), color: c.recordText)
      else
        _text(l.narrInstAsking),
      if (_downloadError != null) _text(_downloadError!, color: c.recordText),
      _buttons([
        if (_releaseError != null)
          Mm6Button(label: l.narrRetry, onPressed: _askRelease)
        else
          _act(l.narrInstDownload, r == null ? null : _startDownload),
      ]),
    ];
  }

  Widget _found(NarrationServiceView v) {
    final l = _l;
    final install = v.install;
    final answers = v.status?.answers ?? false;
    final service = ref.read(narrationServiceProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.narrInstFound, style: context.type.body.copyWith(color: context.colors.text1)),
        const SizedBox(height: Sp.x3),
        if (install != null) _command(install.location),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (install != null && !answers) ...[
              Mm6Button(
                label: l.narrStart,
                selected: true,
                tone: Mm6ButtonTone.accent,
                onPressed: () {
                  unawaited(service.launch());
                  Navigator.of(context).maybePop();
                },
              ),
              const SizedBox(width: Sp.x2),
            ],
            Mm6Button(label: l.settingsClose, onPressed: () => Navigator.of(context).maybePop()),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final v = ref.watch(narrationServiceProvider);
    ref.watch(voiceStudioDownloaderProvider);
    final found = v.install != null || (v.status?.answers ?? false);
    Widget link(String text, String url) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: Mm6Link(text: text, style: t.sm, onTap: () => ref.read(openLinkProvider)(Uri.parse(url))),
    );
    Widget value(String text) => Text(text, style: t.sm.copyWith(color: c.text1));

    final ways = <(String, List<Widget>)>[
      if (_host.isWindows) ...[
        (l.narrInstMethodInstaller, _installer(s)),
        (
          l.narrInstMethodScript,
          [
            _text(l.narrInstScriptInfo),
            _command(VoiceStudioLinks.windowsScript),
            if (_scriptError != null) _text(_scriptError!, color: c.recordText),
            _buttons([_act(l.narrInstScriptRun, _runScript), _copyButton(VoiceStudioLinks.windowsScript)]),
          ],
        ),
        (
          l.narrInstMethodStore,
          [
            _text(l.narrInstStoreInfo),
            _buttons([_act(l.narrInstStoreOpen, _openStore)]),
          ],
        ),
      ],
      if (_host.isMacOS)
        (
          l.narrInstMethodBrew,
          [
            _text(l.narrInstCommands),
            _command(VoiceStudioLinks.macCommands.join('\n')),
            _buttons([_copyButton(VoiceStudioLinks.macCommands.join('\n'))]),
          ],
        ),
      if (_host.isLinux)
        (
          l.narrInstMethodScript,
          [
            _text(l.narrInstCommands),
            _command(VoiceStudioLinks.linuxScript),
            _buttons([_copyButton(VoiceStudioLinks.linuxScript)]),
          ],
        ),
    ];

    return Mm6Dialog(
      title: l.narrInstTitle,
      closeLabel: l.settingsClose,
      width: 560,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: found
            ? _found(v)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l.narrInstIntro, style: t.body.copyWith(color: c.text1)),
                  const SizedBox(height: Sp.x3),
                  _fact(l.narrInstSize, value(l.narrInstSizeValue)),
                  _fact(l.narrInstLicense, link('GNU AGPL-3.0', VoiceStudioLinks.license)),
                  _fact(l.narrInstModel, value(l.narrInstModelValue)),
                  _fact(l.narrInstSource, link('github.com/debpalash/voicestudio', VoiceStudioLinks.repo)),
                  const SizedBox(height: Sp.x1),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Mm6Button(
                      label: l.narrInstAgree,
                      selected: _agreed,
                      onPressed: () => setState(() => _agreed = !_agreed),
                    ),
                  ),
                  for (final (i, (title, children)) in ways.indexed) ...[
                    SettingsSection(number: i + 1, title: title),
                    ...children,
                  ],
                  const SizedBox(height: Sp.x4),
                  Container(height: 1, color: c.hairline),
                  const SizedBox(height: Sp.x3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _checkedInVain ? l.narrInstNotYet : (_started ? l.narrInstOpened : ''),
                          style: t.sm.copyWith(color: c.text2),
                        ),
                      ),
                      const SizedBox(width: Sp.x2),
                      Mm6Button(label: l.narrCheckAgain, onPressed: v.checking ? null : _checkAgain),
                      const SizedBox(width: Sp.x2),
                      Mm6Button(label: l.settingsClose, onPressed: () => Navigator.of(context).maybePop()),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
