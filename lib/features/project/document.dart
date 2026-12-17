import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_dirs.dart';
import '../../core/settings/app_settings.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/project_file.dart';
import '../about/about_dialog.dart' show packageInfoProvider;
import '../plugins/plugin_state.dart';
import '../transport/transport_state.dart';

typedef ProjectSaver = Future<SavedProject> Function(String path, Project project, SongSettings song, {String app});
typedef ProjectOpener = Future<OpenedProject> Function(String path, {required String mediaDir});

/// Writes and reads `.mm6` files; providers so tests can substitute them.
final projectSaverProvider = Provider<ProjectSaver>((ref) => saveProjectFile);
final projectOpenerProvider = Provider<ProjectOpener>((ref) => openProjectFile);

enum DocumentTask { opening, saving }

/// The open project as a document: its file, whether it has unsaved
/// changes, and what is being done with it.
@immutable
class DocumentState {
  const DocumentState({this.path, this.title, this.dirty = false, this.task});

  /// The `.mm6` file, null until the project is saved.
  final String? path;

  /// What to call a project without a file: the name of the song it was
  /// made from.
  final String? title;

  /// Changed since it was opened or last saved.
  final bool dirty;
  final DocumentTask? task;

  bool get busy => task != null;

  /// The file name without its extension, or the [title]; null when
  /// untitled.
  String? get name => path == null ? title : p.basenameWithoutExtension(path!);

  @override
  bool operator ==(Object other) =>
      other is DocumentState &&
      other.path == path &&
      other.title == title &&
      other.dirty == dirty &&
      other.task == task;

  @override
  int get hashCode => Object.hash(path, title, dirty, task);
}

final documentProvider = NotifierProvider<DocumentNotifier, DocumentState>(DocumentNotifier.new);

/// Opening, saving and starting projects. Unsaved changes are told apart
/// from the saved state by the undo history (its newest step), so undoing
/// back to the saved state makes the document clean again; tempo and time
/// signature count too, and so does what is turned in plugins, which is not
/// part of the history.
class DocumentNotifier extends Notifier<DocumentState> {
  /// History step of the saved state; null when the open project was never
  /// saved as it is (recovered work).
  int? _savedTop = 0;
  int _savedGeneration = 0;
  SongSettings _savedSong = const SongSettings();
  int _savedPlugins = 0;

  @override
  DocumentState build() {
    ref.listen(projectProvider, (_, _) => _refresh());
    ref.listen(transportProvider.select((t) => (t.tempo, t.beatsPerBar, t.beatUnit)), (_, _) => _refresh());
    ref.listen(pluginEditsProvider, (_, _) => _refresh());
    final pn = ref.read(projectProvider.notifier);
    _savedTop = pn.history.topId;
    _savedGeneration = pn.generation;
    _savedSong = ref.read(transportProvider.notifier).song;
    _savedPlugins = _plugins;
    return const DocumentState();
  }

  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  int get _plugins => ref.read(pluginEditsProvider);
  SongSettings get _song => ref.read(transportProvider.notifier).song;
  String get _app => ref.read(packageInfoProvider).value?.version ?? '';

  bool _isDirty() =>
      _savedTop != _pn.history.topId ||
      _savedGeneration != _pn.generation ||
      _savedPlugins != _plugins ||
      !_song.sameMusic(_savedSong);

  void _refresh() {
    final dirty = _isDirty();
    if (dirty != state.dirty) {
      state = DocumentState(path: state.path, title: state.title, dirty: dirty, task: state.task);
    }
  }

  void _begin(DocumentTask task) {
    if (state.busy) throw StateError('The document is busy (${state.task!.name}).');
    state = DocumentState(path: state.path, title: state.title, dirty: state.dirty, task: task);
  }

  void _end() {
    if (state.busy) state = DocumentState(path: state.path, title: state.title, dirty: _isDirty());
  }

  /// Replaces the open project (new, opened, recovered). [unsaved]: the
  /// project differs from every file (recovered work), so it is dirty.
  void load(Project project, SongSettings song, {String? path, String? title, bool unsaved = false}) {
    final tn = ref.read(transportProvider.notifier);
    tn.stop();
    _pn.replace(project);
    tn.applySong(song);
    _savedTop = unsaved ? null : _pn.history.topId;
    _savedGeneration = _pn.generation;
    _savedSong = song;
    _savedPlugins = _plugins;
    state = DocumentState(path: path, title: title, dirty: _isDirty());
  }

  /// Opens a `.mm6` file. Throws [ProjectFileException].
  Future<OpenedProject> open(String path) async {
    _begin(DocumentTask.opening);
    try {
      final opened = await ref.read(projectOpenerProvider)(path, mediaDir: ref.read(appDirsProvider).media);
      load(opened.project, opened.song, path: path);
      ref.read(recentProjectsProvider.notifier).add(path);
      return opened;
    } finally {
      _end();
    }
  }

  /// Starts a project without a file from what [read] makes of another
  /// program's.
  Future<void> import(String title, Future<({Project project, SongSettings song})> Function() read) async {
    _begin(DocumentTask.opening);
    try {
      final made = await read();
      load(made.project, made.song, title: title, unsaved: true);
    } finally {
      _end();
    }
  }

  /// Starts an untitled project from a template file.
  Future<OpenedProject> openTemplate(String path) async {
    _begin(DocumentTask.opening);
    try {
      final opened = await ref.read(projectOpenerProvider)(path, mediaDir: ref.read(appDirsProvider).media);
      load(opened.project, opened.song);
      return opened;
    } finally {
      _end();
    }
  }

  /// Saves the project to [path], which becomes the document's file.
  /// Throws [ProjectFileException]; edits made while it saves stay unsaved.
  Future<SavedProject> saveTo(String path) async {
    _begin(DocumentTask.saving);
    final project = ref.read(projectProvider);
    final top = _pn.history.topId;
    final generation = _pn.generation;
    final song = _song;
    final plugins = _plugins;
    // The next edit starts a new step, so undo can come back to this state.
    _pn.seal();
    try {
      final saved = await _write(path, project, song);
      _savedTop = top;
      _savedGeneration = generation;
      _savedSong = song;
      _savedPlugins = plugins;
      state = DocumentState(path: path, dirty: _isDirty());
      ref.read(recentProjectsProvider.notifier).add(path);
      return saved;
    } finally {
      _end();
    }
  }

  /// Writes [project] with the settings its plugins have now.
  Future<SavedProject> _write(String path, Project project, SongSettings song) async {
    final now = await withPluginSettings(ref, project);
    final saved = await ref.read(projectSaverProvider)(path, now.project, song, app: _app);
    if (now.silent.isEmpty) return saved;
    return SavedProject(embedded: saved.embedded, missing: saved.missing, silentPlugins: now.silent);
  }

  /// Saves a copy (a template) without changing the document.
  Future<SavedProject> saveCopy(String path) async {
    _begin(DocumentTask.saving);
    try {
      return await _write(path, ref.read(projectProvider), _song);
    } finally {
      _end();
    }
  }
}

/// Recently opened or saved projects, newest first.
final recentProjectsProvider = NotifierProvider<RecentProjects, List<String>>(RecentProjects.new);

class RecentProjects extends Notifier<List<String>> {
  static const key = 'project.recent';
  static const limit = 10;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  List<String> build() => List.unmodifiable(ref.read(sharedPreferencesProvider).getStringList(key) ?? const <String>[]);

  void add(String path) => _set([path, ...state.where((x) => !p.equals(x, path))]);

  void remove(String path) => _set(state.where((x) => !p.equals(x, path)));

  void clear() => _set(const []);

  void _set(Iterable<String> list) {
    state = List.unmodifiable(list.take(limit));
    _prefs.setStringList(key, state);
  }
}
