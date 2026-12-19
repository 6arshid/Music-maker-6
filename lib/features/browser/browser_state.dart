import 'dart:async';
import 'dart:convert';

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show FocusNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/background.dart';
import '../../core/fs.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import 'browser_model.dart';

/// Knob position of unity gain (as the mixer faders).
const double previewUnity = 0.8;

/// Preview knob position → linear gain (the faders' square law).
double previewGain(double volume) => math.pow(volume.clamp(0.0, 1.0) / previewUnity, 2).toDouble();

/// What the browser keeps between sessions.
@immutable
class BrowserPrefs {
  const BrowserPrefs({
    this.folders = const [],
    this.favorites = const [],
    this.autoPreview = true,
    this.volume = previewUnity,
  });

  /// Folders the user added as roots.
  final List<String> folders;

  /// Starred files and folders (paths) and built-in sounds (bank ids).
  final List<String> favorites;

  /// A click on a sound plays it.
  final bool autoPreview;

  /// Preview volume, 0–1 (0.8 = unity).
  final double volume;

  BrowserPrefs copyWith({List<String>? folders, List<String>? favorites, bool? autoPreview, double? volume}) =>
      BrowserPrefs(
        folders: folders ?? this.folders,
        favorites: favorites ?? this.favorites,
        autoPreview: autoPreview ?? this.autoPreview,
        volume: volume ?? this.volume,
      );

  Map<String, Object?> toJson() => {
    'folders': folders,
    'favorites': favorites,
    'autoPreview': autoPreview,
    'volume': volume,
  };

  factory BrowserPrefs.fromJson(Map<String, Object?> j) {
    List<String> strings(Object? v) => v is List
        ? [
            for (final x in v)
              if (x is String && x.isNotEmpty) x,
          ]
        : const [];
    final volume = j['volume'];
    return BrowserPrefs(
      folders: strings(j['folders']),
      favorites: strings(j['favorites']),
      autoPreview: j['autoPreview'] is bool ? j['autoPreview'] as bool : true,
      volume: volume is num && volume.isFinite ? volume.toDouble().clamp(0.0, 1.0) : previewUnity,
    );
  }
}

class BrowserPrefsNotifier extends Notifier<BrowserPrefs> {
  static const key = 'browser.prefs';

  @override
  BrowserPrefs build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(key);
    if (raw == null) return const BrowserPrefs();
    try {
      final j = jsonDecode(raw);
      return j is Map<String, Object?> ? BrowserPrefs.fromJson(j) : const BrowserPrefs();
    } on FormatException {
      return const BrowserPrefs();
    }
  }

  void _set(BrowserPrefs next) {
    state = next;
    ref.read(sharedPreferencesProvider).setString(key, jsonEncode(next.toJson()));
  }

  /// Adds a folder root; false when it is already one.
  bool addFolder(String path) {
    final folder = p.normalize(path);
    if (state.folders.any((f) => samePath(f, folder))) return false;
    _set(state.copyWith(folders: [...state.folders, folder]));
    return true;
  }

  void removeFolder(String path) => _set(
    state.copyWith(
      folders: [
        for (final f in state.folders)
          if (!samePath(f, path)) f,
      ],
    ),
  );

  bool isFavorite(String path) => state.favorites.any((f) => _sameItem(f, path));

  void toggleFavorite(String path) {
    final next = isFavorite(path)
        ? [
            for (final f in state.favorites)
              if (!_sameItem(f, path)) f,
          ]
        : [...state.favorites, path];
    _set(state.copyWith(favorites: next));
  }

  void setAutoPreview(bool on) => _set(state.copyWith(autoPreview: on));

  /// Preview volume; [save] = false while a knob is still moving.
  void setVolume(double volume, {bool save = true}) {
    final next = state.copyWith(volume: volume.clamp(0.0, 1.0));
    save ? _set(next) : state = next;
    ref.read(engineApiProvider).previewSetGain(previewGain(next.volume));
  }

  static bool _sameItem(String a, String b) =>
      a.startsWith('builtin:') || b.startsWith('builtin:') ? a == b : samePath(a, b);
}

final browserPrefsProvider = NotifierProvider<BrowserPrefsNotifier, BrowserPrefs>(BrowserPrefsNotifier.new);

/// Reads a folder; tests substitute a synchronous reader.
final folderReaderProvider = Provider<Future<List<BrowserEntry>> Function(String dir)>((ref) => listFolder);

/// [searchFolders] in a worker isolate (top level, so only the search is
/// sent there).
Future<SearchResult> searchFoldersInBackground(FolderSearch search) => inBackground(() => searchFolders(search));

/// Runs a folder search away from the UI thread; tests run it in place.
final folderSearchProvider = Provider<Future<SearchResult> Function(FolderSearch search)>(
  (ref) => searchFoldersInBackground,
);

/// The roots, in the order the browser shows them.
final browserRootsProvider = Provider<List<BrowserRoot>>((ref) {
  final dirs = ref.watch(appDirsProvider);
  final folders = ref.watch(browserPrefsProvider.select((x) => x.folders));
  return [
    const BrowserRoot(RootKind.builtin),
    const BrowserRoot(RootKind.favorites),
    for (final f in folders) BrowserRoot(RootKind.folder, f),
    BrowserRoot(RootKind.recordings, dirs.recordings),
    BrowserRoot(RootKind.projects, dirs.projects),
  ];
});

/// The engine's own sounds as entries (engine names; the panel shows the
/// translated ones).
final builtinEntriesProvider = Provider<List<BrowserEntry>>(
  (ref) => [
    for (final b in ref.watch(engineApiProvider).builtinSounds()) BrowserEntry(EntryKind.builtin, b.id, b.name),
  ],
);

/// The favorites as entries, folders first. Built-in sounds keep the
/// engine's name here; the panel shows the translated one.
final favoriteEntriesProvider = Provider<List<BrowserEntry>>((ref) {
  final favorites = ref.watch(browserPrefsProvider.select((x) => x.favorites));
  final engine = ref.watch(engineApiProvider);
  final out = <BrowserEntry>[
    for (final f in favorites)
      if (f.startsWith('builtin:'))
        BrowserEntry(EntryKind.builtin, f, engine.sampleInfo(f)?.name ?? f)
      else if (fs.isDirectorySync(f))
        BrowserEntry(EntryKind.folder, f, p.basename(f))
      else
        ?BrowserEntry.at(f, folder: false),
  ];
  out.sort(compareEntries);
  return out;
});

/// Searches shorter than this list nothing.
const int minSearchLength = 2;

/// The tree's open nodes and folder contents, the selection and search.
@immutable
class BrowserView {
  const BrowserView({
    this.expanded = const {},
    this.listings = const {},
    this.selected,
    this.query = '',
    this.results,
    this.complete = true,
    this.searching = false,
    this.reveal = 0,
  });

  final Set<String> expanded;

  /// Folder contents by path key.
  final Map<String, FolderListing> listings;

  /// Node id (tree) or path (search results) of the selected row.
  final String? selected;
  final String query;

  /// What the folder search found; null while no search is active.
  final List<BrowserEntry>? results;
  final bool complete;
  final bool searching;

  /// Bumped to ask the list to bring the selection into view.
  final int reveal;

  bool get searchActive => query.trim().length >= minSearchLength;

  BrowserView copyWith({
    Set<String>? expanded,
    Map<String, FolderListing>? listings,
    String? selected,
    bool clearSelected = false,
    String? query,
    List<BrowserEntry>? results,
    bool clearResults = false,
    bool? complete,
    bool? searching,
    int? reveal,
  }) => BrowserView(
    expanded: expanded ?? this.expanded,
    listings: listings ?? this.listings,
    selected: clearSelected ? null : (selected ?? this.selected),
    query: query ?? this.query,
    results: clearResults ? null : (results ?? this.results),
    complete: complete ?? this.complete,
    searching: searching ?? this.searching,
    reveal: reveal ?? this.reveal,
  );
}

class BrowserViewNotifier extends Notifier<BrowserView> {
  Timer? _debounce;
  int _searchGen = 0;

  /// Delay between typing and searching.
  static const searchDelay = Duration(milliseconds: 200);

  @override
  BrowserView build() {
    ref.onDispose(() => _debounce?.cancel());
    return const BrowserView();
  }

  void select(String? id) => state = id == null ? state.copyWith(clearSelected: true) : state.copyWith(selected: id);

  /// Opens a root or folder row (reading the folder) or closes it.
  Future<void> toggle(BrowserRow row) => row.expanded ? Future.sync(() => collapse(row.id)) : expand(row);

  void collapse(String id) => state = state.copyWith(expanded: {...state.expanded}..remove(id));

  Future<void> expand(BrowserRow row) async {
    if (!row.expandable) return;
    state = state.copyWith(expanded: {...state.expanded, row.id});
    final folder = row.kind == RowKind.root ? row.root.path : row.entry?.path;
    if (folder != null) await load(folder);
  }

  /// Reads [folder] again. The app's own folders (recordings, projects)
  /// list empty until they exist; any other folder that is gone says so.
  Future<void> load(String folder) async {
    final key = pathKey(folder);
    final old = state.listings[key];
    state = state.copyWith(
      listings: {
        ...state.listings,
        key: FolderListing(folder: folder, entries: old?.entries ?? const [], loading: true),
      },
    );
    FolderListing next;
    try {
      next = FolderListing(folder: folder, entries: await ref.read(folderReaderProvider)(folder));
    } on FileSystemException catch (e) {
      final dirs = ref.read(appDirsProvider);
      final appFolder = samePath(folder, dirs.recordings) || samePath(folder, dirs.projects);
      final missing = !fs.directory(folder).existsSync();
      next = missing && appFolder
          ? FolderListing(folder: folder)
          : FolderListing(folder: folder, error: missing ? missingFolder : (e.osError?.message ?? e.message));
    }
    if (!ref.mounted) return;
    state = state.copyWith(listings: {...state.listings, key: next});
  }

  /// Error text of a folder that does not exist (the panel translates it).
  static const missingFolder = '\u0000missing';

  /// Reads every folder the tree has read before again.
  Future<void> refresh() async {
    final folders = [
      for (final e in state.listings.entries)
        if (!e.value.loading) e.value.folder ?? e.key,
    ];
    await Future.wait([for (final f in folders) load(f)]);
  }

  /// Search text changed: searches after a short pause.
  void setQuery(String query, List<String> roots) {
    _debounce?.cancel();
    _searchGen++;
    state = state.copyWith(query: query, clearResults: true, searching: false, complete: true);
    if (!state.searchActive) return;
    state = state.copyWith(searching: true);
    _debounce = Timer(searchDelay, () => _search(query, roots));
  }

  Future<void> _search(String query, List<String> roots) async {
    final gen = ++_searchGen;
    final result = await ref.read(folderSearchProvider)(FolderSearch(roots, query));
    if (!ref.mounted || gen != _searchGen) return;
    state = state.copyWith(results: result.entries, complete: result.complete, searching: false);
  }

  void clearSearch() {
    _debounce?.cancel();
    _searchGen++;
    state = state.copyWith(query: '', clearResults: true, searching: false, complete: true);
  }

  void collapseAll() => state = state.copyWith(expanded: const {});

  /// Leaves the search and opens the tree down to [path], selecting it:
  /// under the deepest root folder that holds it, else under the favorite
  /// folder that does. False when neither holds it.
  Future<bool> reveal(String path, List<BrowserRoot> roots, List<BrowserEntry> favorites) async {
    BrowserRoot? root;
    String? base;
    // Node of a favorite folder the walk starts from (null = the root row).
    String? baseId;
    for (final r in roots) {
      final rp = r.path;
      if (rp == null || !isWithin(rp, path)) continue;
      if (base == null || rp.length > base.length) {
        root = r;
        base = rp;
      }
    }
    if (root == null) {
      const favoritesRoot = BrowserRoot(RootKind.favorites);
      for (final f in favorites) {
        if (!f.isFolder || !isWithin(f.path, path)) continue;
        if (base == null || f.path.length > base.length) {
          root = favoritesRoot;
          base = f.path;
          baseId = nodeId(favoritesRoot, f);
        }
      }
    }
    if (root == null || base == null) return false;
    final r = root;
    final b = base;
    clearSearch();
    if (!state.expanded.contains(r.id)) await expand(BrowserRow(id: r.id, kind: RowKind.root, depth: 0, root: r));
    if (baseId != null && !state.expanded.contains(baseId)) {
      final folder = BrowserEntry(EntryKind.folder, b, p.basename(b));
      await expand(BrowserRow(id: baseId, kind: RowKind.entry, depth: 1, root: r, entry: folder));
    }
    // Folders between the base and the target, outermost first.
    final chain = <String>[];
    for (var d = p.dirname(path); !samePath(d, b) && isWithin(b, d); d = p.dirname(d)) {
      chain.insert(0, d);
      if (p.dirname(d) == d) break;
    }
    for (final d in chain) {
      final folder = BrowserEntry(EntryKind.folder, d, p.basename(d));
      final id = nodeId(r, folder);
      if (!state.expanded.contains(id)) {
        await expand(BrowserRow(id: id, kind: RowKind.entry, depth: 1, root: r, entry: folder));
      }
    }
    if (!ref.mounted) return false;
    final target = samePath(path, b) ? (baseId ?? r.id) : '${r.id}|${pathKey(path)}';
    state = state.copyWith(selected: target, reveal: state.reveal + 1);
    return true;
  }
}

/// The search field, for the key that goes there.
final browserSearchFocusProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'browser search');
  ref.onDispose(node.dispose);
  return node;
});

final browserViewProvider = NotifierProvider<BrowserViewNotifier, BrowserView>(BrowserViewNotifier.new);

/// The sound in the preview strip: the last one auditioned or selected.
@immutable
class PreviewState {
  const PreviewState({this.entry, this.info, this.loading = false, this.error, this.playing});

  final BrowserEntry? entry;

  /// The sound last sent to the engine (it may have ended since).
  final BrowserEntry? playing;

  /// Its facts, once the engine has it.
  final SampleInfo? info;

  /// Decoding before it plays.
  final bool loading;
  final String? error;
}

class PreviewNotifier extends Notifier<PreviewState> {
  int _gen = 0;

  @override
  PreviewState build() => const PreviewState();

  EngineApi get _engine => ref.read(engineApiProvider);

  /// Plays [e] from its start (a newer call wins over one still decoding).
  Future<void> play(BrowserEntry e) async {
    final id = e.sampleId;
    if (id == null) return;
    final gen = ++_gen;
    final known = state.entry == e ? state.info : _engine.sampleInfo(id);
    state = PreviewState(entry: e, info: known, loading: true, playing: e);
    _engine.previewSetGain(previewGain(ref.read(browserPrefsProvider).volume));
    try {
      final info = await _engine.previewSample(e.path);
      if (!ref.mounted || gen != _gen) return;
      state = PreviewState(entry: e, info: info, playing: e);
    } on Object catch (err) {
      if (!ref.mounted || gen != _gen) return;
      state = PreviewState(entry: e, info: known, error: err is EngineException ? err.message : '$err');
    }
  }

  void stop() {
    _gen++;
    _engine.previewStop();
    state = PreviewState(entry: state.entry, info: state.info, error: state.error);
  }

  /// Something else (a narration take) plays through the preview voice.
  void release() {
    _gen++;
    if (state.playing != null || state.loading) {
      state = PreviewState(entry: state.entry, info: state.info, error: state.error);
    }
  }

  /// Shows [e] in the strip without playing it.
  void show(BrowserEntry? e) {
    if (e == state.entry) return;
    _gen++;
    // A sound still decoding would start after the selection moved on.
    if (state.loading) _engine.previewStop();
    final id = e?.sampleId;
    final info = id == null ? null : _engine.sampleInfo(id);
    state = PreviewState(entry: e, info: info, playing: state.loading ? null : state.playing);
  }
}

final previewProvider = NotifierProvider<PreviewNotifier, PreviewState>(PreviewNotifier.new);

/// Where the preview is, 0–1; negative when nothing previews.
final previewPositionProvider = Provider<double>((ref) => ref.watch(telemetryProvider).value?.previewPosition ?? -1);
