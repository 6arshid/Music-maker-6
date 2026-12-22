// What plugins mean for the rest of the app: the engine's copy of the
// project, saving, automation and windows.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/app_dirs.dart';
import 'package:edner_records_6/core/monotonic.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/features/about/about_dialog.dart';
import 'package:edner_records_6/features/automation/automation_state.dart';
import 'package:edner_records_6/features/plugins/plugin_state.dart';
import 'package:edner_records_6/features/project/autosave.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import '../helpers/plugins.dart';
import '../helpers/test_app.dart';

void main() {
  late Directory tmp;
  late FakeEngineApi engine;
  late ProviderContainer c;
  var now = Duration.zero;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('mm6_plugins_');
    engine = FakeEngineApi();
    now = Duration.zero;
    final prefs = await testPrefs();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(engine),
        monotonicProvider.overrideWithValue(() => now),
        appDirsProvider.overrideWithValue(
          AppDirs(
            support: p.join(tmp.path, 'support'),
            cache: p.join(tmp.path, 'cache'),
            documents: p.join(tmp.path, 'docs'),
          ),
        ),
        packageInfoProvider.overrideWith(
          (ref) async => PackageInfo(appName: 'MM6', packageName: 'mm6', version: '1.2.3', buildNumber: '1'),
        ),
      ],
    );
    // Kept listened like the shell does.
    c.listen(documentProvider, (_, _) {});
    c.listen(pluginLinkProvider, (_, _) {});
    c.listen(engineSyncProvider, (_, _) {});
    c.listen(automationProvider, (_, _) {});
    await c.read(packageInfoProvider.future);
    await pumpEventQueue();
    engine.calls.clear();
    engine.pluginCalls.clear();
  });
  tearDown(() {
    c.dispose();
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // A file still open on Windows; the OS cleans up the temp folder.
    }
  });

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Project project() => c.read(projectProvider);
  DocumentNotifier dn() => c.read(documentProvider.notifier);
  bool dirty() => c.read(documentProvider).dirty;
  List<OpenWindow> windows() => c.read(windowsProvider);
  final bytes = Uint8List.fromList([4, 5, 6]);

  Future<void> tell(PluginEventDto e) async {
    engine.pluginController.add(e);
    await pumpEventQueue();
  }

  /// The plugin of effect [id] runs, and has taken its settings.
  Future<void> runs(int id, {bool hasWindow = false}) async {
    engine.showPlugins([view(effectPluginKey(id), hasWindow: hasWindow)]);
    await pumpEventQueue();
    now += const Duration(seconds: 5);
  }

  group('the engine', () {
    test('gets a plugin with the mixer', () async {
      final id = pn().addPluginEffect(2, 0, roomUse);
      await pumpEventQueue();
      final slot = engine.lastMixer!.inserts[2].slots.single;
      expect((slot.id, slot.plugin), (id, room.toDto()));
      expect(engine.pluginCalls, isEmpty, reason: 'a new plugin starts with its own settings');
    });

    test('starts the plugin of a cloned channel as a copy, once', () async {
      final id = pn().addInstrumentChannel(Instrument.plugin(keysUse), 'Keys');
      pn().cloneChannels({id});
      final copy = project().channels.firstWhere((x) => x.id != id && x.instrument.plugin != null);
      expect(engine.pluginCalls, ['copy:ch:$id:ch:${copy.id}']);
      pn()
        ..undo()
        ..redo();
      pn().setSwing(0.4);
      expect(engine.pluginCalls, hasLength(1), reason: 'the copy has settings of its own by now');
    });

    test('gets the settings of an opened project before the project', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      final other = project().withPluginStates({'fx:$fx': bytes});
      await pumpEventQueue();
      engine.calls.clear();
      pn().replace(other);
      await pumpEventQueue();
      expect(engine.pluginCalls, ['forget', 'offer:fx:$fx:${room.id}:4,5,6']);
      expect(engine.calls.first, 'mixer');
      expect(engine.calls.where((x) => x == 'sync'), hasLength(1));

      engine.pluginCalls.clear();
      pn().newProject();
      await pumpEventQueue();
      expect(engine.pluginCalls, ['forget']);
      expect(engine.lastMixer!.inserts.every((x) => x.slots.isEmpty), isTrue);
    });
  });

  test('a plugin never gets an id that another one had', () {
    final first = pn().addPluginEffect(1, 0, roomUse);
    pn().undo();
    final second = pn().addPluginEffect(1, 0, roomUse);
    expect(second, greaterThan(first), reason: 'the engine still knows the first');
    pn().undo();
    final channel = pn().addInstrumentChannel(Instrument.plugin(keysUse), 'Keys');
    expect(channel, greaterThan(second));
    expect(project().nextId, greaterThan(channel));
  });

  group('a project', () {
    test('is saved with the settings the plugins have now', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      final ch = pn().addInstrumentChannel(Instrument.plugin(keysUse), 'Keys');
      await runs(fx);
      engine.pluginStateMap = {'fx:$fx': bytes};
      final path = p.join(tmp.path, 'a.mm6');
      final saved = await dn().saveTo(path);
      expect(saved.silentPlugins, isEmpty, reason: 'the second one does not run');
      pn().newProject();
      await dn().open(path);
      expect(project().pluginUse('fx:$fx')!.state, bytes);
      expect(project().pluginUse('ch:$ch'), keysUse);
      expect(dirty(), isFalse);
    });

    test('says which plugins did not tell their settings', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse.copyWith(state: bytes));
      await runs(fx);
      final saved = await dn().saveTo(p.join(tmp.path, 'a.mm6'));
      expect(saved.silentPlugins, ['Room']);
      expect(project().pluginUse('fx:$fx')!.state, bytes, reason: 'what was known is kept');
    });

    test('has unsaved changes once something is turned in a plugin', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      await dn().saveTo(p.join(tmp.path, 'a.mm6'));
      engine.showPlugins([view('fx:$fx')]);
      await pumpEventQueue();
      await tell(event('fx:$fx', PluginEventKind.dirty));
      expect(dirty(), isFalse, reason: 'it only takes its settings');
      now += const Duration(seconds: 3);
      await tell(event('fx:99', PluginEventKind.dirty));
      expect(dirty(), isFalse, reason: 'not in the project');
      await tell(event('fx:$fx', PluginEventKind.dirty));
      expect(dirty(), isTrue);
      await dn().saveTo(p.join(tmp.path, 'a.mm6'));
      expect(dirty(), isFalse);
    });

    test('is saved by itself after something was turned in a plugin', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      await runs(fx);
      final a = c.read(autosaveProvider);
      await a.start();
      addTearDown(a.shutdown);
      await a.tick();
      final file = File(a.file!);
      List<int>? state() {
        final j = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        return Project.fromJson((j['project']! as Map).cast()).pluginUse('fx:$fx')!.state;
      }

      expect(state(), isNull);
      engine.pluginStateMap = {'fx:$fx': bytes};
      await a.tick();
      expect(state(), isNull, reason: 'nothing was changed');
      await tell(event('fx:$fx', PluginEventKind.dirty));
      await a.tick();
      expect(state(), bytes);
    });
  });

  group('automation', () {
    late int fx;
    late String target;

    setUp(() async {
      fx = pn().addPluginEffect(1, 0, roomUse);
      target = pluginTarget('fx:$fx', 7);
      engine.pluginParamList = [param(7, 'Size', min: -10, max: 10), param(8, 'Info', automatable: false)];
      await runs(fx);
    });

    Future<void> turn(int id, double value) async {
      await tell(event('fx:$fx', PluginEventKind.gestureBegin, param: id));
      await tell(event('fx:$fx', PluginEventKind.value, param: id, value: value));
    }

    Future<void> play(double ticks) async {
      engine.telemetryController.add(FakeEngineApi.frame(ticks, playing: true));
      await pumpEventQueue();
      now += const Duration(milliseconds: 16);
    }

    test("records what is turned in the plugin's own window", () async {
      c.read(transportProvider.notifier)
        ..setSongMode(true)
        ..toggleRecord()
        ..togglePlay();
      await play(0);
      await turn(7, 5);
      await turn(8, 1);
      await play(960);
      expect(c.read(automationProvider).takeCount, 1, reason: 'the other one cannot be automated');
      await tell(event('fx:$fx', PluginEventKind.gestureEnd, param: 7));
      c.read(transportProvider.notifier).stop();
      final clip = project().arrangement.clips.singleWhere((x) => x.isAutomation);
      expect(clip.target, target);
      expect(clip.name, contains('Room · Size'));
      expect(clip.points.last.value, closeTo(0.75, 1e-9));
      expect(project().pluginUse('fx:$fx')!.params, {7: const PluginParamRange('Size', -10, 10)});
    });

    test('a value that moves by itself is not taken for a hand', () async {
      c.read(transportProvider.notifier)
        ..setSongMode(true)
        ..toggleRecord()
        ..togglePlay();
      await play(0);
      await tell(event('fx:$fx', PluginEventKind.value, param: 7, value: 5));
      expect(c.read(automationProvider).takeCount, 0);
    });

    test('playing it is not an edit', () async {
      c.read(pluginLinkProvider).know('fx:$fx', engine.pluginParamList.first);
      pn().addAutomationClip(target, 'Size', 0.5, 0, 3840);
      c.read(transportProvider.notifier)
        ..setSongMode(true)
        ..togglePlay();
      await play(0);
      final before = c.read(pluginEditsProvider);
      await tell(event('fx:$fx', PluginEventKind.dirty));
      expect(c.read(pluginEditsProvider), before);
      c.read(transportProvider.notifier).stop();
      await tell(event('fx:$fx', PluginEventKind.dirty));
      expect(c.read(pluginEditsProvider), before + 1);
    });

    test('a MIDI controller turns a parameter in its own units', () {
      c.read(automationProvider).setTarget(target, 'Size', 0.75);
      expect(engine.pluginCalls, ['set:fx:$fx:7:5.000']);
      engine.pluginCalls.clear();
      c.read(automationProvider).setTarget(pluginTarget('fx:$fx', 99), '?', 0.75);
      expect(engine.pluginCalls, isEmpty);
    });

    test('knowing a parameter is not an undo step', () {
      final steps = pn().history.entries.length;
      c.read(pluginLinkProvider).know('fx:$fx', engine.pluginParamList.first);
      expect(project().pluginUse('fx:$fx')!.params, hasLength(1));
      expect(pn().history.entries.length, steps);
    });
  });

  group('windows', () {
    test('a plugin is shown as soon as it runs', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      await c.read(pluginLinkProvider).show('fx:$fx');
      expect([...engine.pluginCalls, ...windows()], isEmpty);
      await runs(fx, hasWindow: true);
      expect(engine.pluginCalls, ['window:fx:$fx:Room']);
      expect(windows(), isEmpty);
    });

    test('one without a window, or without a working one, shows its parameters', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      await runs(fx);
      await c.read(pluginLinkProvider).show('fx:$fx');
      expect(windows().single.id, fx);
      c.read(windowsProvider.notifier).closeAll();

      await runs(fx, hasWindow: true);
      engine.pluginWindowError = 'no';
      await c.read(pluginLinkProvider).show('fx:$fx');
      expect(windows().single.id, fx);
      expect(c.read(appNoticeProvider).toString(), isNotEmpty);
    });

    test('the space bar in its window plays', () async {
      await tell(event('fx:1', PluginEventKind.playPause));
      expect(c.read(transportProvider).playing, isTrue);
      await tell(event('fx:1', PluginEventKind.playPause));
      expect(c.read(transportProvider).playing, isFalse);
    });

    test('what is gone has no parameters left', () async {
      final fx = pn().addPluginEffect(1, 0, roomUse);
      engine.pluginParamList = [param(7, 'Size')];
      await runs(fx);
      expect(c.read(pluginParamsProvider).keys, ['fx:$fx']);
      engine.showPlugins(const []);
      await pumpEventQueue();
      expect(c.read(pluginParamsProvider), isEmpty);
      expect(c.read(pluginViewsProvider), isEmpty);
    });
  });
}
