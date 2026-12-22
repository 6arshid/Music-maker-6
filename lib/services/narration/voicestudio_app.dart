import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import '../../core/os.dart';
import 'http_body.dart';
import 'narration_provider.dart' show NarrationCancel;

/// Finding, starting and installing the VoiceStudio app. It is a separate
/// program with its own installer: this app never installs it silently and
/// never bundles it — it finds an installation, starts it, or (after the
/// user agrees) hands over to the official installer.

/// How a found installation is started.
enum VoiceStudioSource {
  /// A file the user picked.
  manual,

  /// The uninstall entry of its installer (Windows registry).
  registry,

  /// A usual install folder.
  path,

  /// The Start menu (also Microsoft Store installs).
  startMenu,
}

@immutable
class VoiceStudioInstall {
  const VoiceStudioInstall({this.executable = '', this.appId = '', this.version = '', required this.source});

  /// The program file, '' when only a Start menu id is known.
  final String executable;

  /// Windows Start menu app id (`shell:AppsFolder\<id>`).
  final String appId;
  final String version;
  final VoiceStudioSource source;

  /// What to show as its location.
  String get location => executable.isNotEmpty ? executable : appId;

  @override
  bool operator ==(Object other) =>
      other is VoiceStudioInstall &&
      executable == other.executable &&
      appId == other.appId &&
      version == other.version &&
      source == other.source;

  @override
  int get hashCode => Object.hash(executable, appId, version, source);

  @override
  String toString() => 'VoiceStudioInstall(${source.name}: $location $version)';
}

typedef ProcessRunner = Future<ProcessResult> Function(String executable, List<String> arguments);
typedef ProcessStarter = Future<void> Function(String executable, List<String> arguments, {String? workingDirectory});

Future<ProcessResult> _run(String exe, List<String> args) => Process.run(exe, args);

Future<void> _start(String exe, List<String> args, {String? workingDirectory}) async {
  await Process.start(exe, args, workingDirectory: workingDirectory, mode: ProcessStartMode.detached);
}

/// Official places to get VoiceStudio.
abstract final class VoiceStudioLinks {
  static const repo = 'https://github.com/debpalash/voicestudio';
  static const releases = 'https://github.com/debpalash/VoiceStudio/releases/latest';
  static const latestReleaseApi = 'https://api.github.com/repos/debpalash/VoiceStudio/releases/latest';
  static const windowsScript = 'irm https://voicestudio.sh/install.ps1 | iex';
  static const store = 'ms-windows-store://pdp/?productid=9PDMFM4FG106';
  static const storeWeb = 'https://apps.microsoft.com/detail/9PDMFM4FG106';
  static const macCommands = [
    'brew tap debpalash/tap',
    'brew trust --cask debpalash/tap/voicestudio',
    'brew install --cask debpalash/tap/voicestudio',
  ];
  static const linuxScript = 'curl -fsSL https://voicestudio.sh/install | sh';
  static const license = 'https://www.gnu.org/licenses/agpl-3.0.html';
}

/// Finds and starts VoiceStudio on this computer. Process calls and file
/// checks can be replaced in tests.
class VoiceStudioHost {
  VoiceStudioHost({
    ProcessRunner? run,
    ProcessStarter? start,
    bool Function(String path)? exists,
    Map<String, String>? environment,
    String? os,
  }) : _runner = run ?? _run,
       _starter = start ?? _start,
       _exists = exists ?? ((path) => fs.file(path).existsSync()),
       _env = environment ?? Os.environment,
       os = os ?? Os.name;

  final ProcessRunner _runner;
  final ProcessStarter _starter;
  final bool Function(String) _exists;
  final Map<String, String> _env;
  final String os;

  bool get isWindows => os == 'windows';
  bool get isMacOS => os == 'macos';
  bool get isLinux => os == 'linux';

  /// Where it can run from here (mobile talks to one on another computer).
  bool get canRunLocally => isWindows || isMacOS || isLinux;

  static const _uninstallRoots = [
    r'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall',
    r'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall',
    r'HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
  ];

  /// The installation, looked for in this order: the file the user picked
  /// ([manualPath]), the installer's uninstall entries, the usual folders,
  /// and (Windows) the Start menu. Null when none is found.
  Future<VoiceStudioInstall?> locate({String manualPath = ''}) async {
    if (manualPath.isNotEmpty && _exists(manualPath)) {
      return VoiceStudioInstall(executable: manualPath, source: VoiceStudioSource.manual);
    }
    if (isWindows) {
      return await _fromRegistry() ?? _fromPaths() ?? await _fromStartMenu();
    }
    return _fromPaths();
  }

  Future<VoiceStudioInstall?> _fromRegistry() async {
    for (final root in _uninstallRoots) {
      final ProcessResult found;
      try {
        found = await _runner('reg', ['query', root, '/s', '/f', 'VoiceStudio', '/d']);
      } on Object {
        return null;
      }
      if (found.exitCode != 0) continue;
      for (final e in parseRegOutput('${found.stdout}').entries) {
        final name = e.value['DisplayName'] ?? '';
        if (!name.toLowerCase().startsWith('voicestudio')) continue;
        var values = e.value;
        try {
          final all = await _runner('reg', ['query', e.key]);
          if (all.exitCode == 0) values = parseRegOutput('${all.stdout}')[e.key] ?? values;
        } on Object {
          // The values the search printed are enough to try.
        }
        final exe = executableFromUninstall(values, exists: _exists);
        if (exe == null) continue;
        final version = values['DisplayVersion'] ?? RegExp(r'(\d+(?:\.\d+)+)').firstMatch(name)?.group(1) ?? '';
        return VoiceStudioInstall(executable: exe, version: version, source: VoiceStudioSource.registry);
      }
    }
    return null;
  }

  /// Usual install folders of the official installers.
  List<String> get candidatePaths {
    String? env(String k) => (_env[k]?.isNotEmpty ?? false) ? _env[k] : null;
    final home = env('USERPROFILE') ?? env('HOME') ?? '';
    if (isWindows) {
      return [
        if (env('LOCALAPPDATA') case final l?) p.windows.join(l, 'Programs', 'VoiceStudio', 'VoiceStudio.exe'),
        if (env('ProgramFiles') case final pf?) p.windows.join(pf, 'VoiceStudio', 'VoiceStudio.exe'),
        if (env('ProgramFiles(x86)') case final pf?) p.windows.join(pf, 'VoiceStudio', 'VoiceStudio.exe'),
      ];
    }
    if (isMacOS) {
      return [
        '/Applications/VoiceStudio.app',
        if (home.isNotEmpty) p.posix.join(home, 'Applications', 'VoiceStudio.app'),
      ];
    }
    return [
      '/usr/bin/voicestudio',
      '/usr/local/bin/voicestudio',
      '/opt/VoiceStudio/voicestudio',
      if (home.isNotEmpty) p.posix.join(home, '.local', 'bin', 'voicestudio'),
    ];
  }

  VoiceStudioInstall? _fromPaths() {
    for (final c in candidatePaths) {
      if (_exists(c)) return VoiceStudioInstall(executable: c, source: VoiceStudioSource.path);
    }
    return null;
  }

  /// The Start menu entry (also what a Microsoft Store install leaves).
  Future<VoiceStudioInstall?> _fromStartMenu() async {
    try {
      final r = await _runner('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r"Get-StartApps | Where-Object { $_.Name -like 'VoiceStudio*' } | Select-Object -First 1 -ExpandProperty AppID",
      ]);
      final id = '${r.stdout}'.trim();
      if (r.exitCode != 0 || id.isEmpty || id.contains('\n')) return null;
      return VoiceStudioInstall(appId: id, source: VoiceStudioSource.startMenu);
    } on Object {
      return null;
    }
  }

  /// Starts it (detached: it keeps running after this app closes).
  Future<void> launch(VoiceStudioInstall install) async {
    if (install.executable.isEmpty) {
      if (install.appId.isEmpty) throw ArgumentError('nothing to start');
      await _starter('explorer.exe', ['shell:AppsFolder\\${install.appId}']);
      return;
    }
    final exe = install.executable;
    if (isMacOS && exe.endsWith('.app')) {
      await _starter('open', [exe]);
      return;
    }
    await _starter(exe, const [], workingDirectory: p.dirname(exe));
  }

  /// Runs the official Windows install script in a PowerShell window the
  /// user sees, with this app's own rights (the caller checks
  /// [isElevated] first: the script is meant to run without administrator
  /// rights). The window stays open so its questions and messages can be
  /// read.
  Future<void> runWindowsInstallScript() => _starter('cmd.exe', windowsScriptArguments(VoiceStudioLinks.windowsScript));

  /// Whether this app runs with administrator rights: a high or system
  /// integrity level among the groups of its token.
  Future<bool> isElevated() async {
    if (!isWindows) return false;
    try {
      final r = await _runner('whoami', ['/groups', '/fo', 'csv', '/nh']);
      return r.exitCode == 0 && RegExp(r'S-1-16-(?:12288|16384)\b').hasMatch('${r.stdout}');
    } on Object {
      return false;
    }
  }

  /// Opens a downloaded installer, which shows its own wizard.
  Future<void> openInstaller(String path) => _starter(path, const [], workingDirectory: p.dirname(path));

  /// Where downloaded installers go: the user's Downloads folder.
  String get downloadsDir {
    final home = _env['USERPROFILE'] ?? _env['HOME'] ?? fs.systemTempDirectory.path;
    final downloads = p.join(home, 'Downloads');
    return fs.directory(downloads).existsSync() ? downloads : fs.systemTempDirectory.path;
  }

  /// `x64` or `arm64`.
  String get windowsArch => Os.isArm64 ? 'arm64' : 'x64';
}

/// `cmd` arguments that open a PowerShell window running [script].
@visibleForTesting
List<String> windowsScriptArguments(String script) => [
  '/c',
  'start',
  'powershell.exe',
  '-NoExit',
  '-NoProfile',
  '-Command',
  script,
];

/// Values per key in `reg query` output.
@visibleForTesting
Map<String, Map<String, String>> parseRegOutput(String out) {
  final result = <String, Map<String, String>>{};
  Map<String, String>? current;
  final value = RegExp(r'^ {4}(.*?) {4}(REG_[A-Z_]+)(?: {4}(.*))?$');
  for (final raw in const LineSplitter().convert(out)) {
    final line = raw.replaceAll('\r', '');
    if (line.startsWith('HKEY_')) {
      current = result.putIfAbsent(line.trim(), () => {});
      continue;
    }
    final m = value.firstMatch(line);
    if (m == null || current == null) continue;
    current[m.group(1)!] = (m.group(3) ?? '').trim();
  }
  return result;
}

/// The program of an uninstall entry: in its install folder, its icon
/// (`path,0`) or next to its uninstaller. Null when none exists.
@visibleForTesting
String? executableFromUninstall(Map<String, String> v, {required bool Function(String) exists}) {
  String unquote(String s) {
    var t = s.trim();
    if (t.startsWith('"')) {
      final end = t.indexOf('"', 1);
      t = end > 0 ? t.substring(1, end) : t.substring(1);
    }
    return t;
  }

  final candidates = <String>[];
  final location = unquote(v['InstallLocation'] ?? '');
  if (location.isNotEmpty) candidates.add(p.windows.join(location, 'VoiceStudio.exe'));
  var icon = unquote(v['DisplayIcon'] ?? '');
  final comma = RegExp(r',\s*-?\d+$').firstMatch(icon);
  if (comma != null) icon = icon.substring(0, comma.start);
  if (icon.toLowerCase().endsWith('.exe') && !p.windows.basename(icon).toLowerCase().startsWith('uninstall')) {
    candidates.add(icon);
  }
  final uninstall = unquote(v['UninstallString'] ?? '');
  if (uninstall.isNotEmpty) candidates.add(p.windows.join(p.windows.dirname(uninstall), 'VoiceStudio.exe'));
  for (final c in candidates) {
    if (exists(c)) return c;
  }
  return null;
}

// ---- official installer (Windows) -------------------------------------------

/// The installer of the latest release on GitHub.
@immutable
class VoiceStudioRelease {
  const VoiceStudioRelease({
    required this.version,
    required this.page,
    required this.installerName,
    required this.installerUrl,
    required this.installerSize,
    required this.checksumsUrl,
  });

  final String version;
  final String page;
  final String installerName;
  final String installerUrl;
  final int installerSize;

  /// `SHA256SUMS.txt` of the release ('' when it has none).
  final String checksumsUrl;

  /// The Windows installer for [arch] (`x64` / `arm64`) in a GitHub
  /// "latest release" answer; null when there is none.
  static VoiceStudioRelease? fromGitHub(Object? j, {required String arch}) {
    if (j is! Map || j['assets'] is! List) return null;
    final name = RegExp('^VoiceStudio-[0-9][^/]*-win-${RegExp.escape(arch)}\\.exe\$');
    Map<dynamic, dynamic>? installer;
    var sums = '';
    for (final a in j['assets'] as List) {
      if (a is! Map || a['name'] is! String || a['browser_download_url'] is! String) continue;
      final n = a['name'] as String;
      if (name.hasMatch(n)) installer = a;
      if (n == 'SHA256SUMS.txt') sums = a['browser_download_url'] as String;
    }
    if (installer == null) return null;
    final url = installer['browser_download_url'] as String;
    if (!url.startsWith('https://github.com/')) return null;
    final tag = j['tag_name'] is String ? j['tag_name'] as String : '';
    return VoiceStudioRelease(
      version: tag.startsWith('v') ? tag.substring(1) : tag,
      page: j['html_url'] is String ? j['html_url'] as String : VoiceStudioLinks.releases,
      installerName: installer['name'] as String,
      installerUrl: url,
      installerSize: (installer['size'] as num?)?.toInt() ?? 0,
      checksumsUrl: sums,
    );
  }
}

/// SHA-256 of [file] in a `SHA256SUMS.txt` (`<hex>  <name>` lines).
@visibleForTesting
String? checksumFor(String sums, String file) {
  for (final line in const LineSplitter().convert(sums)) {
    final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line.trim());
    if (m != null && m.group(2)!.trim() == file) return m.group(1)!.toLowerCase();
  }
  return null;
}

enum InstallerError { noRelease, network, checksum, write, cancelled }

class InstallerException implements Exception {
  const InstallerException(this.error, [this.detail = '']);
  final InstallerError error;
  final String detail;

  @override
  String toString() => 'InstallerException(${error.name}: $detail)';
}

/// Downloads the official installer, checked against the release's
/// SHA-256 list. Nothing runs until the caller opens the file.
class VoiceStudioDownloader {
  VoiceStudioDownloader({HttpClient? client, this.releaseApi = VoiceStudioLinks.latestReleaseApi})
    : _http = client ?? HttpClient() {
    _http.userAgent = 'EdnerRecords6';
  }

  final HttpClient _http;
  final String releaseApi;

  void close() => _http.close(force: true);

  Future<VoiceStudioRelease> latest({required String arch}) async {
    final body = await _get(Uri.parse(releaseApi), accept: 'application/vnd.github+json');
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException catch (e) {
      throw InstallerException(InstallerError.noRelease, e.message);
    }
    final r = VoiceStudioRelease.fromGitHub(json, arch: arch);
    if (r == null) throw const InstallerException(InstallerError.noRelease);
    return r;
  }

  /// Saves the installer of [r] in [dir] and returns its path. A file left
  /// by an earlier download is reused when its checksum matches.
  Future<String> download(
    VoiceStudioRelease r,
    String dir, {
    void Function(int received, int total)? onProgress,
    NarrationCancel? cancel,
  }) async {
    var expected = '';
    if (r.checksumsUrl.isNotEmpty) {
      final sums = utf8.decode(await _get(Uri.parse(r.checksumsUrl)), allowMalformed: true);
      expected = checksumFor(sums, r.installerName) ?? '';
      if (expected.isEmpty) throw const InstallerException(InstallerError.checksum, 'not listed');
    }
    final target = p.join(dir, r.installerName);
    if (expected.isNotEmpty && fs.file(target).existsSync() && await _sha256(fs.file(target)) == expected) {
      return target;
    }
    final part = fs.file('$target.part');
    IOSink? sink;
    HttpClientRequest? request;
    final cancelled = Completer<void>();
    unawaited(
      cancel?.whenCancelled.then((_) {
        if (!cancelled.isCompleted) cancelled.complete();
        request?.abort();
      }),
    );
    try {
      fs.directory(dir).createSync(recursive: true);
      request = await _http.getUrl(Uri.parse(r.installerUrl));
      final response = await request.close();
      if (response.statusCode != 200) {
        throw InstallerException(InstallerError.network, 'HTTP ${response.statusCode}');
      }
      final total = response.contentLength > 0 ? response.contentLength : r.installerSize;
      sink = part.openWrite();
      final hash = _DigestSink();
      final hasher = sha256.startChunkedConversion(hash);
      var got = 0;
      final out = sink;
      await readBody(response, cancel: cancel, idle: const Duration(minutes: 2), (chunk) {
        out.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        onProgress?.call(got, total);
      });
      await sink.close();
      sink = null;
      hasher.close();
      final actual = hash.digest.toString();
      if (expected.isNotEmpty && actual != expected) {
        throw InstallerException(InstallerError.checksum, actual);
      }
      if (fs.file(target).existsSync()) fs.file(target).deleteSync();
      part.renameSync(target);
      return target;
    } on InstallerException {
      rethrow;
    } on FileSystemException catch (e) {
      throw InstallerException(InstallerError.write, e.message);
    } on Object catch (e) {
      if (cancelled.isCompleted) throw const InstallerException(InstallerError.cancelled);
      throw InstallerException(InstallerError.network, '$e');
    } finally {
      await sink?.close();
      if (part.existsSync()) {
        try {
          part.deleteSync();
        } on FileSystemException {
          // Best effort.
        }
      }
    }
  }

  Future<List<int>> _get(Uri url, {String? accept}) async {
    try {
      final request = await _http.getUrl(url);
      if (accept != null) request.headers.set(HttpHeaders.acceptHeader, accept);
      final response = await request.close().timeout(const Duration(seconds: 30));
      final bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      if (response.statusCode != 200) throw InstallerException(InstallerError.network, 'HTTP ${response.statusCode}');
      return bytes;
    } on InstallerException {
      rethrow;
    } on Object catch (e) {
      throw InstallerException(InstallerError.network, '$e');
    }
  }

  static Future<String> _sha256(File f) async => (await sha256.bind(f.openRead()).first).toString();
}

/// Takes the digest of a chunked hash.
class _DigestSink implements Sink<Digest> {
  late Digest digest;

  @override
  void add(Digest d) => digest = d;

  @override
  void close() {}
}
