import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/background.dart';
import '../core/fs.dart';
import '../core/os.dart';
import '../engine/engine_api.dart';

/// Where this app puts plugins: folders of the user, so no administrator is
/// needed. CLAP and VST3 are the ones their makers define; the engine looks
/// in all three.
@immutable
class PluginTargets {
  const PluginTargets(this.root);

  final String root;

  String of(String format) => p.join(root, switch (format) {
    'clap' => 'CLAP',
    'vst3' => 'VST3',
    _ => 'VST2',
  });

  static PluginTargets fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Os.environment;
    final home = env['USERPROFILE'] ?? env['HOME'] ?? fs.systemTempDirectory.path;
    final local = env['LOCALAPPDATA'];
    return PluginTargets(
      p.join(local == null || local.isEmpty ? p.join(home, 'AppData', 'Local') : local, 'Programs', 'Common'),
    );
  }
}

/// Overridden in tests with a temporary folder.
final pluginTargetsProvider = Provider<PluginTargets>((ref) => PluginTargets.fromEnvironment());

/// Why a file was not installed.
enum InstallProblem {
  /// There is no plugin in it.
  nothing,

  /// It is not a ZIP file, or a damaged one.
  archive,

  /// The plugin did not say what it is; see [InstallFailure.detail].
  plugin,

  /// It could not be copied (in use, disk full); see [InstallFailure.detail].
  write,
}

@immutable
class InstallFailure {
  const InstallFailure(this.file, this.problem, [this.detail = '']);

  /// Name of the file.
  final String file;
  final InstallProblem problem;
  final String detail;

  @override
  String toString() => '$file: ${problem.name} $detail';
}

@immutable
class InstallResult {
  const InstallResult(this.installed, this.failures);

  /// Names of the plugins.
  final List<String> installed;
  final List<InstallFailure> failures;
}

/// Puts plugin files where they are found. Every file is examined in a
/// process of its own first; what does not answer is not copied.
class PluginInstaller {
  const PluginInstaller(this._engine, this._targets);

  final EngineApi _engine;
  final PluginTargets _targets;

  /// Installs `.clap`, `.vst3` (a file or a folder) and `.dll` files, and
  /// what is in `.zip` files and folders.
  Future<InstallResult> install(List<String> paths) async {
    final installed = <String>[];
    final failures = <InstallFailure>[];
    for (final path in paths) {
      Directory? unpacked;
      try {
        final isZip = p.extension(path).toLowerCase() == '.zip';
        if (isZip) {
          unpacked = await fs.systemTempDirectory.createTemp('mm6_install_');
          if (!await _unpackInBackground(path, unpacked.path)) {
            failures.add(InstallFailure(p.basename(path), InstallProblem.archive));
            continue;
          }
        }
        final from = unpacked?.path ?? bundleOf(path);
        final pack = isZip || (p.equals(from, path) && await fs.directory(from).exists());
        await _take(path, from, pack ? p.basenameWithoutExtension(path) : null, installed, failures);
      } on FileSystemException catch (e) {
        failures.add(InstallFailure(p.basename(path), InstallProblem.write, _why(e)));
      } finally {
        await unpacked?.delete(recursive: true).catchError((Object _) => unpacked!);
      }
    }
    return InstallResult(installed, failures);
  }

  /// Copies the plugins in [from]. [pack] is the name of the ZIP file or
  /// folder they came in, if any.
  Future<void> _take(
    String path,
    String from,
    String? pack,
    List<String> installed,
    List<InstallFailure> failures,
  ) async {
    final files = await _engine.findPlugins([from]);
    final bad = <String, String>{};
    final good = <PluginFileDto, List<String>>{};
    for (final f in files) {
      try {
        good[f] = [for (final x in await _engine.scanPlugin(f.path)) x.name.isEmpty ? x.id : x.name];
      } on EngineException catch (e) {
        bad[f.path] = e.message;
      }
    }
    if (files.isEmpty) failures.add(InstallFailure(p.basename(path), InstallProblem.nothing));
    // A 32-bit twin of a plugin that works is not worth a word.
    if (good.isEmpty) {
      for (final x in bad.entries) {
        failures.add(InstallFailure(p.basename(x.key), InstallProblem.plugin, x.value));
      }
    }
    final copied = <String>{};
    for (final MapEntry(key: f, value: names) in good.entries) {
      final folder = _targets.of(f.format);
      try {
        // Old plugins often keep their sounds next to their program.
        if (f.format == 'vst2' && pack != null) {
          final around = p.dirname(f.path);
          final rest = p.equals(around, from) ? '' : p.relative(around, from: from);
          final target = p.join(folder, pack, rest);
          if (copied.add(p.canonicalize(around))) await _place(around, target, without: bad.keys.toSet());
        } else {
          await _place(f.path, p.join(folder, p.basename(f.path)));
        }
        installed.addAll(names);
      } on FileSystemException catch (e) {
        failures.add(InstallFailure(p.basename(f.path), InstallProblem.write, _why(e)));
      }
    }
  }

  static String _why(FileSystemException e) => e.osError?.message ?? e.message;

  /// Copies a file or folder to [target], replacing what is there. The old
  /// one stays when it is in use.
  static Future<void> _place(String from, String target, {Set<String> without = const {}}) async {
    if (p.equals(from, target)) return;
    await fs.directory(p.dirname(target)).create(recursive: true);
    final isFolder = await fs.directory(from).exists();
    final next = '$target.new';
    await _remove(next);
    try {
      if (isFolder) {
        await fs.directory(next).create();
        await for (final e in fs.directory(from).list(recursive: true, followLinks: false)) {
          if (e is! File || without.contains(e.path)) continue;
          final to = p.join(next, p.relative(e.path, from: from));
          await fs.directory(p.dirname(to)).create(recursive: true);
          await e.copy(to);
        }
      } else {
        await fs.file(from).copy(next);
      }
      await _remove(target);
      isFolder ? await fs.directory(next).rename(target) : await fs.file(next).rename(target);
    } on FileSystemException {
      try {
        await _remove(next);
      } on FileSystemException {
        // The first error is the one to tell.
      }
      rethrow;
    }
  }

  static Future<void> _remove(String path) async {
    switch (await fs.type(path, followLinks: false)) {
      case FileSystemEntityType.directory:
        // Taken aside first: a folder that is in use cannot be moved, and
        // is left whole.
        final old = fs.directory('$path.old');
        if (await old.exists()) await old.delete(recursive: true);
        await (await fs.directory(path).rename(old.path)).delete(recursive: true);
      case FileSystemEntityType.notFound:
        break;
      default:
        await fs.file(path).delete();
    }
  }
}

/// The VST3 folder that [path] is the program of, else [path] itself: file
/// dialogs only let one choose the file inside.
String bundleOf(String path) {
  for (var dir = p.dirname(path); dir != p.dirname(dir); dir = p.dirname(dir)) {
    if (p.extension(dir).toLowerCase() == '.vst3') return dir;
  }
  return path;
}

Future<bool> _unpackInBackground(String zip, String folder) => inBackground(() => unpackZip(zip, folder));

/// Unpacks [zip] into [folder]; false when it is not a whole ZIP file.
/// Entries that point outside are left out.
bool unpackZip(String zip, String folder) {
  final input = InputFileStream(zip);
  try {
    final archive = ZipDecoder().decodeStream(input);
    if (archive.isEmpty) return false;
    for (final f in archive) {
      if (!f.isFile || f.isSymbolicLink) continue;
      final name = f.name.replaceAll(r'\', '/');
      final to = p.normalize(p.join(folder, name));
      if (name.contains(':') || !p.isWithin(folder, to)) continue;
      fs.directory(p.dirname(to)).createSync(recursive: true);
      final out = OutputFileStream(to);
      try {
        f.writeContent(out);
      } finally {
        out.closeSync();
      }
    }
    return true;
  } on FileSystemException {
    rethrow;
  } on Object {
    // The decoder throws errors of many kinds.
    return false;
  } finally {
    input.closeSync();
  }
}
