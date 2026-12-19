import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_dirs.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/engine_api.dart';
import '../../model/plugin.dart';

/// A plugin that was found on this computer.
@immutable
class InstalledPlugin {
  const InstalledPlugin({
    required this.ref,
    required this.name,
    this.vendor = '',
    this.version = '',
    this.instrument = false,
    this.effect = false,
  });

  final PluginRef ref;
  final String name;
  final String vendor;
  final String version;
  final bool instrument;
  final bool effect;

  PluginUse toUse() => PluginUse(ref: ref, name: name, vendor: vendor);

  Map<String, Object?> toJson() => {
    'id': ref.id,
    'name': name,
    if (vendor.isNotEmpty) 'vendor': vendor,
    if (version.isNotEmpty) 'version': version,
    if (instrument) 'instrument': true,
    if (effect) 'effect': true,
  };

  static InstalledPlugin? fromJson(Object? j, {required String format, required String path}) {
    if (j is! Map || j['id'] is! String) return null;
    String text(String key) => j[key] is String ? j[key] as String : '';
    final id = j['id'] as String;
    return InstalledPlugin(
      ref: PluginRef(format: format, path: path, id: id),
      name: text('name').isEmpty ? id : text('name'),
      vendor: text('vendor'),
      version: text('version'),
      instrument: j['instrument'] == true,
      effect: j['effect'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is InstalledPlugin &&
      ref == other.ref &&
      name == other.name &&
      vendor == other.vendor &&
      version == other.version &&
      instrument == other.instrument &&
      effect == other.effect;

  @override
  int get hashCode => Object.hash(ref, name, vendor, version, instrument, effect);
}

/// A plugin file as it was when it was looked at, and what was in it: it is
/// not opened again until it changes.
@immutable
class ScannedFile {
  const ScannedFile({
    required this.format,
    required this.path,
    required this.size,
    required this.modified,
    this.plugins = const [],
    this.error,
  });

  final String format;
  final String path;
  final int size;
  final int modified;
  final List<InstalledPlugin> plugins;

  /// Why it could not be read.
  final String? error;

  bool same(PluginFileDto f) =>
      f.format == format && f.path == path && f.size.toInt() == size && f.modified.toInt() == modified;

  Map<String, Object?> toJson() => {
    'format': format,
    'path': path,
    'size': size,
    'modified': modified,
    'error': ?error,
    'plugins': [for (final x in plugins) x.toJson()],
  };

  static ScannedFile? fromJson(Object? j) {
    if (j is! Map) return null;
    final format = j['format'], path = j['path'], size = j['size'], modified = j['modified'];
    if (format is! String || path is! String || size is! int || modified is! int) return null;
    return ScannedFile(
      format: format,
      path: path,
      size: size,
      modified: modified,
      error: j['error'] is String ? j['error'] as String : null,
      plugins: List.unmodifiable([
        for (final x in j['plugins'] is List ? j['plugins'] as List : const [])
          ?InstalledPlugin.fromJson(x, format: format, path: path),
      ]),
    );
  }
}

/// How far a scan is.
typedef ScanProgress = ({int done, int total, String file});

@immutable
class PluginLibraryState {
  const PluginLibraryState({
    this.supported = false,
    this.systemFolders = const [],
    this.folders = const [],
    this.files = const [],
    this.blocked = const [],
    this.scanned = false,
    this.progress,
  });

  /// Plugins can be used on this system.
  final bool supported;

  /// Where plugins are installed, and where else the user keeps some.
  final List<String> systemFolders;
  final List<String> folders;
  final List<ScannedFile> files;

  /// Plugins that took the app down: they are not started.
  final List<InstalledPlugin> blocked;

  /// Plugins have been looked for at some time.
  final bool scanned;

  /// null = no scan runs.
  final ScanProgress? progress;

  bool get scanning => progress != null;

  bool isBlocked(PluginRef ref) => blocked.any((x) => x.ref == ref);

  /// Every plugin that can be used, by name.
  List<InstalledPlugin> get plugins =>
      [
        for (final f in files)
          for (final x in f.plugins)
            if (!isBlocked(x.ref)) x,
      ]..sort((a, b) {
        final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return c != 0 ? c : a.vendor.toLowerCase().compareTo(b.vendor.toLowerCase());
      });

  /// Files that could not be read.
  List<ScannedFile> get failed => [
    for (final f in files)
      if (f.error != null) f,
  ];

  PluginLibraryState copyWith({
    List<String>? folders,
    List<ScannedFile>? files,
    List<InstalledPlugin>? blocked,
    bool? scanned,
    ScanProgress? progress,
    bool idle = false,
  }) => PluginLibraryState(
    supported: supported,
    systemFolders: systemFolders,
    folders: folders ?? this.folders,
    files: files ?? this.files,
    blocked: blocked ?? this.blocked,
    scanned: scanned ?? this.scanned,
    progress: idle ? null : progress ?? this.progress,
  );
}

final pluginLibraryProvider = NotifierProvider<PluginLibrary, PluginLibraryState>(PluginLibrary.new);

/// The plugins of this computer. They are only looked for when the user
/// asks; what was found is remembered.
class PluginLibrary extends Notifier<PluginLibraryState> {
  static const foldersKey = 'plugins.folders';
  static const filesKey = 'plugins.files';
  static const blockedKey = 'plugins.blocked';

  bool _cancelled = false;

  /// A plugin that was being started when the app went down last time, to
  /// be told to the user once.
  InstalledPlugin? newlyBlocked;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  EngineApi get _engine => ref.read(engineApiProvider);

  @override
  PluginLibraryState build() {
    final engine = ref.watch(engineApiProvider);
    if (!engine.pluginsSupported) return const PluginLibraryState();
    final prefs = ref.read(sharedPreferencesProvider);
    final stored = prefs.getString(filesKey);
    final files = [for (final j in _list(stored)) ?ScannedFile.fromJson(j)];
    final blocked = [
      for (final j in _list(prefs.getString(blockedKey)))
        if (j case {'format': final String format, 'path': final String path})
          ?InstalledPlugin.fromJson(j, format: format, path: path),
    ];
    newlyBlocked = null;
    if (engine.configurePlugins(p.join(ref.read(appDirsProvider).support, 'Plugins')) case final guard?) {
      final culprit = PluginRef.of(guard);
      if (!blocked.any((x) => x.ref == culprit)) {
        final known = [for (final f in files) ...f.plugins].where((x) => x.ref == culprit).firstOrNull;
        blocked.add(newlyBlocked = known ?? InstalledPlugin(ref: culprit, name: culprit.id));
        _saveBlocked(blocked);
      }
    }
    final s = PluginLibraryState(
      supported: true,
      systemFolders: engine.pluginFolders(),
      folders: List.unmodifiable(prefs.getStringList(foldersKey) ?? const <String>[]),
      files: List.unmodifiable(files),
      blocked: List.unmodifiable(blocked),
      scanned: stored != null,
    );
    _tell(s);
    return s;
  }

  static List<Object?> _list(String? json) {
    if (json == null) return const [];
    try {
      return switch (jsonDecode(json)) {
        final List<Object?> x => x,
        _ => const [],
      };
    } on FormatException {
      return const [];
    }
  }

  /// The engine does not start the blocked ones, and finds the others where
  /// they are.
  void _tell(PluginLibraryState s) =>
      _engine.setKnownPlugins([for (final x in s.blocked) x.ref.toDto()], [for (final x in s.plugins) x.ref.toDto()]);

  void _saveBlocked(List<InstalledPlugin> list) => _prefs.setString(
    blockedKey,
    jsonEncode([
      for (final x in list) {...x.ref.toJson(), ...x.toJson()},
    ]),
  );

  void addFolder(String path) {
    if (state.folders.any((f) => p.equals(f, path)) || state.systemFolders.any((f) => p.equals(f, path))) return;
    _setFolders([...state.folders, path]);
  }

  void removeFolder(String path) => _setFolders(state.folders.where((f) => f != path));

  void _setFolders(Iterable<String> folders) {
    state = state.copyWith(folders: List.unmodifiable(folders));
    _prefs.setStringList(foldersKey, state.folders);
  }

  /// Lets a blocked plugin be started again.
  void unblock(PluginRef ref) {
    state = state.copyWith(blocked: List.unmodifiable(state.blocked.where((x) => x.ref != ref)));
    _saveBlocked(state.blocked);
    _tell(state);
  }

  /// Looks for plugins. Files that were looked at before and have not
  /// changed are not opened again, unless [all] or they could not be read.
  /// Returns how many plugins there are; null when it was stopped.
  Future<int?> scan({bool all = false}) async {
    if (!state.supported || state.scanning) return null;
    _cancelled = false;
    state = state.copyWith(progress: (done: 0, total: 0, file: ''));
    final before = {for (final f in state.files) f.path: f};
    final found = <ScannedFile>[];
    try {
      final files = await _engine.findPlugins([...state.systemFolders, ...state.folders]);
      for (final (i, f) in files.indexed) {
        if (!ref.mounted || _cancelled) break;
        final known = before.remove(f.path);
        if (known != null && known.same(f) && known.error == null && !all) {
          found.add(known);
          continue;
        }
        state = state.copyWith(progress: (done: i, total: files.length, file: p.basename(f.path)));
        found.add(await _look(f));
      }
      if (!ref.mounted) return null;
      state = state.copyWith(
        // Stopped: what was not looked at stays as it was.
        files: List.unmodifiable([...found, if (_cancelled) ...before.values]),
        scanned: true,
      );
      unawaited(_prefs.setString(filesKey, jsonEncode([for (final f in state.files) f.toJson()])));
      _tell(state);
      return _cancelled ? null : state.plugins.length;
    } finally {
      if (ref.mounted) state = state.copyWith(idle: true);
    }
  }

  void stopScan() => _cancelled = true;

  Future<ScannedFile> _look(PluginFileDto f) async {
    List<InstalledPlugin> plugins = const [];
    String? error;
    try {
      plugins = [
        for (final x in await _engine.scanPlugin(f.path))
          InstalledPlugin(
            ref: PluginRef(format: f.format, path: f.path, id: x.id),
            name: x.name.isEmpty ? x.id : x.name,
            vendor: x.vendor,
            version: x.version,
            instrument: x.instrument,
            effect: x.effect,
          ),
      ];
    } on EngineException catch (e) {
      error = e.message;
    }
    return ScannedFile(
      format: f.format,
      path: f.path,
      size: f.size.toInt(),
      modified: f.modified.toInt(),
      plugins: List.unmodifiable(plugins),
      error: error,
    );
  }
}
