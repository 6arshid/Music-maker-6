import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/services/narration/voicestudio_app.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_voicestudio.dart';

/// `reg query` output as Windows prints it (an install for all users).
const regKey = r'HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\Uninstall\b71927bd';
const regSearch =
    '''

$regKey
    DisplayName    REG_SZ    VoiceStudio 0.5.10
    UninstallString    REG_SZ    "D:\\Apps\\VoiceStudio\\Uninstall VoiceStudio.exe" /allusers
    DisplayIcon    REG_SZ    D:\\Apps\\VoiceStudio\\VoiceStudio.exe,0

End of search: 3 match(es) found.
''';
const regAll =
    '''

$regKey
    DisplayName    REG_SZ    VoiceStudio 0.5.10
    UninstallString    REG_SZ    "D:\\Apps\\VoiceStudio\\Uninstall VoiceStudio.exe" /allusers
    DisplayVersion    REG_SZ    0.5.10
    DisplayIcon    REG_SZ    D:\\Apps\\VoiceStudio\\VoiceStudio.exe,0
    EstimatedSize    REG_DWORD    0x9c40

''';
const exe = r'D:\Apps\VoiceStudio\VoiceStudio.exe';

void main() {
  group('finding the installation', () {
    /// Answers for `reg` and PowerShell, and what was started.
    final ran = <String>[];
    final started = <(String, List<String>, String?)>[];
    var answers = <String, (int, String)>{};
    var files = <String>{};

    VoiceStudioHost host({String os = 'windows', Map<String, String> env = const {}}) => VoiceStudioHost(
      os: os,
      environment: env,
      exists: files.contains,
      run: (exe, args) async {
        final line = '$exe ${args.join(' ')}';
        ran.add(line);
        for (final e in answers.entries) {
          if (line.contains(e.key)) return ProcessResult(1, e.value.$1, e.value.$2, '');
        }
        return ProcessResult(1, 1, '', '');
      },
      start: (exe, args, {workingDirectory}) async => started.add((exe, args, workingDirectory)),
    );

    setUp(() {
      ran.clear();
      started.clear();
      answers = {};
      files = {};
    });

    test('from its uninstall entry, with the version', () async {
      files = {exe};
      answers = {
        r'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall /s': (0, regSearch),
        'query $regKey': (0, regAll),
      };
      expect(
        await host().locate(),
        const VoiceStudioInstall(executable: exe, version: '0.5.10', source: VoiceStudioSource.registry),
      );
    });

    test('an entry whose program is gone is passed over', () async {
      answers = {
        r'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall /s': (0, regSearch),
        'query $regKey': (0, regAll),
      };
      expect(await host().locate(), isNull);
    });

    test('a file picked by hand comes first, while it exists', () async {
      files = {r'E:\vs\VoiceStudio.exe', exe};
      answers = {r'HKLM\Software\Microsoft': (0, regSearch)};
      final h = host();
      final picked = await h.locate(manualPath: r'E:\vs\VoiceStudio.exe');
      expect((picked!.executable, picked.source), (r'E:\vs\VoiceStudio.exe', VoiceStudioSource.manual));
      expect(ran, isEmpty);
      expect((await h.locate(manualPath: r'E:\gone.exe'))!.source, VoiceStudioSource.registry);
    });

    test('in the usual folders', () async {
      const env = {'LOCALAPPDATA': r'C:\Users\u\AppData\Local', 'ProgramFiles': r'C:\Program Files'};
      files = {r'C:\Users\u\AppData\Local\Programs\VoiceStudio\VoiceStudio.exe'};
      expect((await host(env: env).locate())!.source, VoiceStudioSource.path);
      files = {'/Applications/VoiceStudio.app'};
      expect((await host(os: 'macos').locate())!.executable, '/Applications/VoiceStudio.app');
      files = {'/home/u/.local/bin/voicestudio'};
      expect((await host(os: 'linux', env: {'HOME': '/home/u'}).locate())!.executable, files.single);
    });

    test('in the Start menu (Store installs)', () async {
      answers = {'Get-StartApps': (0, 'debpalash.VoiceStudio_abc!App\r\n')};
      final i = await host().locate();
      expect((i!.appId, i.executable, i.source), ('debpalash.VoiceStudio_abc!App', '', VoiceStudioSource.startMenu));
      expect(i.location, 'debpalash.VoiceStudio_abc!App');
    });

    test('nowhere', () async {
      expect(await host().locate(), isNull);
      expect(await host(os: 'linux').locate(), isNull);
    });

    test('starting: the program itself, a Store app, a Mac app', () async {
      await host().launch(const VoiceStudioInstall(executable: exe, source: VoiceStudioSource.registry));
      await host().launch(const VoiceStudioInstall(appId: 'x!App', source: VoiceStudioSource.startMenu));
      await host(
        os: 'macos',
      ).launch(const VoiceStudioInstall(executable: '/Applications/VoiceStudio.app', source: VoiceStudioSource.path));
      expect(started[0].$1, exe);
      expect(started[1].$1, 'explorer.exe');
      expect(started[1].$2, [r'shell:AppsFolder\x!App']);
      expect(started[2].$1, 'open');
      expect(started[2].$2, ['/Applications/VoiceStudio.app']);
      expect(
        () => host().launch(const VoiceStudioInstall(source: VoiceStudioSource.manual)),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('administrator rights are seen', () async {
      answers = {'whoami': (0, '"Mandatory Label\\High Mandatory Level","Label","S-1-16-12288",""')};
      expect(await host().isElevated(), isTrue);
      answers = {'whoami': (0, '"Mandatory Label\\Medium Mandatory Level","Label","S-1-16-8192",""')};
      expect(await host().isElevated(), isFalse);
      expect(await host(os: 'linux').isElevated(), isFalse);
    });

    test('the official script runs in a PowerShell window of its own', () async {
      await host().runWindowsInstallScript();
      final (program, args, _) = started.single;
      expect(program, 'cmd.exe');
      expect(args.take(3), ['/c', 'start', 'powershell.exe']);
      expect(args.last, VoiceStudioLinks.windowsScript);
      expect(args, contains('-NoExit'));
      expect(args, isNot(contains('-Verb')), reason: 'never asks for administrator rights');
    });
  });

  test('the program next to the uninstaller, or in the install folder', () {
    bool all(String _) => true;
    expect(executableFromUninstall({'InstallLocation': r'"C:\VS"'}, exists: all), r'C:\VS\VoiceStudio.exe');
    expect(
      executableFromUninstall({'UninstallString': r'"C:\VS\Uninstall VoiceStudio.exe" /S'}, exists: all),
      r'C:\VS\VoiceStudio.exe',
    );
    expect(
      executableFromUninstall({'DisplayIcon': r'C:\VS\uninstallerIcon.ico,0'}, exists: all),
      isNull,
      reason: 'an icon file is not the program',
    );
    expect(executableFromUninstall({'DisplayIcon': r'C:\VS\VoiceStudio.exe,0'}, exists: (_) => false), isNull);
  });

  group('the latest release', () {
    Map<String, Object?> asset(String name, {int size = 1000, String? url}) => {
      'name': name,
      'size': size,
      'browser_download_url': url ?? 'https://github.com/debpalash/VoiceStudio/releases/download/v0.6.1/$name',
    };
    Map<String, Object?> release(List<Map<String, Object?>> assets) => {
      'tag_name': 'v0.6.1',
      'html_url': 'https://github.com/debpalash/VoiceStudio/releases/tag/v0.6.1',
      'assets': assets,
    };

    test('its Windows installer for this processor, and its checksums', () {
      final j = release([
        asset('VoiceStudio-0.6.1-mac-arm64.dmg'),
        asset('VoiceStudio-0.6.1-win-x64.exe', size: 174583702),
        asset('VoiceStudio-0.6.1-win-x64.exe.blockmap'),
        asset('VoiceStudio-0.6.1-win-arm64.exe'),
        asset('SHA256SUMS.txt'),
      ]);
      final r = VoiceStudioRelease.fromGitHub(j, arch: 'x64')!;
      expect((r.version, r.installerName, r.installerSize), ('0.6.1', 'VoiceStudio-0.6.1-win-x64.exe', 174583702));
      expect(r.checksumsUrl, endsWith('SHA256SUMS.txt'));
      expect(VoiceStudioRelease.fromGitHub(j, arch: 'arm64')!.installerName, 'VoiceStudio-0.6.1-win-arm64.exe');
    });

    test('nothing fitting, or a file from elsewhere', () {
      expect(VoiceStudioRelease.fromGitHub(release([asset('VoiceStudio-0.6.1-linux.AppImage')]), arch: 'x64'), isNull);
      expect(
        VoiceStudioRelease.fromGitHub(
          release([asset('VoiceStudio-0.6.1-win-x64.exe', url: 'https://evil.example/VoiceStudio.exe')]),
          arch: 'x64',
        ),
        isNull,
      );
      expect(VoiceStudioRelease.fromGitHub({'message': 'API rate limit exceeded'}, arch: 'x64'), isNull);
    });

    test('a checksum list', () {
      final hex = 'ab' * 32;
      expect(checksumFor('$hex  a.exe\n${'cd' * 32} *b.exe\n', 'a.exe'), hex);
      expect(checksumFor('$hex  a.exe\n${'cd' * 32} *b.exe\n', 'b.exe'), 'cd' * 32);
      expect(checksumFor('$hex  other.exe', 'a.exe'), isNull);
    });
  });

  group('downloading the installer', () {
    late FakeVoiceStudio web;
    late Directory dir;
    late VoiceStudioDownloader loader;
    final program = List<int>.generate(300000, (i) => (i * 7) & 0xFF);
    const name = 'VoiceStudio-0.6.1-win-x64.exe';

    VoiceStudioRelease release({bool checksums = true}) => VoiceStudioRelease(
      version: '0.6.1',
      page: '',
      installerName: name,
      installerUrl: '${web.base}/$name',
      installerSize: program.length,
      checksumsUrl: checksums ? '${web.base}/SHA256SUMS.txt' : '',
    );

    Future<InstallerException> errorOf(Future<Object?> f) async {
      try {
        await f;
      } on InstallerException catch (e) {
        return e;
      }
      fail('expected an InstallerException');
    }

    setUp(() async {
      web = await FakeVoiceStudio.start();
      dir = Directory.systemTemp.createTempSync('mm6_installer_');
      loader = VoiceStudioDownloader(releaseApi: '${web.base}/latest');
      web.routes
        ..['GET /$name'] = ((_) => Reply(200, program, type: 'application/octet-stream'))
        ..['GET /SHA256SUMS.txt'] = ((_) =>
            Reply(200, utf8.encode('${sha256.convert(program)}  $name\n'), type: 'text/plain'));
    });
    tearDown(() async {
      loader.close();
      await web.stop();
      dir.deleteSync(recursive: true);
    });

    test('saves it once its checksum is right, and does not load it twice', () async {
      final got = <int>[];
      final path = await loader.download(
        release(),
        dir.path,
        onProgress: (n, total) {
          got.add(n);
          expect(total, program.length);
        },
      );
      expect(p.basename(path), name);
      expect(File(path).readAsBytesSync(), program);
      expect(got.last, program.length);
      expect(dir.listSync(), hasLength(1), reason: 'no leftovers');
      expect(await loader.download(release(), dir.path), path);
      expect(web.to('GET', '/$name'), hasLength(1));
      expect(web.seen.first.headers['user-agent'], 'EdnerRecords6');
    });

    test('a file that is not the released one is thrown away', () async {
      web.routes['GET /SHA256SUMS.txt'] = (_) => Reply(200, utf8.encode('${'0' * 64}  $name\n'), type: 'text/plain');
      expect((await errorOf(loader.download(release(), dir.path))).error, InstallerError.checksum);
      expect(dir.listSync(), isEmpty);
    });

    test('a list without it is not trusted either', () async {
      web.routes['GET /SHA256SUMS.txt'] = (_) =>
          Reply(200, utf8.encode('${'0' * 64}  other.exe\n'), type: 'text/plain');
      expect((await errorOf(loader.download(release(), dir.path))).error, InstallerError.checksum);
      expect(web.to('GET', '/$name'), isEmpty);
    });

    test('cancelling and network errors leave nothing behind', () async {
      final cancel = NarrationCancel();
      final run = errorOf(loader.download(release(), dir.path, cancel: cancel, onProgress: (_, _) => cancel.cancel()));
      expect((await run).error, InstallerError.cancelled);
      expect(dir.listSync(), isEmpty);
      web.routes['GET /$name'] = (_) => const Reply(500, [], type: 'text/plain');
      final e = await errorOf(loader.download(release(), dir.path));
      expect((e.error, e.detail), (InstallerError.network, 'HTTP 500'));
      expect(dir.listSync(), isEmpty);
    });

    test('cancelling works when nothing more comes in', () async {
      web.routes['GET /$name'] = (_) => Reply(200, program, type: 'application/octet-stream', stallAfter: 1000);
      final cancel = NarrationCancel();
      final run = errorOf(loader.download(release(), dir.path, cancel: cancel, onProgress: (_, _) => cancel.cancel()));
      // The first piece is in; the second never comes.
      expect((await run.timeout(const Duration(seconds: 5))).error, InstallerError.cancelled);
      expect(dir.listSync(), isEmpty);
    });

    test('asking GitHub: the newest release, or why not', () async {
      web.routes['GET /latest'] = (_) => Reply.json(200, {
        'tag_name': 'v0.7.0',
        'assets': [
          {
            'name': 'VoiceStudio-0.7.0-win-x64.exe',
            'size': 5,
            'browser_download_url': 'https://github.com/debpalash/VoiceStudio/releases/download/v0.7.0/x.exe',
          },
        ],
      });
      expect((await loader.latest(arch: 'x64')).version, '0.7.0');
      expect((await errorOf(loader.latest(arch: 'arm64'))).error, InstallerError.noRelease);
      web.routes['GET /latest'] = (_) => Reply.json(403, {'message': 'rate limit'});
      expect((await errorOf(loader.latest(arch: 'x64'))).detail, 'HTTP 403');
      await web.stop();
      expect((await errorOf(loader.latest(arch: 'x64'))).error, InstallerError.network);
    });
  });

  group('take files', () {
    test('get a name of their own, whole or not at all', () async {
      final dir = Directory.systemTemp.createTempSync('mm6_takes_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final folder = p.join(dir.path, 'Narration');
      final now = DateTime(2026, 12, 15, 9, 5, 7);
      final a = await writeTakeFile(folder, testWav(), lineId: 12, now: now);
      final b = await writeTakeFile(folder, testWav(), lineId: 12, now: now);
      expect(p.basename(a), 'take-20261215-090507-12.wav');
      expect(p.basename(b), 'take-20261215-090507-12-2.wav');
      expect(File(a).lengthSync(), testWav().length);
      expect(Directory(folder).listSync().map((f) => p.extension(f.path)).toSet(), {'.wav'});
    });
  });
}
