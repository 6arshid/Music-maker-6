// Two apps on this computer that keep each other the same by themselves.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/sync/sync_prefs.dart';
import 'package:edner_records_6/features/sync/sync_state.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/secret_store.dart';
import 'package:edner_records_6/services/sync/sync_beacon.dart';
import 'package:edner_records_6/services/sync/sync_client.dart';
import 'package:edner_records_6/services/sync/sync_files.dart';
import 'package:edner_records_6/services/sync/sync_pairing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/sync_devices.dart';

/// Carries what beacons say from one app to the other.
class _Air {
  final radios = <_Radio>[];
  bool silent = false;

  SyncRadioStarter get start =>
      ({required self, required port, required open}) async => _Radio(this, self, port, open)..call();
}

class _Radio implements SyncRadio {
  _Radio(this.air, this.self, this.port, this.open) {
    air.radios.add(this);
  }
  final _Air air;
  final SyncDevice Function() self;
  final int port;
  final bool Function() open;
  final _heard = StreamController<SyncSighting>.broadcast();

  SyncSighting get _sighting => SyncSighting(device: self(), host: '127.0.0.1', port: port, open: open());

  @override
  Stream<SyncSighting> get heard => _heard.stream;

  @override
  void call() {
    if (air.silent) return;
    Timer.run(() {
      for (final r in [...air.radios]) {
        if (r == this) continue;
        if (!r._heard.isClosed) r._heard.add(_sighting);
        if (!_heard.isClosed) _heard.add(r._sighting);
      }
    });
  }

  @override
  Future<void> close() async {
    air.radios.remove(this);
    await _heard.close();
  }
}

/// Settings of its own for each app: the plugin has one for the process.
class _App {
  _App(this.root, this.number, this.air);

  final Directory root;
  final int number;
  final _Air air;
  late final ProviderContainer c;
  late final SharedPreferences prefs;

  static Future<_App> start(Directory root, int number, _Air air, {String name = ''}) async {
    final a = _App(Directory(p.join(root.path, 'app$number')), number, air);
    SharedPreferences.resetStatic();
    SharedPreferences.setMockInitialValues({'sync.name': name});
    a.prefs = await SharedPreferences.getInstance();
    a.c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(a.prefs),
        secretStoreProvider.overrideWithValue(const _Plain()),
        engineApiProvider.overrideWithValue(FakeEngineApi()),
        appDirsProvider.overrideWithValue(a.dirs),
        syncListenProvider.overrideWithValue((address: InternetAddress.loopbackIPv4, port: 0, webPort: 0)),
        syncRadioProvider.overrideWithValue(air.start),
        syncIdentityMakerProvider.overrideWithValue(() async => testIdentities[number]),
        ownAddressesProvider.overrideWithValue(() async => const ['127.0.0.1']),
      ],
    );
    addTearDown(a.c.dispose);
    a.c.listen(syncProvider, (_, _) {});
    a.c.listen(documentProvider, (_, _) {});
    return a;
  }

  AppDirs get dirs => AppDirs(
    support: p.join(root.path, 'support'),
    cache: p.join(root.path, 'cache'),
    documents: p.join(root.path, 'docs'),
  );

  SyncState get state => c.read(syncProvider);
  SyncNotifier get sync => c.read(syncProvider.notifier);
  SyncPrefsNotifier get choices => c.read(syncPrefsProvider.notifier);
  DocumentNotifier get doc => c.read(documentProvider.notifier);
  String song(String name) => p.join(dirs.projects, name);

  Future<void> on() async {
    choices.setOn(true);
    await until(() => state.on, 'on');
  }
}

/// The settings are compared as they are written.
class _Plain extends SecretStore {
  const _Plain();
  @override
  String? seal(String secret) => 'sealed:${String.fromCharCodes(secret.runes.toList().reversed)}';
  @override
  String? open(String stored) =>
      stored.startsWith('sealed:') ? String.fromCharCodes(stored.substring(7).runes.toList().reversed) : null;
}

Future<void> until(bool Function() what, String name, {int seconds = 25}) async {
  final limit = DateTime.now().add(Duration(seconds: seconds));
  while (!what()) {
    if (DateTime.now().isAfter(limit)) fail('never: $name');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Real connections, not the ones widget tests refuse.
  HttpOverrides.global = null;
  late Directory root;
  late _Air air;
  setUp(() {
    root = Directory.systemTemp.createTempSync('mm6_apps_');
    air = _Air();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/package_info'),
      (_) async => {'appName': 'x', 'packageName': 'x', 'version': '1.0.0', 'buildNumber': '1'},
    );
  });
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    for (var i = 0; i < 20; i++) {
      try {
        root.deleteSync(recursive: true);
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  File write(String path, String text) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text)
    ..setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));

  Future<(_App, _App)> pair() async {
    final a = await _App.start(root, 0, air, name: 'Desk');
    final b = await _App.start(root, 1, air, name: 'Phone');
    await a.on();
    await b.on();
    a.sync.viewOpened();
    await until(() => a.state.link != null, 'code');
    await b.sync.connectByLink(SyncLink.parse('${a.state.link}')!);
    a.sync.viewClosed();
    await until(() => a.state.devices.length == 1 && b.state.devices.length == 1, 'paired');
    return (a, b);
  }

  test('off, nothing listens and nothing is said', () async {
    final a = await _App.start(root, 0, air);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(a.state.power, SyncPower.off);
    expect(air.radios, isEmpty);
    expect(a.root.existsSync(), isFalse);
    expect(a.prefs.getKeys(), {'sync.name'});
  });

  test('paired by the code, everything goes over by itself, and what is new later too', () async {
    final a = await _App.start(root, 0, air, name: 'Desk');
    final b = await _App.start(root, 1, air, name: 'Phone');
    write(a.song('One.mm6'), 'one');
    write(p.join(b.dirs.shared, 'lyrics.txt'), 'la');
    await a.on();
    await b.on();
    expect(a.state.link, isNull, reason: 'the code is only there while it is looked at');
    a.sync.viewOpened();
    await until(() => a.state.link != null, 'code');
    final code = '${a.state.link}';
    await b.sync.connectByLink(SyncLink.parse(code)!);
    await until(() => File(b.song('One.mm6')).existsSync(), 'the song on the phone');
    await until(() => File(p.join(a.dirs.shared, 'lyrics.txt')).existsSync(), 'the text on the desk');
    await until(() => a.state.devices.single.near && b.state.devices.single.peer.synced != null, 'the same');
    expect(b.state.changes, greaterThan(0));
    // The code was for one device.
    expect('${a.state.link}', isNot(code));

    // Nobody does anything: the change is noticed.
    write(b.song('Two.mm6'), 'two');
    await until(() => File(a.song('Two.mm6')).existsSync(), 'the second song on the desk');
    // Secrets are sealed.
    expect(b.prefs.getString('sync.peers'), startsWith('sealed:'));
    expect(b.prefs.getString('sync.identity'), startsWith('sealed:'));
  });

  test('after a new start they know each other', () async {
    final (a, b) = await pair();
    a.choices.setOn(false);
    await until(() => a.state.power == SyncPower.off, 'off');
    expect(a.state.devices.single.peer.device.name, 'Phone');
    write(a.song('Later.mm6'), 'later');
    await a.on();
    // The port is another one: it is found by what it says.
    await until(() => File(b.song('Later.mm6')).existsSync(), 'the song');
  });

  test('a number instead of a code; only while the view is open', () async {
    final a = await _App.start(root, 0, air, name: 'Desk');
    final b = await _App.start(root, 1, air, name: 'Laptop');
    await a.on();
    await b.on();
    await until(() => b.state.nearby.isNotEmpty, 'nearby');
    final at = b.state.nearby.single;
    expect(at.device.name, 'Desk');
    final seen = <String>[];
    Future<void> ask() => b.sync.connectByNumber(
      host: at.host,
      port: at.port,
      fingerprint: at.device.fingerprint,
      compare: (_, n) async {
        seen.add(n);
        return true;
      },
    );
    await expectLater(ask(), throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.closed)));
    final s = a.sync.asking.listen((q) {
      seen.add(q.number);
      q.answer(true);
    });
    a.sync.viewOpened();
    await ask();
    await s.cancel();
    expect(seen, hasLength(2));
    expect(seen.toSet(), hasLength(1));
    await until(() => a.state.devices.length == 1, 'paired');
    expect(b.state.nearby, isEmpty);
  });

  test('forgotten on one side, the other one knows', () async {
    final (a, b) = await pair();
    await until(() => !a.state.busy && !b.state.busy, 'quiet');
    await a.sync.forget(b.state.devices.isEmpty ? '' : testIdentities[1].id);
    expect(a.state.devices, isEmpty);
    await until(() => b.state.devices.isEmpty, 'gone');
    expect(b.prefs.getString('sync.peers'), _plain('[]'));
  });

  test('the open song waits for the user; then the newer one is there', () async {
    final (a, b) = await pair();
    final pn = a.c.read(projectProvider.notifier);
    pn.edit('x', (x) => x.copyWith(patterns: [x.patterns.first.copyWith(name: 'First')]));
    await a.doc.saveTo(a.song('Song.mm6'));
    await until(() => File(b.song('Song.mm6')).existsSync(), 'the song');
    // Let both remember it.
    await until(() => b.state.devices.single.peer.synced != null && !a.state.busy && !b.state.busy, 'the same');
    await b.doc.open(b.song('Song.mm6'));
    b.c
        .read(projectProvider.notifier)
        .edit('y', (x) => x.copyWith(patterns: [x.patterns.first.copyWith(name: 'Second')]));
    await b.doc.saveTo(b.song('Song.mm6'));
    await until(() => a.state.newer != null, 'newer');
    String name(_App x) => x.c.read(projectProvider).patterns.first.name;
    expect(name(a), 'First');
    await a.sync.loadNewer();
    expect(name(a), 'Second');
    expect(a.state.newer, isNull);
    expect(a.c.read(documentProvider).dirty, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('in the library of the phone an untouched song is replaced at once', () async {
    final (a, b) = await pair();
    b.c.read(libraryViewProvider.notifier).set(true);
    await a.doc.saveTo(a.song('Song.mm6'));
    await until(() => File(b.song('Song.mm6')).existsSync(), 'the song');
    await b.doc.open(b.song('Song.mm6'));
    await until(() => !a.state.busy && !b.state.busy, 'quiet');
    a.c
        .read(projectProvider.notifier)
        .edit('x', (x) => x.copyWith(patterns: [x.patterns.first.copyWith(name: 'Second')]));
    await a.doc.saveTo(a.song('Song.mm6'));
    await until(() => b.c.read(projectProvider).patterns.first.name == 'Second', 'the new one');
    expect(b.state.newer, isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('files are added, and songs from elsewhere brought in', () async {
    final a = await _App.start(root, 0, air);
    final outside = write(p.join(root.path, 'desk', 'Old.mm6'), 'old').path;
    final pdf = write(p.join(root.path, 'desk', 'notes.pdf'), 'pdf').path;
    a.c.read(recentProjectsProvider.notifier).add(outside);
    expect(a.c.read(projectsElsewhereProvider), [outside]);
    expect(await a.sync.addFiles([pdf, pdf, p.join(root.path, 'none.txt')]), 1);
    expect(await a.sync.addFiles([pdf]), 1);
    expect(Directory(a.dirs.shared).listSync().map((f) => p.basename(f.path)).toSet(), {
      'notes.pdf',
      'notes (copy).pdf',
    });
    expect(await a.sync.bringProjects([outside]), 1);
    expect(a.c.read(recentProjectsProvider), [a.song('Old.mm6')]);
    expect(a.c.read(projectsElsewhereProvider), isEmpty);
    expect(File(outside).existsSync(), isTrue);
  });

  test('a recordings folder that holds the others is left out', () async {
    final a = await _App.start(root, 0, air);
    expect(a.c.read(syncRootsProvider).keys.toSet(), SyncFolder.values.toSet());
    await a.prefs.setString('input.folder', a.dirs.documents);
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(a.prefs),
        engineApiProvider.overrideWithValue(FakeEngineApi()),
        appDirsProvider.overrideWithValue(a.dirs),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(syncRootsProvider).containsKey(SyncFolder.recordings), isFalse);
    expect(c.read(syncRootsProvider).containsKey(SyncFolder.projects), isTrue);
  });
}

String _plain(String s) => 'sealed:${String.fromCharCodes(s.runes.toList().reversed)}';
