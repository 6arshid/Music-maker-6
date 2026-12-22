import 'dart:async';

import 'package:flutter/material.dart' show Material;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/shell.dart';
import '../../core/app_dirs.dart';
import '../../core/bidi.dart';
import '../../core/error_log.dart';
import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/icon.dart';
import '../../design/logo.dart';
import '../../design/pressable.dart';
import '../../design/progress.dart';
import '../../design/spoken.dart';
import '../../engine/audio_device.dart';
import '../../engine/engine_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../services/phone_link.dart';
import '../about/about_dialog.dart';
import '../automation/automation_state.dart';
import '../project/autosave.dart';
import '../project/document.dart';
import '../project/project_actions.dart';
import '../project/templates.dart';
import '../settings/settings_dialog.dart';
import '../sync/sync_dialogs.dart';
import '../sync/sync_state.dart';
import '../sync/sync_text.dart';
import '../sync/sync_view.dart';
import '../transport/transport_state.dart';
import '../workspace/workspace_state.dart';
import '../workspace/workspace_view.dart' show panelIcon, panelTitle;
import 'phone_library.dart';

enum _Page { songs, devices, options }

/// The app on a phone: the songs, to hear and to pass on, and the devices
/// they come from. The studio opens from here.
class PhoneHome extends ConsumerStatefulWidget {
  const PhoneHome({super.key});

  /// Everything is drawn larger than on a desk: fingers need it.
  static const double scale = 1.2;

  /// The least room this layout works in.
  static const room = Size(290, 420);

  /// The keys beside the studio, and the least room for both.
  static const double rail = 52;
  static const studioRoom = Size(880 + rail, 480);

  @override
  ConsumerState<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState extends ConsumerState<PhoneHome> {
  _Page _page = _Page.songs;
  bool _studio = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onPause: _rest, onResume: _wake);
    unawaited(SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]));
    Future.microtask(() {
      if (mounted) ref.read(libraryViewProvider.notifier).set(true);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// Another app is in front. This one may be ended without a word, so what
  /// is not saved is put aside; and an open audio output uses the battery
  /// also when it is silent.
  void _rest() {
    unawaited(ref.read(autosaveProvider).tick());
    final audio = ref.read(audioDeviceProvider);
    if (audio.running && !ref.read(transportProvider).playing) {
      unawaited(ref.read(audioDeviceProvider.notifier).stop());
    }
  }

  void _wake() {
    if (!ref.read(audioDeviceProvider).running) unawaited(ref.read(audioDeviceProvider.notifier).startSaved());
  }

  /// Opens the studio on its side, with [file] or a new song.
  Future<void> _openStudio({String? file, bool fresh = false}) async {
    if (_studio) return;
    _studio = true;
    final library = ref.read(libraryViewProvider.notifier);
    final doc = ref.read(documentProvider);
    try {
      await ref.read(phonePlayerProvider.notifier).stop();
      if (file != null && doc.path != file) {
        if (!mounted) return;
        await ProjectActions(context, ref).open(file);
        if (ref.read(documentProvider).path != file) return;
      } else if (fresh) {
        if (!mounted) return;
        final start = builtinTemplate(BuiltinTemplate.basic, L10n.of(context));
        ref.read(documentProvider.notifier).load(start.project, start.song);
      }
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (!mounted) return;
      library.set(false);
      await Navigator.of(context).push<void>(
        PageRouteBuilder(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => const _Studio(),
        ),
      );
      // Left without saving: what is saved counts again.
      if (mounted && ref.read(documentProvider).dirty) await _dropChanges();
    } finally {
      library.set(true);
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]));
      _studio = false;
      if (mounted) ref.read(syncProvider.notifier).filesChanged();
    }
  }

  Future<void> _dropChanges() async {
    final doc = ref.read(documentProvider.notifier);
    final path = ref.read(documentProvider).path;
    if (ref.read(transportProvider).playing) ref.read(transportProvider.notifier).stop();
    if (path != null) {
      try {
        return await doc.open(path).then((_) {});
      } on Object catch (e) {
        if (!mounted) return;
        ref.read(errorLogProvider).write(e, null, doing: 'phone reload');
      }
    }
    final start = builtinTemplate(BuiltinTemplate.basic, L10n.of(context));
    doc.load(start.project, start.song);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    // Projects are played by the engine here too.
    ref.watch(engineSyncProvider);
    ref.watch(automationProvider);
    final notice = ref.watch(appNoticeProvider);
    return Material(
      color: c.bg,
      child: SafeArea(
        child: DefaultTextStyle(
          style: context.type.body.copyWith(color: c.text1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Top(onStudio: () => _openStudio()),
              if (notice != null)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
                    color: c.surface2,
                    child: Text(
                      notice.text,
                      style: context.type.sm.copyWith(color: notice.warning ? c.recordText : c.text1),
                    ),
                  ),
                ),
              if (_page != _Page.devices) const _Copying(),
              Expanded(
                child: switch (_page) {
                  _Page.songs => _Songs(
                    onStudio: (f) => _openStudio(file: f),
                    onNew: () => _openStudio(fresh: true),
                    onDevices: () => setState(() => _page = _Page.devices),
                  ),
                  _Page.devices => const SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(Sp.x4, 0, Sp.x4, Sp.x6),
                    child: SyncView(touch: true),
                  ),
                  _Page.options => const SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(Sp.x4, 0, Sp.x4, Sp.x6),
                    child: _Options(),
                  ),
                },
              ),
              const _Player(),
              _Pages(
                page: _page,
                onChanged: (p) => setState(() => _page = p),
                names: {
                  _Page.songs: (Mm6Icons.song, l.phoneSongs),
                  _Page.devices: (Mm6Icons.sync, l.phoneDevices),
                  _Page.options: (Mm6Icons.settings, l.phoneOptions),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What comes or goes right now; nothing otherwise.
class _Copying extends ConsumerWidget {
  const _Copying();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(syncProvider.select((s) => s.devices.where((d) => d.busy).firstOrNull));
    if (d == null) return const SizedBox.shrink();
    final c = context.colors;
    final l = L10n.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${ownDirection(d.peer.device.name)} · ${deviceStatus(l, ref.watch(settingsProvider), d)}',
            overflow: TextOverflow.ellipsis,
            style: context.type.sm.copyWith(color: c.text2),
          ),
          const SizedBox(height: Sp.x1),
          Mm6LedProgress(value: d.progress!.value, semanticLabel: l.syncTitle),
        ],
      ),
    );
  }
}

/// The whole studio on a phone: one panel at a time fills the screen, and
/// the keys at the side choose which. Leaving it asks for what is not saved.
class _Studio extends ConsumerStatefulWidget {
  const _Studio();

  @override
  ConsumerState<_Studio> createState() => _StudioState();
}

class _StudioState extends ConsumerState<_Studio> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted && ref.read(workspaceProvider).filling == null) _fill(PanelId.channelRack);
    });
  }

  void _fill(PanelId p) {
    if (ref.read(workspaceProvider).filling != p) ref.read(workspaceProvider.notifier).toggleMaximize(p);
  }

  Future<void> _leave() async {
    final nav = Navigator.of(context);
    if (await ProjectActions(context, ref).confirmDiscard()) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final filling = ref.watch(workspaceProvider.select((w) => w.filling));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) unawaited(_leave());
      },
      child: ColoredBox(
        color: c.bg,
        child: SafeArea(
          child: Row(
            textDirection: TextDirection.ltr,
            children: [
              Container(
                width: PhoneHome.rail,
                padding: const EdgeInsets.symmetric(vertical: Sp.x2),
                decoration: BoxDecoration(
                  color: c.surface1,
                  border: Border(right: BorderSide(color: c.hairline)),
                ),
                child: Column(
                  children: [
                    Mm6Button(
                      icon: Mm6Icons.chevronLeft,
                      height: 40,
                      minWidth: 40,
                      semanticLabel: l.phoneLibrary,
                      onPressed: _leave,
                    ),
                    const Spacer(),
                    for (final p in const [
                      PanelId.channelRack,
                      PanelId.pianoRoll,
                      PanelId.playlist,
                      PanelId.mixer,
                      PanelId.browser,
                    ])
                      Padding(
                        padding: const EdgeInsets.only(top: Sp.x2),
                        child: Mm6Button(
                          icon: panelIcon(p),
                          height: 40,
                          minWidth: 40,
                          primary: filling == p,
                          tone: filling == p ? Mm6ButtonTone.accent : Mm6ButtonTone.normal,
                          selected: filling == p,
                          semanticLabel: panelTitle(l, p),
                          onPressed: () => _fill(p),
                        ),
                      ),
                  ],
                ),
              ),
              const Expanded(child: Shell()),
            ],
          ),
        ),
      ),
    );
  }
}

class _Top extends ConsumerWidget {
  const _Top({required this.onStudio});

  final VoidCallback onStudio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: Sp.x4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: Row(
        children: [
          const Logo6(size: 24),
          const SizedBox(width: Sp.x3),
          Expanded(
            child: ExcludeSemantics(
              child: Text(
                'Edner records 6',
                textDirection: TextDirection.ltr,
                overflow: TextOverflow.ellipsis,
                textAlign: context.type.isPersian ? TextAlign.right : TextAlign.left,
                style: context.type.title.copyWith(color: c.text1),
              ),
            ),
          ),
          Mm6Button(label: l.phoneStudio, icon: Mm6Icons.mixer, height: 36, onPressed: onStudio),
        ],
      ),
    );
  }
}

/// The three pages: a strip of keys with an LED over the one that is on.
class _Pages extends StatelessWidget {
  const _Pages({required this.page, required this.onChanged, required this.names});

  final _Page page;
  final ValueChanged<_Page> onChanged;
  final Map<_Page, (Mm6Icons, String)> names;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface1,
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: Row(
        children: [
          for (final MapEntry(key: id, value: (icon, name)) in names.entries)
            Expanded(
              child: Pressable(
                label: name,
                chosen: id == page,
                onPressed: () => onChanged(id),
                builder: (context, _, focused) => Column(
                  children: [
                    AnimatedContainer(
                      duration: context.motion(Motion.fast),
                      height: 2,
                      color: id == page ? c.accent : c.surface1,
                    ),
                    const SizedBox(height: Sp.x2),
                    Mm6Icon(icon, color: id == page ? c.text1 : c.text3),
                    const SizedBox(height: Sp.x1),
                    Text(
                      name,
                      style: context.type.xs.copyWith(
                        color: id == page ? c.text1 : c.text3,
                        decoration: focused ? TextDecoration.underline : null,
                      ),
                    ),
                    const SizedBox(height: Sp.x2),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Songs extends ConsumerStatefulWidget {
  const _Songs({required this.onStudio, required this.onNew, required this.onDevices});

  final void Function(String file) onStudio;
  final VoidCallback onNew;
  final VoidCallback onDevices;

  @override
  ConsumerState<_Songs> createState() => _SongsState();
}

class _SongsState extends ConsumerState<_Songs> {
  final _search = TextEditingController();

  /// The row that shows its buttons.
  String? _open;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _share(PhoneFile f) async {
    final l = L10n.of(context);
    if (!await ref.read(phoneLinkProvider).share(f.file)) {
      ref.read(appNoticeProvider.notifier).warn(l.phoneShareFailed);
    }
  }

  Future<void> _delete(PhoneFile f) async {
    final l = L10n.of(context);
    final yes = await showConfirmDialog(
      context,
      title: l.phoneDelete,
      message: l.phoneDeleteText(ownDirection(f.name)),
      okLabel: l.phoneDelete,
      cancelLabel: l.dialogCancel,
    );
    if (!yes || !mounted) return;
    if (ref.read(phonePlayerProvider).file?.file == f.file) await ref.read(phonePlayerProvider.notifier).stop();
    if (ref.read(documentProvider).path == f.file) {
      final start = builtinTemplate(BuiltinTemplate.basic, l);
      ref.read(documentProvider.notifier).load(start.project, start.song);
    }
    await ref.read(syncStoreProvider).discard(f.path);
    ref.read(recentProjectsProvider.notifier).remove(f.file);
    ref.read(syncProvider.notifier).filesChanged();
  }

  Widget _row(L10n l, AppSettings set, PhoneFile f, PhonePlaying now) {
    final c = context.colors;
    final t = context.type;
    final mine = now.file?.file == f.file;
    final open = _open == f.file;
    final plays = f.kind != PhoneFileKind.other;
    return Container(
      key: ValueKey(f.file),
      decoration: BoxDecoration(
        color: open ? c.surface1 : null,
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (plays)
                Mm6Button(
                  icon: mine && now.playing ? Mm6Icons.pause : Mm6Icons.play,
                  height: 36,
                  minWidth: 36,
                  primary: mine && now.playing,
                  tone: mine && now.playing ? Mm6ButtonTone.accent : Mm6ButtonTone.normal,
                  semanticLabel: mine && now.playing ? l.phonePause : l.phonePlay(f.name),
                  onPressed: mine && now.loading ? null : () => ref.read(phonePlayerProvider.notifier).toggle(f),
                )
              else
                SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(child: Mm6Icon(Mm6Icons.document, color: c.text3)),
                ),
              const SizedBox(width: Sp.x3),
              Expanded(
                child: Pressable(
                  label: l.phoneMoreFor(f.name),
                  expanded: open,
                  onPressed: () => setState(() => _open = open ? null : f.file),
                  builder: (context, _, focused) => Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.name,
                              overflow: TextOverflow.ellipsis,
                              style: t.body.copyWith(
                                color: mine ? c.accentText : c.text1,
                                fontWeight: FontWeight.w500,
                                decoration: focused ? TextDecoration.underline : null,
                              ),
                            ),
                            Text(
                              '${whenText(set, f.modified)} · ${sizeText(set, f.size)}',
                              overflow: TextOverflow.ellipsis,
                              style: t.xs.copyWith(color: c.text3),
                            ),
                          ],
                        ),
                      ),
                      Mm6Icon(open ? Mm6Icons.chevronUp : Mm6Icons.chevronDown, size: 16, color: c.text3),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.only(top: Sp.x2),
              child: Wrap(
                spacing: Sp.x2,
                runSpacing: Sp.x2,
                children: [
                  if (f.kind == PhoneFileKind.project)
                    Mm6Button(label: l.phoneOpenStudio, height: 36, onPressed: () => widget.onStudio(f.file)),
                  Mm6Button(label: l.phoneShare, height: 36, onPressed: () => _share(f)),
                  Mm6Button(label: l.phoneDelete, height: 36, onPressed: () => _delete(f)),
                ],
              ),
            ),
          if (mine && now.error != null)
            Padding(
              padding: const EdgeInsets.only(top: Sp.x1),
              child: Text(
                l.phonePlayFailed(ownDirection(now.error!)),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: t.sm.copyWith(color: c.recordText),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final set = ref.watch(settingsProvider);
    final all = ref.watch(phoneFilesProvider).value;
    final now = ref.watch(phonePlayerProvider);
    if (all == null) return const SizedBox.shrink();
    if (all.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.x5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Sp.x8),
            Text(l.phoneEmpty, style: t.body.copyWith(color: c.text2)),
            const SizedBox(height: Sp.x4),
            Mm6Button(
              label: l.phoneConnect,
              icon: Mm6Icons.sync,
              height: 40,
              primary: true,
              tone: Mm6ButtonTone.accent,
              onPressed: widget.onDevices,
            ),
            const SizedBox(height: Sp.x2),
            Mm6Button(label: l.phoneNew, icon: Mm6Icons.plus, height: 40, onPressed: widget.onNew),
          ],
        ),
      );
    }
    final wanted = _search.text.trim().toLowerCase();
    final found = wanted.isEmpty ? all : [...all.where((f) => f.name.toLowerCase().contains(wanted))];
    final groups = [
      for (final (kind, title) in [
        (PhoneFileKind.project, l.phoneProjects),
        (PhoneFileKind.audio, l.phoneAudio),
        (PhoneFileKind.other, l.phoneOther),
      ])
        (title, [...found.where((f) => f.kind == kind)]),
    ].where((g) => g.$2.isNotEmpty).toList();
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x3, Sp.x4, 0),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: Mm6TextField(
                    controller: _search,
                    hintText: l.phoneSearch,
                    semanticLabel: l.phoneSearch,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: Sp.x2),
                Mm6Button(label: l.phoneNew, icon: Mm6Icons.plus, height: 36, onPressed: widget.onNew),
              ],
            ),
          ),
        ),
        for (final (i, (title, files)) in groups.indexed) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Sp.x4),
            sliver: SliverToBoxAdapter(
              child: SettingsSection(number: i + 1, title: title),
            ),
          ),
          SliverList.builder(itemCount: files.length, itemBuilder: (_, n) => _row(l, set, files[n], now)),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: Sp.x6)),
      ],
    );
  }
}

/// What plays, and how far it is. A tap on the LEDs jumps there.
class _Player extends ConsumerWidget {
  const _Player();

  static String _time(double seconds) {
    final s = seconds.floor();
    return '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(phonePlayerProvider);
    final file = now.file;
    if (file == null || now.error != null) return const SizedBox.shrink();
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final set = ref.watch(settingsProvider);
    final player = ref.read(phonePlayerProvider.notifier);
    final length = now.length;
    return SpokenGroup(
      label: file.name,
      child: Container(
        padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x2, Sp.x4, Sp.x2),
        decoration: BoxDecoration(
          color: c.surface2,
          border: Border(top: BorderSide(color: c.hairline)),
        ),
        child: Row(
          children: [
            Mm6Button(
              icon: now.playing ? Mm6Icons.pause : Mm6Icons.play,
              height: 40,
              minWidth: 40,
              iconSize: 20,
              semanticLabel: now.playing ? l.phonePause : l.phonePlay(file.name),
              onPressed: now.loading ? null : () => player.toggle(file),
            ),
            const SizedBox(width: Sp.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          now.loading ? l.docOpening : file.name,
                          overflow: TextOverflow.ellipsis,
                          style: t.sm.copyWith(color: c.text1),
                        ),
                      ),
                      const SizedBox(width: Sp.x2),
                      Text(
                        set.displayDigits(length == null ? _time(now.at) : '${_time(now.at)} / ${_time(length)}'),
                        textDirection: TextDirection.ltr,
                        style: t.mono(11).copyWith(color: c.text2),
                      ),
                    ],
                  ),
                  // Time runs from left to right in both languages.
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: LayoutBuilder(
                      builder: (context, box) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => player.seek(d.localPosition.dx / box.maxWidth),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: Sp.x2),
                          child: now.loading || now.progress != null
                              ? Mm6LedProgress(value: now.loading ? null : now.progress)
                              : const Mm6LedProgress(value: 0),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Sp.x2),
            Mm6Button(
              icon: Mm6Icons.close,
              iconSize: 14,
              height: 36,
              minWidth: 36,
              semanticLabel: l.settingsClose,
              onPressed: player.stop,
            ),
          ],
        ),
      ),
    );
  }
}

class _Options extends ConsumerWidget {
  const _Options();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(number: 1, title: l.settingsSectionGeneral),
        SettingsRow(
          label: l.settingsLanguage,
          child: Mm6Segmented<String>(
            height: 36,
            options: [('en', l.langEnglish), ('fa', l.langPersian)],
            value: s.languageCode,
            onChanged: n.setLanguage,
          ),
        ),
        SettingsRow(
          label: l.settingsTheme,
          child: Mm6Segmented<ThemePref>(
            height: 36,
            dense: true,
            options: [
              (ThemePref.dark, l.settingsThemeDark),
              (ThemePref.light, l.settingsThemeLight),
              (ThemePref.system, l.settingsThemeSystem),
            ],
            value: s.theme,
            onChanged: n.setTheme,
          ),
        ),
        SettingsSection(number: 2, title: l.phoneStudio),
        SettingsNote(l.phoneStudioNote),
        SettingsSection(number: 3, title: l.setStorage),
        SettingsNote(ownDirection(ref.watch(appDirsProvider).documents)),
        const SizedBox(height: Sp.x2),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Mm6Button(label: l.syncOlder, height: 36, onPressed: () => showOlderVersions(context)),
        ),
        const SizedBox(height: Sp.x5),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Mm6Button(label: l.menuAbout, height: 36, onPressed: () => showMm6AboutDialog(context)),
        ),
      ],
    );
  }
}
