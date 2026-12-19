import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show InputDecoration, OutlineInputBorder, TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/announce.dart';
import '../../core/notice.dart';
import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../design/pressable.dart';
import '../../design/spoken.dart';
import '../../design/still.dart';
import '../../design/typing.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart';
import '../../services/reveal.dart';
import '../channel_rack/rack_state.dart';
import '../mixer/mixer_state.dart' show faderDbText;
import '../playlist/playlist_state.dart';
import '../playlist/waveform_cache.dart';
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart';
import '../../services/import/foreign_project.dart' show ClosedProgram;
import 'browser_actions.dart';
import 'browser_model.dart';
import 'browser_state.dart';

const double _rowHeight = 22;
const double _indentStep = 14;
const _searchRoot = BrowserRoot(RootKind.search);

/// The browser: built-in sounds, favorites, the user's folders, recordings
/// and projects as a tree, with search, preview and drag and drop onto the
/// Channel Rack and the Playlist. Shell text, so it follows the UI
/// direction; only the waveform stays left-to-right.
class BrowserPanel extends ConsumerStatefulWidget {
  const BrowserPanel({super.key});

  @override
  ConsumerState<BrowserPanel> createState() => _BrowserPanelState();
}

class _BrowserPanelState extends ConsumerState<BrowserPanel> with KeyMenu {
  final _search = TextEditingController();
  late final _searchFocus = ref.read(browserSearchFocusProvider);
  late final _focus = ref.read(panelFocusProvider.notifier).nodeOf(PanelId.browser);
  final _scroll = ScrollController();
  final _menu = GlobalKey<MenuHostState>();
  List<BrowserRow> _rows = const [];
  Timer? _doubleTimer;
  String? _doubleId;
  int _revealSeen = 0;

  @override
  void initState() {
    super.initState();
    _search.text = ref.read(browserViewProvider).query;
  }

  @override
  void dispose() {
    _doubleTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  L10n get _l => L10n.of(context);
  BrowserViewNotifier get _vn => ref.read(browserViewProvider.notifier);
  BrowserPrefsNotifier get _prefs => ref.read(browserPrefsProvider.notifier);
  PreviewNotifier get _preview => ref.read(previewProvider.notifier);

  /// Folders a search looks through: every root folder and favorite folder.
  List<String> _searchRoots() => [
    for (final r in ref.read(browserRootsProvider))
      if (r.path != null) r.path!,
    for (final f in ref.read(favoriteEntriesProvider))
      if (f.isFolder) f.path,
  ];

  void _onQuery(String q) => _vn.setQuery(q, _searchRoots());

  void _clearSearch() {
    _search.clear();
    _vn.clearSearch();
  }

  List<BrowserRow> _searchRows(BrowserView view, List<BrowserEntry> builtins, List<BrowserEntry> favorites) {
    final l = _l;
    final words = searchWords(view.query);
    final seen = <String>{};
    final out = <BrowserRow>[];
    void add(BrowserEntry e) {
      final key = e.kind == EntryKind.builtin ? e.path : pathKey(e.path);
      if (!seen.add(key)) return;
      out.add(BrowserRow(id: 'search|$key', kind: RowKind.entry, depth: 0, root: _searchRoot, entry: e));
    }

    for (final b in builtins) {
      if (nameMatches(entryName(l, b), words) || nameMatches(b.name, words)) add(b);
    }
    for (final f in favorites) {
      if (f.kind != EntryKind.builtin && nameMatches(f.name, words)) add(f);
    }
    for (final e in view.results ?? const <BrowserEntry>[]) {
      add(e);
    }
    return out;
  }

  // ---- pointer and keyboard -------------------------------------------------

  void _onPointerDown(BrowserRow row, PointerDownEvent e) {
    _focus.requestFocus();
    if (row.kind != RowKind.root && row.kind != RowKind.entry) return;
    _vn.select(row.id);
    if (e.buttons & kSecondaryMouseButton != 0) {
      _showMenu(row, e.position);
      return;
    }
    if (e.buttons & kPrimaryMouseButton == 0) return;
    final isDouble = _doubleId == row.id;
    _doubleTimer?.cancel();
    _doubleId = isDouble ? null : row.id;
    if (!isDouble) _doubleTimer = Timer(kDoubleTapTimeout, () => _doubleId = null);
    isDouble ? _doubleClick(row) : _click(row);
  }

  bool _inTree(BrowserRow row) => row.root.kind != RootKind.search;

  void _click(BrowserRow row) {
    if (row.expandable && _inTree(row)) {
      _vn.toggle(row);
      return;
    }
    _showOrPlay(row.entry);
  }

  void _showOrPlay(BrowserEntry? e) {
    if (e == null || e.isFolder) return;
    if (e.isSound && ref.read(browserPrefsProvider).autoPreview) {
      _preview.play(e);
    } else {
      _preview.show(e);
    }
  }

  /// The first click already opened or closed a tree folder.
  void _doubleClick(BrowserRow row) {
    if (row.expandable && _inTree(row)) return;
    _enter(row);
  }

  /// Enter: folders open and close (search results show in the tree),
  /// files do what a double click does.
  void _enter(BrowserRow row) {
    final e = row.entry;
    if (row.expandable && _inTree(row)) {
      _vn.toggle(row);
    } else if (e != null && e.isFolder) {
      _reveal(e.path);
    } else if (e != null) {
      activateEntry(context, ref, e);
    }
  }

  Future<void> _reveal(String path) async {
    if (!await _vn.reveal(path, ref.read(browserRootsProvider), ref.read(favoriteEntriesProvider))) return;
    _search.clear();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    final rows = _rows;
    final view = ref.read(browserViewProvider);
    final i = rows.indexWhere((r) => r.id == view.selected);
    final row = i < 0 ? null : rows[i];
    final key = e.logicalKey;
    int? step(int from, int dir) {
      for (var k = from + dir; k >= 0 && k < rows.length; k += dir) {
        if (rows[k].kind == RowKind.root || rows[k].kind == RowKind.entry) return k;
      }
      return null;
    }

    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      final next = i < 0 ? step(-1, 1) : step(i, key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (next != null) _selectIndex(next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.end) {
      final next = key == LogicalKeyboardKey.home ? step(-1, 1) : step(rows.length, -1);
      if (next != null) _selectIndex(next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && view.searchActive) {
      _clearSearch();
      return KeyEventResult.handled;
    }
    if (row == null) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final open = rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
    final close = rtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft;
    if (key == open) {
      if (row.expandable && _inTree(row) && !row.expanded) {
        _vn.expand(row);
        announce(context, _l.spokenOpen(_label(_l, row)));
      } else if (row.expanded) {
        final next = step(i, 1);
        if (next != null && rows[next].depth > row.depth) _selectIndex(next);
      }
      return KeyEventResult.handled;
    }
    if (key == close) {
      if (row.expanded) {
        _vn.collapse(row.id);
        announce(context, _l.spokenClosed(_label(_l, row)));
      } else {
        for (var k = i - 1; k >= 0; k--) {
          if (rows[k].depth < row.depth) {
            _selectIndex(k);
            break;
          }
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _enter(row);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      final entry = row.entry;
      if (entry != null && entry.isSound) _togglePreview(entry);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _togglePreview(BrowserEntry e) {
    final pv = ref.read(previewProvider);
    final sounding = pv.loading || (pv.playing == e && ref.read(previewPositionProvider) >= 0);
    sounding && pv.entry == e ? _preview.stop() : _preview.play(e);
  }

  void _selectIndex(int i) {
    final row = _rows[i];
    _vn.select(row.id);
    _ensureVisible(i);
    announce(context, _spoken(_l, row));
    _showOrPlay(row.entry);
  }

  void _ensureVisible(int i) {
    if (!_scroll.hasClients || i < 0) return;
    final pos = _scroll.position;
    final top = i * _rowHeight;
    final bottom = top + _rowHeight;
    if (top < pos.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _scroll.jumpTo((bottom - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent));
    }
  }

  // ---- menus -----------------------------------------------------------------

  void _showMenu(BrowserRow row, Offset global) {
    final box = _menu.currentContext?.findRenderObject() as RenderBox?;
    if (box != null) _menu.currentState!.open(box.globalToLocal(global), _menuFor(row));
  }

  /// The menu of the selected row, under it.
  @override
  bool openKeyMenu() {
    final i = _rows.indexWhere((r) => r.id == ref.read(browserViewProvider).selected);
    final box = _menu.currentContext?.findRenderObject() as RenderBox?;
    if (i < 0 || box == null || !_focus.hasPrimaryFocus) return false;
    _ensureVisible(i);
    final y = (i + 1) * _rowHeight - (_scroll.hasClients ? _scroll.position.pixels : 0);
    final x = Sp.x1 + _rows[i].depth * _indentStep + 16;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _menu.currentState!.open(Offset(rtl ? box.size.width - x : x, y), _menuFor(_rows[i]), keyboard: true);
    return true;
  }

  /// The selected Channel Rack channel, if it is a sampler.
  Channel? _selectedSampler() {
    final project = ref.read(projectProvider);
    for (final id in ref.read(rackViewProvider).selected) {
      final ch = project.channelById(id);
      if (ch != null && ch.isSampler) return ch;
    }
    return null;
  }

  Future<void> _useInPlaylist(BrowserEntry e) async {
    final info = await loadBrowserSound(context, ref, e);
    if (info == null || !mounted) return;
    final l = _l;
    ref.read(waveformCacheProvider).evict(info.id);
    ref.read(playlistProvider.notifier).useAudio(info.id);
    ref.read(workspaceProvider.notifier).show(PanelId.playlist);
    ref.read(appNoticeProvider.notifier).show(l.browserUseInPlaylistNotice(entryName(l, e)));
  }

  List<Mm6MenuEntry> _menuFor(BrowserRow row) {
    final l = _l;
    final reveal = ref.read(revealFileProvider);
    final e = row.entry;
    if (row.kind == RowKind.root) {
      final path = row.root.path;
      return [
        if (path != null) ...[
          Mm6MenuEntry(label: l.browserRefresh, onSelected: () => _vn.load(path)),
          if (!onWeb) Mm6MenuEntry(label: l.browserShowInFolder, onSelected: () => reveal(path)),
        ],
        if (row.root.kind == RootKind.folder)
          Mm6MenuEntry(label: l.browserRemoveFolder, onSelected: () => _prefs.removeFolder(path!)),
      ];
    }
    if (e == null) return const [];
    final target = e.isSound ? _selectedSampler() : null;
    final favorite = _prefs.isFavorite(e.path);
    return [
      if (e.isSound) ...[
        Mm6MenuEntry(label: l.browserPreview, onSelected: () => _preview.play(e)),
        Mm6MenuEntry(label: l.browserAddToRack, onSelected: () => addChannelFromBrowser(context, ref, e)),
        if (target != null)
          Mm6MenuEntry(
            label: l.browserReplaceSample(target.name),
            onSelected: () => replaceChannelSound(context, ref, target.id, e),
          ),
        Mm6MenuEntry(label: l.browserUseInPlaylist, onSelected: () => _useInPlaylist(e)),
      ],
      if (e.kind == EntryKind.soundFont)
        Mm6MenuEntry(label: l.browserAddToRack, onSelected: () => addChannelFromBrowser(context, ref, e)),
      if (e.kind == EntryKind.project)
        Mm6MenuEntry(label: l.browserOpenProject, onSelected: () => activateEntry(context, ref, e)),
      if (e.kind == EntryKind.midi)
        Mm6MenuEntry(label: l.browserImportMidi, onSelected: () => activateEntry(context, ref, e)),
      if (e.kind == EntryKind.preset)
        Mm6MenuEntry(label: l.browserAddPreset, onSelected: () => activateEntry(context, ref, e)),
      if (e.kind == EntryKind.score)
        Mm6MenuEntry(label: l.browserImportScore, onSelected: () => activateEntry(context, ref, e)),
      if (e.kind == EntryKind.archive)
        Mm6MenuEntry(label: l.browserOpenArchive, onSelected: () => activateEntry(context, ref, e)),
      if (e.kind == EntryKind.closed)
        Mm6MenuEntry(label: l.browserBringOver, onSelected: () => activateEntry(context, ref, e)),
      if (e.isFolder && _inTree(row)) Mm6MenuEntry(label: l.browserRefresh, onSelected: () => _vn.load(e.path)),
      Mm6MenuEntry(
        label: favorite ? l.browserRemoveFavorite : l.browserAddFavorite,
        onSelected: () => _prefs.toggleFavorite(e.path),
      ),
      if (e.kind != EntryKind.builtin) ...[
        if (!_inTree(row)) Mm6MenuEntry(label: l.browserShowInTree, onSelected: () => _reveal(e.path)),
        // A web page has no folders to show: a file is downloaded instead.
        if (!onWeb)
          Mm6MenuEntry(label: l.browserShowInFolder, onSelected: () => reveal(e.path))
        else if (!e.isFolder)
          Mm6MenuEntry(label: l.webDownload, onSelected: () => reveal(e.path)),
      ],
    ];
  }

  Future<void> _addFolder() async {
    if (onWeb) return _upload();
    final picked = await ref.read(folderDialogProvider)();
    if (picked == null || !mounted) return;
    final l = _l;
    if (!_prefs.addFolder(picked)) {
      ref.read(appNoticeProvider.notifier).show(l.browserFolderExists(p.basename(picked)));
      return;
    }
    final root = BrowserRoot(RootKind.folder, p.normalize(picked));
    await _vn.expand(BrowserRow(id: root.id, kind: RowKind.root, depth: 0, root: root));
  }

  /// A web page cannot be given a folder: the sounds picked are copied into
  /// the browser's storage, and their folder is shown.
  Future<void> _upload() async {
    final l = _l;
    final picked = await ref.read(openFilesDialogProvider)(
      FileKind(l.fileKindAudio, const [...audioExtensions, ...soundFontExtensions]),
    );
    if (picked.isEmpty || !mounted) return;
    final folder = p.dirname(picked.first);
    _prefs.addFolder(folder);
    final root = BrowserRoot(RootKind.folder, p.normalize(folder));
    await _vn.load(root.path!);
    await _vn.expand(BrowserRow(id: root.id, kind: RowKind.root, depth: 0, root: root));
  }

  // ---- build ---------------------------------------------------------------

  String _label(L10n l, BrowserRow row) {
    if (row.kind == RowKind.root) {
      return switch (row.root.kind) {
        RootKind.builtin => l.browserRootBuiltin,
        RootKind.favorites => l.browserRootFavorites,
        RootKind.recordings => l.browserRootRecordings,
        RootKind.projects => l.browserRootProjects,
        RootKind.folder => p.basename(row.root.path!).isEmpty ? row.root.path! : p.basename(row.root.path!),
        RootKind.search => '',
      };
    }
    final e = row.entry;
    if (e != null) return entryName(l, e);
    return switch (row.kind) {
      RowKind.loading => l.browserLoading,
      RowKind.empty => row.root.kind == RootKind.favorites && row.depth == 1 ? l.browserNoFavorites : l.browserEmpty,
      RowKind.error =>
        row.message == BrowserViewNotifier.missingFolder
            ? l.browserFolderMissing
            : l.browserFolderError(row.message ?? ''),
      _ => '',
    };
  }

  /// What a screen reader says: a folder by its name, with whether it is
  /// open; a sound by its name.
  String _spoken(L10n l, BrowserRow row) {
    final name = [_label(l, row), ?_subtitle(l, row)].join(', ');
    if (!row.expandable || !_inTree(row)) return name;
    return row.expanded ? l.spokenOpen(name) : l.spokenClosed(name);
  }

  /// Where a search result lives.
  String? _subtitle(L10n l, BrowserRow row) {
    final e = row.entry;
    if (_inTree(row) || e == null) return null;
    if (e.kind == EntryKind.builtin) return l.browserRootBuiltin;
    return p.basename(p.dirname(e.path));
  }

  Widget _rowWidget(BrowserRow row, {required L10n l, required bool selected, required Set<String> favorites}) {
    final e = row.entry;
    final favorite = e != null && favorites.contains(e.kind == EntryKind.builtin ? e.path : pathKey(e.path));
    final label = _label(l, row);
    Widget child = _RowTile(
      row: row,
      label: label,
      subtitle: _subtitle(l, row),
      selected: selected,
      favorite: favorite,
      onPointerDown: (ev) => _onPointerDown(row, ev),
      onStar: e == null ? null : () => _prefs.toggleFavorite(e.path),
    );
    if (e != null && e.isDraggable) {
      child = Draggable<BrowserEntry>(
        data: e,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: _DragChip(icon: _entryIcon(e, expanded: false), label: label),
        child: child,
      );
    }
    if (row.kind == RowKind.root || row.kind == RowKind.entry) {
      child = Spoken(
        label: _spoken(l, row),
        selected: selected,
        onTap: () {
          _focus.requestFocus();
          _vn.select(row.id);
          _click(row);
        },
        child: ExcludeSemantics(child: child),
      );
    }
    final hint = switch (e?.kind) {
      null => row.kind == RowKind.root ? row.root.path : null,
      EntryKind.builtin => l.browserBuiltinHint,
      _ => e!.path,
    };
    return hint == null ? child : Hint(message: hint, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final view = ref.watch(browserViewProvider);
    final roots = ref.watch(browserRootsProvider);
    final favorites = ref.watch(favoriteEntriesProvider);
    final builtins = ref.watch(builtinEntriesProvider);
    final prefs = ref.watch(browserPrefsProvider);
    final rows = _rows = view.searchActive
        ? _searchRows(view, builtins, favorites)
        : flattenTree(
            roots: roots,
            expanded: view.expanded,
            listings: view.listings,
            childrenOf: (r) => switch (r.kind) {
              RootKind.builtin => builtins,
              RootKind.favorites => favorites,
              _ => null,
            },
          );
    if (view.reveal != _revealSeen) {
      _revealSeen = view.reveal;
      final at = rows.indexWhere((r) => r.id == view.selected);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureVisible(at);
      });
    }
    final favoriteKeys = {for (final f in prefs.favorites) f.startsWith('builtin:') ? f : pathKey(f)};

    final list = SpokenArea(
      label: l.spokenSounds,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: MenuHost(
          key: _menu,
          child: ListView.builder(
            controller: _scroll,
            itemExtent: _rowHeight,
            itemCount: rows.length,
            addRepaintBoundaries: false,
            itemBuilder: (context, i) => Still(
              child: _rowWidget(rows[i], l: l, selected: rows[i].id == view.selected, favorites: favoriteKeys),
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 36,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
            child: Row(
              children: [
                Expanded(
                  child: Hint(
                    message: l.browserKeysHint,
                    child: _SearchField(
                      controller: _search,
                      focusNode: _searchFocus,
                      hint: l.browserSearchHint,
                      onChanged: _onQuery,
                      onClear: _clearSearch,
                      onEscape: () => _search.text.isEmpty ? _focus.requestFocus() : _clearSearch(),
                      onDown: () {
                        _focus.requestFocus();
                        if (rows.isNotEmpty) _selectIndex(0);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: Sp.x1),
                Mm6Button(
                  icon: Mm6Icons.headphones,
                  iconSize: 14,
                  selected: prefs.autoPreview,
                  semanticLabel: l.browserAutoPreview,
                  hint: l.browserAutoPreviewHint,
                  onPressed: () => _prefs.setAutoPreview(!prefs.autoPreview),
                ),
                const SizedBox(width: Sp.x1),
                Mm6Button(
                  icon: Mm6Icons.plus,
                  iconSize: 14,
                  semanticLabel: onWeb ? l.webUploadSounds : l.browserAddFolder,
                  hint: onWeb ? l.webUploadSoundsHint : l.browserAddFolderHint,
                  onPressed: _addFolder,
                ),
                const SizedBox(width: Sp.x1),
                Mm6MenuButton(
                  icon: Mm6Icons.chevronDown,
                  semanticLabel: l.browserMore,
                  hint: l.browserMore,
                  entries: () => [
                    Mm6MenuEntry(label: onWeb ? l.webUploadSounds : l.browserAddFolder, onSelected: _addFolder),
                    Mm6MenuEntry(label: l.browserRefresh, onSelected: _vn.refresh),
                    Mm6MenuEntry(label: l.browserCollapseAll, onSelected: _vn.collapseAll),
                  ],
                ),
              ],
            ),
          ),
        ),
        Container(height: 1, color: c.hairline),
        if (view.searchActive) _SearchStatus(view: view, count: rows.length),
        Expanded(child: list),
        Container(height: 1, color: c.hairline),
        const _PreviewStrip(),
      ],
    );
  }
}

Mm6Icons _entryIcon(BrowserEntry e, {required bool expanded}) => switch (e.kind) {
  EntryKind.folder => expanded ? Mm6Icons.folderOpen : Mm6Icons.folder,
  EntryKind.audio => Mm6Icons.fileAudio,
  EntryKind.builtin => Mm6Icons.waveform,
  EntryKind.project => Mm6Icons.song,
  EntryKind.midi => Mm6Icons.pianoRoll,
  EntryKind.soundFont || EntryKind.preset => Mm6Icons.plugin,
  EntryKind.score => Mm6Icons.pianoRoll,
  EntryKind.archive => Mm6Icons.folder,
  EntryKind.closed => Mm6Icons.song,
};

Mm6Icons? _rowIcon(BrowserRow row) {
  if (row.entry case final e?) return _entryIcon(e, expanded: row.expanded);
  if (row.kind != RowKind.root) return null;
  return switch (row.root.kind) {
    RootKind.builtin => Mm6Icons.waveform,
    RootKind.favorites => Mm6Icons.starFilled,
    RootKind.recordings => Mm6Icons.mic,
    RootKind.projects => Mm6Icons.song,
    RootKind.folder || RootKind.search => row.expanded ? Mm6Icons.folderOpen : Mm6Icons.folder,
  };
}

/// One line of the tree or of the search results.
class _RowTile extends StatefulWidget {
  const _RowTile({
    required this.row,
    required this.label,
    required this.selected,
    required this.favorite,
    required this.onPointerDown,
    this.subtitle,
    this.onStar,
  });

  final BrowserRow row;
  final String label;
  final String? subtitle;
  final bool selected;
  final bool favorite;
  final ValueChanged<PointerDownEvent> onPointerDown;

  /// Stars or unstars the entry (null = no star on this row).
  final VoidCallback? onStar;

  @override
  State<_RowTile> createState() => _RowTileState();
}

class _RowTileState extends State<_RowTile> {
  bool _hover = false;
  bool _starDown = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final row = widget.row;
    final sel = widget.selected;
    final root = row.kind == RowKind.root;
    final pseudo = row.kind != RowKind.root && row.kind != RowKind.entry;
    final fg = sel ? c.onAccent : (pseudo ? c.text3 : (root ? c.text2 : c.text1));
    final icon = _rowIcon(row);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final showStar = widget.onStar != null && (widget.favorite || _hover);
    final label = root && !t.isPersian && row.root.kind != RootKind.folder ? widget.label.toUpperCase() : widget.label;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_starDown) {
          _starDown = false;
          return;
        }
        widget.onPointerDown(e);
      },
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Container(
          color: sel ? c.accent : (_hover && !pseudo ? c.surface2 : null),
          padding: EdgeInsetsDirectional.only(start: Sp.x1 + row.depth * _indentStep, end: Sp.x2),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                child: row.expandable && row.root.kind != RootKind.search
                    ? Mm6Icon(
                        row.expanded ? Mm6Icons.chevronDown : (rtl ? Mm6Icons.chevronLeft : Mm6Icons.chevronRight),
                        size: 12,
                        color: sel ? c.onAccent : c.text3,
                      )
                    : null,
              ),
              const SizedBox(width: 2),
              if (icon != null) ...[
                Mm6Icon(icon, size: 14, color: sel ? c.onAccent : (root ? c.text2 : c.text3)),
                const SizedBox(width: Sp.x1 + 2),
              ],
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: label,
                    children: [
                      if (widget.subtitle != null)
                        TextSpan(
                          text: '  ${widget.subtitle}',
                          style: t.xs.copyWith(color: sel ? c.onAccent : c.text3),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (root ? t.label : t.sm).copyWith(color: fg),
                ),
              ),
              if (showStar)
                Listener(
                  onPointerDown: (_) => _starDown = true,
                  onPointerUp: (_) => widget.onStar?.call(),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: Sp.x1),
                    child: Mm6Icon(
                      widget.favorite ? Mm6Icons.starFilled : Mm6Icons.star,
                      size: 13,
                      color: sel ? c.onAccent : (widget.favorite ? c.accentText : c.text3),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What follows the pointer while a row is dragged: a hairline tag, no
/// shadow.
class _DragChip extends StatelessWidget {
  const _DragChip({required this.icon, required this.label});
  final Mm6Icons icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = context.type.sm.copyWith(color: c.text1, decoration: TextDecoration.none);
    return DefaultTextStyle(
      style: style,
      child: Transform.translate(
        offset: const Offset(10, 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: Sp.x1),
          decoration: BoxDecoration(
            color: c.surface2,
            border: Border.all(color: c.accent),
            borderRadius: Radii.controlBr,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mm6Icon(icon, size: 14, color: c.text2),
              const SizedBox(width: Sp.x1),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    required this.onEscape,
    required this.onDown,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onEscape;

  /// Arrow down: on to the list.
  final VoidCallback onDown;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: Radii.controlBr,
      borderSide: BorderSide(color: color),
    );
    return TypingKeys(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): onEscape,
          const SingleActivator(LogicalKeyboardKey.arrowDown): onDown,
        },
        child: SizedBox(
          height: 26,
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            onChanged: onChanged,
            cursorColor: c.accent,
            cursorWidth: 1.5,
            style: context.type.sm.copyWith(color: c.text1),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: c.bg,
              hintText: hint,
              hintStyle: context.type.sm.copyWith(color: c.text3),
              contentPadding: const EdgeInsets.symmetric(horizontal: Sp.x1, vertical: 6),
              prefixIcon: Padding(
                padding: const EdgeInsetsDirectional.only(start: 6, end: Sp.x1),
                child: Mm6Icon(Mm6Icons.search, size: 14, color: c.text3),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              suffixIcon: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => controller.text.isEmpty
                    ? const SizedBox.shrink()
                    : Pressable(
                        label: L10n.of(context).browserClearSearch,
                        onPressed: onClear,
                        builder: (context, hover, focused) => Padding(
                          padding: const EdgeInsetsDirectional.only(start: Sp.x1, end: 6),
                          child: Mm6Icon(
                            Mm6Icons.close,
                            size: 12,
                            color: focused
                                ? c.accentText
                                : hover
                                ? c.text1
                                : c.text3,
                          ),
                        ),
                      ),
              ),
              suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 24),
              enabledBorder: border(c.hairline),
              focusedBorder: border(c.accent),
              border: border(c.hairline),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Searching…", how many were found, or that nothing was.
class _SearchStatus extends ConsumerWidget {
  const _SearchStatus({required this.view, required this.count});
  final BrowserView view;
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final n = s.uiDigits('$count');
    final text = view.searching
        ? l.browserSearching
        : count == 0
        ? l.browserNoResults(view.query.trim())
        : view.complete
        ? l.browserResults(n)
        : l.browserResultsCapped(n);
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.type.xs.copyWith(color: c.text3),
      ),
    );
  }
}

/// 0.42 s · 1:05 (with the app's digits).
String _durationText(AppSettings s, double secs) {
  if (secs < 60) return s.uiDigits('${secs.toStringAsFixed(secs < 10 ? 2 : 1)} s');
  final whole = secs.round();
  return s.uiDigits('${whole ~/ 60}:${(whole % 60).toString().padLeft(2, '0')}');
}

String _rateText(AppSettings s, int rate) {
  final k = rate / 1000;
  final t = k == k.roundToDouble() ? k.round().toString() : k.toStringAsFixed(1);
  return s.uiDigits('$t kHz');
}

/// The sound last clicked: name, facts, waveform with the play position,
/// play / stop and the preview volume.
class _PreviewStrip extends ConsumerWidget {
  const _PreviewStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pv = ref.watch(previewProvider);
    final prefs = ref.watch(browserPrefsProvider);
    final sounding = ref.watch(previewPositionProvider.select((x) => x >= 0));
    final e = pv.entry;
    final info = pv.info;
    final active = pv.loading || (sounding && pv.playing == e && e != null);

    String facts() {
      if (pv.error != null) return l.browserPreviewFailed(pv.error!);
      if (e == null) return l.browserNothingSelected;
      if (pv.loading && info == null) return l.browserLoading;
      if (info == null) {
        return switch (e.kind) {
          EntryKind.project => l.browserKindProject,
          EntryKind.midi => l.browserKindMidi,
          EntryKind.soundFont => l.browserKindSoundFont,
          EntryKind.preset => l.browserKindPreset,
          EntryKind.score => l.browserKindScore,
          EntryKind.archive => l.browserKindArchive,
          EntryKind.closed => l.browserKindClosed(ClosedProgram.of(e.path)!.title),
          _ => l.browserPreviewHint,
        };
      }
      final parts = [
        if (info.id.startsWith('preview:'))
          l.browserPreviewCut(_durationText(s, info.durationSecs))
        else
          _durationText(s, info.durationSecs),
        _rateText(s, info.sampleRate),
        info.channels == 1 ? l.browserMono : l.browserStereo,
      ];
      return parts.join(' · ');
    }

    return Container(
      height: 72,
      padding: const EdgeInsets.fromLTRB(Sp.x2, Sp.x2, Sp.x2, Sp.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Mm6Button(
                icon: active ? Mm6Icons.stop : Mm6Icons.play,
                iconSize: 14,
                semanticLabel: active ? l.browserStop : l.browserPreview,
                hint: active ? l.browserStop : l.browserPreview,
                onPressed: e == null || !e.isSound
                    ? null
                    : () => active
                          ? ref.read(previewProvider.notifier).stop()
                          : ref.read(previewProvider.notifier).play(e),
              ),
              const SizedBox(width: Sp.x2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e == null ? l.panelBrowser : entryName(l, e),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.sm.copyWith(color: e == null ? c.text3 : c.text1),
                    ),
                    Text(
                      facts(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.xs.copyWith(color: pv.error != null ? c.recordText : c.text3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Sp.x1),
              Mm6Knob(
                value: prefs.volume,
                defaultValue: previewUnity,
                size: 26,
                label: l.browserVolume,
                showLabel: false,
                hint: l.browserVolume,
                valueText: (v) => '${faderDbText(s, v)} dB',
                onChanged: (v) => ref.read(browserPrefsProvider.notifier).setVolume(v, save: false),
                onChangeEnd: (v) => ref.read(browserPrefsProvider.notifier).setVolume(v),
              ),
            ],
          ),
          const SizedBox(height: Sp.x1),
          Expanded(
            child: LtrEditor(
              child: info == null
                  ? const SizedBox.expand()
                  : _Waveform(id: info.id, showCursor: pv.playing == e && e != null),
            ),
          ),
        ],
      ),
    );
  }
}

/// The sound's waveform (min/max per pixel column) and the play position.
class _Waveform extends ConsumerStatefulWidget {
  const _Waveform({required this.id, required this.showCursor});
  final String id;
  final bool showCursor;

  @override
  ConsumerState<_Waveform> createState() => _WaveformState();
}

class _WaveformState extends ConsumerState<_Waveform> {
  static const _buckets = 400;
  Float32List? _peaks;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Waveform old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _load();
  }

  void _load() {
    final id = widget.id;
    _peaks = null;
    ref.read(engineApiProvider).samplePeaks(id, _buckets).then((v) {
      if (mounted && widget.id == id) setState(() => _peaks = v);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: CustomPaint(painter: _WavePainter(_peaks, c.text2, c.hairline))),
        if (widget.showCursor) const _Cursor(),
      ],
    );
  }
}

class _Cursor extends ConsumerWidget {
  const _Cursor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(previewPositionProvider);
    if (pos < 0) return const SizedBox.shrink();
    return RepaintBoundary(child: CustomPaint(painter: _CursorPainter(pos, context.colors.accent)));
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.color, this.axis);
  final Float32List? peaks;
  final Color color;
  final Color axis;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = axis);
    final pk = peaks;
    if (pk == null || pk.length < 2 || size.width <= 0) return;
    final n = pk.length ~/ 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final cols = size.width.floor();
    for (var x = 0; x < cols; x++) {
      final a = x * n ~/ cols;
      final b = ((x + 1) * n ~/ cols).clamp(a + 1, n);
      var lo = 0.0;
      var hi = 0.0;
      for (var i = a; i < b; i++) {
        if (pk[i * 2] < lo) lo = pk[i * 2];
        if (pk[i * 2 + 1] > hi) hi = pk[i * 2 + 1];
      }
      final top = mid - hi.clamp(-1.0, 1.0) * mid;
      final bottom = mid - lo.clamp(-1.0, 1.0) * mid;
      canvas.drawLine(Offset(x + 0.5, top), Offset(x + 0.5, bottom < top + 1 ? top + 1 : bottom), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.peaks != peaks || old.color != color || old.axis != axis;
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.position, this.color);
  final double position;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final x = (position.clamp(0.0, 1.0) * size.width).roundToDouble() + 0.5;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CursorPainter old) => old.position != position || old.color != color;
}
