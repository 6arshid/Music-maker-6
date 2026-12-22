import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/plugins/plugin_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/plugins.dart';
import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late SharedPreferences prefs;
  late ProviderContainer c;

  /// The app starts (again).
  void start() {
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(engine),
        appDirsProvider.overrideWithValue(testDirs),
      ],
    );
    addTearDown(c.dispose);
    c.read(pluginLibraryProvider);
  }

  PluginLibraryState lib() => c.read(pluginLibraryProvider);
  PluginLibrary n() => c.read(pluginLibraryProvider.notifier);
  Iterable<String> scans() => engine.pluginCalls.where((x) => x.startsWith('scan:'));

  setUp(() async {
    prefs = await testPrefs();
    engine = FakeEngineApi()..pluginFiles = twoFiles;
    start();
  });

  test('nothing is looked for until the user asks', () {
    expect(engine.pluginCalls, isEmpty);
    expect((lib().supported, lib().scanned), (true, false));
    expect(lib().plugins, isEmpty);
  });

  test('what was found is remembered, and only opened again when it changes', () async {
    expect(await n().scan(), 2);
    expect(lib().plugins.map((x) => x.name), ['Keys', 'Room'], reason: 'by name');
    expect(lib().plugins.map((x) => (x.instrument, x.effect)), [(true, false), (false, true)]);
    expect(engine.installedPlugins.toSet(), {room.toDto(), keys.toDto()});

    start();
    expect(lib().scanned, isTrue);
    expect(lib().plugins, hasLength(2));
    expect(engine.installedPlugins, hasLength(2), reason: 'told again at each start');

    engine.pluginCalls.clear();
    expect(await n().scan(), 2);
    expect(scans(), isEmpty);
    expect(await n().scan(all: true), 2);
    expect(scans(), hasLength(2));

    engine.pluginFiles = {keys.path: twoFiles[keys.path]!};
    expect(await n().scan(), 1, reason: 'one was uninstalled');
  });

  test('a file that cannot be read says why and is tried again', () async {
    engine.pluginFiles = {...twoFiles, r'C:\Plugins\Bad.clap': const []};
    expect(await n().scan(), 2);
    expect(lib().failed.single.path, endsWith('Bad.clap'));
    expect(lib().failed.single.error, isNotEmpty);
    engine.pluginCalls.clear();
    await n().scan();
    expect(scans(), [r'scan:C:\Plugins\Bad.clap']);
  });

  test("the user's own folders are looked in too, once", () async {
    n()
      ..addFolder(r'D:\More')
      ..addFolder(r'd:\more\')
      ..addFolder(r'C:\Plugins');
    expect(lib().folders, [r'D:\More']);
    await n().scan();
    expect(engine.pluginCalls.first, r'find:C:\Plugins|D:\More');
    start();
    expect(lib().folders, [r'D:\More']);
    n().removeFolder(r'D:\More');
    expect(lib().folders, isEmpty);
  });

  test('a stopped scan keeps what is known', () async {
    await n().scan();
    final again = n().scan(all: true);
    n().stopScan();
    expect(await again, isNull);
    expect(lib().plugins, hasLength(2));
    expect(lib().scanning, isFalse);
  });

  test('a plugin that took the app down is switched off until it is allowed', () async {
    await n().scan();
    engine.pluginGuard = room.toDto();
    start();
    expect(n().newlyBlocked?.name, 'Room');
    expect(lib().isBlocked(room), isTrue);
    expect(lib().plugins.map((x) => x.name), ['Keys']);
    expect(engine.blockedPlugins, [room.toDto()]);

    start();
    expect(n().newlyBlocked, isNull, reason: 'told once');
    expect(lib().isBlocked(room), isTrue);
    n().unblock(room);
    expect(engine.blockedPlugins, isEmpty);
    expect(lib().plugins, hasLength(2));
    start();
    expect(lib().blocked, isEmpty);
  });

  test('settings that cannot be read are as good as none', () async {
    for (final broken in [
      '{',
      '5',
      jsonEncode([1, const <String, Object?>{}, null]),
    ]) {
      prefs = await testPrefs(more: {PluginLibrary.filesKey: broken, PluginLibrary.blockedKey: broken});
      start();
      expect([...lib().plugins, ...lib().blocked], isEmpty, reason: broken);
    }
  });

  test('without plugins on this system there is nothing to see', () async {
    engine.pluginsSupported = false;
    start();
    expect(lib().supported, isFalse);
    expect(await n().scan(), isNull);
    expect(engine.pluginCalls, isEmpty);
  });
}
