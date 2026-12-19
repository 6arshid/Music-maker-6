import 'dart:async';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/bidi.dart';
import '../../core/fs.dart';
import '../../core/notice.dart';
import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/check.dart';
import '../../design/dialog.dart';
import '../../design/icon.dart';
import '../../design/progress.dart';
import '../../design/qr_code.dart';
import '../../design/spoken.dart';
import '../../l10n/app_localizations.dart';
import '../../services/file_dialogs.dart';
import '../../services/phone_link.dart';
import '../../services/reveal.dart';
import '../../services/sync/sync_beacon.dart';
import '../../services/sync/sync_files.dart';
import '../../services/sync/sync_pairing.dart';
import '../settings/settings_dialog.dart';
import 'scan_page.dart';
import 'sync_dialogs.dart';
import 'sync_prefs.dart';
import 'sync_state.dart';
import 'sync_text.dart';

/// Everything about devices: this one, the paired ones, adding one, what is
/// kept the same, and the page for phones without the app. While it is on
/// screen, other devices may ask to be paired.
class SyncView extends ConsumerStatefulWidget {
  const SyncView({super.key, this.touch = false});

  /// Larger buttons, and the camera first.
  final bool touch;

  @override
  ConsumerState<SyncView> createState() => _SyncViewState();
}

class _SyncViewState extends ConsumerState<SyncView> {
  late final SyncNotifier _sync = ref.read(syncProvider.notifier);
  StreamSubscription<SyncAsking>? _asking;
  bool _opened = false;

  /// Null = open while there is no device yet.
  bool? _showCode;

  /// Who is being asked right now.
  String? _connecting;

  double get _height => widget.touch ? 36 : 26;

  @override
  void initState() {
    super.initState();
    _asking = _sync.asking.listen(_answer);
    // It changes the state, which a build may not do.
    Future.microtask(() {
      if (!mounted) return;
      _opened = true;
      _sync.viewOpened();
    });
  }

  @override
  void dispose() {
    _asking?.cancel();
    if (_opened) Future.microtask(_sync.viewClosed);
    super.dispose();
  }

  Future<void> _answer(SyncAsking ask) async {
    if (!mounted) return ask.answer(false);
    ask.answer(await showNumberDialog(context, ask.device, ask.number, withdrawn: ask.withdrawn));
  }

  Future<void> _connect(String who, Future<void> Function() work) async {
    if (_connecting != null) return;
    setState(() => _connecting = who);
    try {
      await tryConnecting(context, work);
    } finally {
      if (mounted) setState(() => _connecting = null);
    }
  }

  Future<bool> _compare(SyncDevice device, String number) async =>
      mounted && await showNumberDialog(context, device, number);

  Future<void> _ask(SyncSighting s) => _connect(
    s.device.id,
    () => _sync.connectByNumber(host: s.host, port: s.port, fingerprint: s.device.fingerprint, compare: _compare),
  );

  static (String, int)? _parseAddress(String text) {
    final parts = text.trim().split(':');
    final port = parts.length == 2 ? int.tryParse(parts[1]) : 47610;
    if (parts.length > 2 || !isPlainHost(parts.first) || port == null || port < 1 || port > 65535) return null;
    return (parts.first, port);
  }

  Future<void> _byAddress() async {
    final l = L10n.of(context);
    final text = await showTextInputDialog(
      context,
      title: l.syncAddressTitle,
      initial: '',
      okLabel: l.syncConnect,
      cancelLabel: l.dialogCancel,
      textDirection: TextDirection.ltr,
      problem: (t) => _parseAddress(t) == null ? l.syncAddressBad : null,
    );
    final at = _parseAddress(text ?? '');
    if (at == null || !mounted) return;
    await _connect('address', () => _sync.connectByNumber(host: at.$1, port: at.$2, compare: _compare));
  }

  Future<void> _scan() async {
    final link = await scanCode(context);
    if (link == null || !mounted) return;
    await _connect('scan', () => _sync.connectByLink(link));
  }

  Future<void> _forget(SyncDeviceState d) async {
    final l = L10n.of(context);
    final yes = await showConfirmDialog(
      context,
      title: l.syncForgetTitle,
      message: l.syncForgetText(ownDirection(d.peer.device.name)),
      okLabel: l.syncForget,
      cancelLabel: l.dialogCancel,
    );
    if (yes) await _sync.forget(d.peer.id);
  }

  Future<void> _addFiles() async {
    final l = L10n.of(context);
    final file = await ref.read(openFilesDialogProvider)(FileKind(l.syncAnyFile, const []));
    if (file.isEmpty || !mounted) return;
    final n = await _sync.addFiles(file);
    if (mounted) _say(l.syncAdded(_digits('$n')));
  }

  Future<void> _toggleWeb() async {
    final l = L10n.of(context);
    if (_sync.webIsOpen) return _sync.closeWeb();
    try {
      var name = ref.read(syncProvider).name;
      if (name.isEmpty) name = await ref.read(phoneLinkProvider).deviceName();
      await _sync.openWeb(webTexts(l, name));
    } on SocketException catch (e) {
      if (mounted) _say(l.syncWebFailed(e.osError?.message ?? e.message), warning: true);
    }
  }

  void _say(String text, {bool warning = false}) => ref.read(appNoticeProvider.notifier).show(text, warning: warning);
  String _digits(String s) => ref.read(settingsProvider).uiDigits(s);

  // ---- Parts --------------------------------------------------------------------

  List<Widget> _thisDevice(L10n l, SyncState s, SyncPrefs prefs) {
    final status = switch (s.power) {
      SyncPower.off => l.syncIntro,
      SyncPower.starting => l.syncStarting,
      SyncPower.failed => l.syncFailed,
      SyncPower.on when s.addresses.isEmpty => l.syncNoNetwork,
      SyncPower.on => l.syncReady(ownDirection('${s.addresses.first}:${s.port}')),
    };
    return [
      SettingsRow(
        label: l.syncPower,
        child: Mm6Segmented<bool>(
          height: _height,
          options: [(false, l.syncOff), (true, l.syncOn)],
          value: prefs.on,
          onChanged: ref.read(syncPrefsProvider.notifier).setOn,
        ),
      ),
      SettingsNote(status),
      if (s.power == SyncPower.off && Os.isWindows) SettingsNote(l.syncFirewall),
      if (prefs.on)
        SettingsRow(
          label: l.syncName,
          hint: l.syncNameHint,
          child: _NameField(key: ValueKey(s.name), name: s.name, label: l.syncName),
        ),
    ];
  }

  Widget _device(L10n l, AppSettings set, SyncDeviceState d) {
    final c = context.colors;
    final t = context.type;
    final name = d.peer.device.name;
    final wrong = d.error != null && !d.busy;
    final remarks = d.result == null || d.busy ? const <String>[] : deviceRemarks(l, set, d.result!);
    return SpokenGroup(
      label: name,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Sp.x2),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(width: 6, height: 6, color: d.near ? c.meterLow : (wrong ? c.record : c.hairline)),
                const SizedBox(width: Sp.x2),
                Mm6Icon(
                  d.peer.device.kind == SyncDeviceKind.phone ? Mm6Icons.phone : Mm6Icons.computer,
                  color: c.text2,
                ),
                const SizedBox(width: Sp.x2),
                Expanded(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(color: c.text1, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(
                  label: d.busy ? l.syncStop : l.syncNow,
                  semanticLabel: '${d.busy ? l.syncStop : l.syncNow}: $name',
                  height: _height,
                  onPressed: !ref.watch(syncProvider.select((x) => x.on))
                      ? null
                      : () => d.busy ? _sync.stopRun() : unawaited(_sync.syncNow(d.peer.id)),
                ),
                const SizedBox(width: Sp.x1),
                Mm6Button(
                  icon: Mm6Icons.close,
                  iconSize: 14,
                  height: _height,
                  minWidth: _height,
                  semanticLabel: '${l.syncForget}: $name',
                  hint: l.syncForget,
                  onPressed: () => _forget(d),
                ),
              ],
            ),
            const SizedBox(height: Sp.x1),
            Text(deviceStatus(l, set, d), style: t.sm.copyWith(color: wrong ? c.recordText : c.text2)),
            if (d.busy) ...[
              const SizedBox(height: Sp.x2),
              Mm6LedProgress(value: d.progress!.value, semanticLabel: l.syncTitle),
            ],
            for (final r in remarks) Text(r, style: t.sm.copyWith(color: c.text2)),
          ],
        ),
      ),
    );
  }

  Widget _newer(L10n l, String file) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: Sp.x2),
      padding: const EdgeInsets.all(Sp.x3),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.accent),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.syncNewer(ownDirection(p.basenameWithoutExtension(file))),
              style: context.type.sm.copyWith(color: c.text1),
            ),
          ),
          const SizedBox(width: Sp.x2),
          Mm6Button(
            label: l.syncNewerLoad,
            height: _height,
            primary: true,
            tone: Mm6ButtonTone.accent,
            onPressed: () => loadNewerVersion(context, ref),
          ),
        ],
      ),
    );
  }

  Widget _add(L10n l, SyncState s) {
    final c = context.colors;
    final t = context.type;
    final code = _showCode ?? (!widget.touch && s.devices.isEmpty);
    final nearby = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.touch ? l.syncAddTextPhone : l.syncAddText, style: t.sm.copyWith(color: c.text2)),
        const SizedBox(height: Sp.x3),
        Text(t.isPersian ? l.syncNearby : l.syncNearby.toUpperCase(), style: t.label.copyWith(color: c.text2)),
        const SizedBox(height: Sp.x1),
        if (s.nearby.isEmpty) Text(l.syncLooking, style: t.sm.copyWith(color: c.text3)),
        for (final x in s.nearby)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Sp.x1),
            child: Row(
              children: [
                Mm6Icon(x.device.kind == SyncDeviceKind.phone ? Mm6Icons.phone : Mm6Icons.computer, color: c.text2),
                const SizedBox(width: Sp.x2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        x.device.name,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(color: c.text1),
                      ),
                      Text(
                        x.host,
                        textDirection: TextDirection.ltr,
                        style: t.mono(11).copyWith(color: c.text3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(
                  label: _connecting == x.device.id ? l.syncAsking : l.syncConnect,
                  semanticLabel: '${l.syncConnect}: ${x.device.name}',
                  height: _height,
                  onPressed: _connecting == null ? () => _ask(x) : null,
                ),
              ],
            ),
          ),
        const SizedBox(height: Sp.x3),
        Wrap(
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          children: [
            if (widget.touch)
              Mm6Button(
                label: l.syncScan,
                icon: Mm6Icons.qr,
                height: _height,
                primary: true,
                tone: Mm6ButtonTone.accent,
                onPressed: _connecting == null ? _scan : null,
              ),
            Mm6Button(
              label: code ? l.syncHideCode : l.syncShowCode,
              icon: widget.touch ? null : Mm6Icons.qr,
              height: _height,
              onPressed: () => setState(() => _showCode = !code),
            ),
            Mm6Button(
              label: _connecting == 'address' ? l.syncAsking : l.syncByAddress,
              height: _height,
              onPressed: _connecting == null ? _byAddress : null,
            ),
          ],
        ),
      ],
    );
    final picture = !code
        ? null
        : s.link == null
        ? SizedBox(
            width: 208,
            child: Text(
              s.power == SyncPower.starting ? l.syncStarting : l.syncNoNetwork,
              style: t.sm.copyWith(color: c.text3),
            ),
          )
        : Mm6QrCode(data: '${s.link}', semanticLabel: l.syncCode, size: widget.touch ? 256 : 216);
    return Padding(
      padding: const EdgeInsets.only(top: Sp.x1),
      child: _Beside(picture: picture, narrow: widget.touch, child: nearby),
    );
  }

  Widget _what(L10n l, SyncPrefs prefs) {
    final n = ref.read(syncPrefsProvider.notifier);
    final elsewhere = ref.watch(projectsElsewhereProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: Sp.x5,
          runSpacing: widget.touch ? Sp.x2 : 0,
          children: [
            for (final f in SyncFolder.values)
              SizedBox(
                width: widget.touch ? 300 : 180,
                child: Mm6Check(
                  label: folderName(l, f),
                  value: prefs.folders.contains(f),
                  hint: f == SyncFolder.narration ? l.syncFoNarrationHint : null,
                  onChanged: (v) => n.setFolder(f, v),
                ),
              ),
          ],
        ),
        const SizedBox(height: Sp.x2),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Mm6Check(label: l.syncRemoves, value: prefs.removes, hint: l.syncRemovesHint, onChanged: n.setRemoves),
        ),
        SettingsNote(l.syncRemovesHint),
        const SizedBox(height: Sp.x2),
        Wrap(
          spacing: Sp.x2,
          runSpacing: Sp.x2,
          children: [
            Mm6Button(label: l.syncAddFiles, hint: l.syncAddFilesHint, height: _height, onPressed: _addFiles),
            if (!onMobile)
              Mm6Button(
                label: l.syncOpenShared,
                height: _height,
                onPressed: () {
                  final folder = ref.read(appDirsProvider).shared;
                  fs.directory(folder).createSync(recursive: true);
                  ref.read(openFolderProvider)(folder);
                },
              ),
            Mm6Button(label: l.syncOlder, height: _height, onPressed: () => showOlderVersions(context)),
          ],
        ),
        if (elsewhere.isNotEmpty) ...[
          const SizedBox(height: Sp.x2),
          SettingsRow(
            label: l.syncElsewhere(_digits('${elsewhere.length}')),
            hint: l.syncBringHint,
            child: Mm6Button(
              label: l.syncBring,
              height: _height,
              onPressed: () async {
                final n = await _sync.bringProjects(elsewhere);
                if (mounted) _say(l.syncAdded(_digits('$n')));
              },
            ),
          ),
          SettingsNote(l.syncBringHint),
        ],
      ],
    );
  }

  Widget _webPage(L10n l, SyncState s) {
    final c = context.colors;
    final t = context.type;
    final link = s.web.firstOrNull;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.syncWebText, style: t.sm.copyWith(color: c.text2)),
        if (link != null) ...[
          const SizedBox(height: Sp.x2),
          Text(
            link,
            textDirection: TextDirection.ltr,
            textAlign: t.isPersian ? TextAlign.right : TextAlign.left,
            style: t.mono(12).copyWith(color: c.text1),
          ),
          const SizedBox(height: Sp.x2),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Mm6Button(
              label: l.syncWebCopy,
              height: _height,
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: link)));
                _say(l.syncWebCopied);
              },
            ),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          label: l.syncWebPage,
          child: Mm6Segmented<bool>(
            height: _height,
            options: [(false, l.syncOff), (true, l.syncOn)],
            value: _sync.webIsOpen,
            onChanged: (v) {
              if (v != _sync.webIsOpen) unawaited(_toggleWeb());
            },
          ),
        ),
        if (_sync.webIsOpen && link == null) SettingsNote(l.syncNoNetwork),
        _Beside(
          picture: link == null ? null : Mm6QrCode(data: link, semanticLabel: l.syncWebCode, size: 160),
          narrow: widget.touch,
          child: text,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final s = ref.watch(syncProvider);
    final set = ref.watch(settingsProvider);
    final prefs = ref.watch(syncPrefsProvider);
    var n = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(number: ++n, title: l.syncThisDevice),
        ..._thisDevice(l, s, prefs),
        SettingsSection(number: ++n, title: l.syncDevices),
        if (s.newer case final file?) _newer(l, file),
        if (s.devices.isEmpty) SettingsNote(l.syncNoDevices),
        for (final d in s.devices) _device(l, set, d),
        SettingsSection(number: ++n, title: l.syncAdd),
        if (prefs.on) _add(l, s) else SettingsNote(l.syncAddOff),
        SettingsSection(number: ++n, title: l.syncWhat),
        _what(l, prefs),
        SettingsSection(number: ++n, title: l.syncWeb),
        _webPage(l, s),
      ],
    );
  }
}

/// A picture with text next to it, or under it where there is no room.
class _Beside extends StatelessWidget {
  const _Beside({required this.picture, required this.narrow, required this.child});

  final Widget? picture;
  final bool narrow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shown = picture;
    if (shown == null) return child;
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child,
          const SizedBox(height: Sp.x3),
          Center(child: shown),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        shown,
        const SizedBox(width: Sp.x4),
        Expanded(child: child),
      ],
    );
  }
}

/// The name takes effect when Enter is pressed or the field is left.
class _NameField extends ConsumerStatefulWidget {
  const _NameField({super.key, required this.name, required this.label});

  final String name;
  final String label;

  @override
  ConsumerState<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends ConsumerState<_NameField> {
  late final _text = TextEditingController(text: widget.name);
  late final _focus = FocusNode()..addListener(_left);

  void _left() {
    if (!_focus.hasFocus) _save();
  }

  void _save() {
    final name = _text.text.trim();
    if (name.isEmpty || name == widget.name) return;
    ref.read(syncPrefsProvider.notifier).setName(cleanDeviceName(name));
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Mm6TextField(
    controller: _text,
    focusNode: _focus,
    width: 200,
    semanticLabel: widget.label,
    onSubmitted: (_) => _save(),
  );
}
