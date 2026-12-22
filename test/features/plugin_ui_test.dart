// What the user sees of plugins: menus, the window with the parameters and
// the settings.
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dialog.dart';
import 'package:edner_records_6/design/dropdown.dart';
import 'package:edner_records_6/design/knob.dart';
import 'package:edner_records_6/design/ltr_editor.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/mixer/mixer_state.dart';
import 'package:edner_records_6/features/plugins/plugin_library.dart';
import 'package:edner_records_6/features/plugins/plugin_panel.dart';
import 'package:edner_records_6/features/plugins/plugin_settings.dart';
import 'package:edner_records_6/features/plugins/plugin_state.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/features/workspace/windows_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/open_link.dart';
import 'package:edner_records_6/services/plugin_installer.dart';
import 'package:path/path.dart' as p;

import '../helpers/plugins.dart';
import '../helpers/semantics.dart';
import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;
  late BuildContext context;
  late L10n l;
  String? chosenFolder;
  String? chosenFile;
  late List<Uri> opened;
  late Directory temp;

  setUp(() {
    engine = FakeEngineApi()
      ..pluginFiles = twoFiles
      ..pluginParamList = [
        param(1, 'Size', group: 'Space', min: -12, max: 12),
        param(2, 'Mode', group: 'Space', max: 3, stepped: true),
        param(3, 'Freeze', stepped: true),
        param(4, 'Level', readOnly: true, automatable: false),
        param(5, 'Secret', hidden: true),
      ];
    chosenFolder = null;
    chosenFile = null;
    opened = [];
    temp = Directory.systemTemp.createTempSync('mm6_plugin_ui_');
    addTearDown(() => temp.deleteSync(recursive: true));
  });

  Future<void> few(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpShell(WidgetTester tester, {String lang = 'en', bool scan = true}) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    await tester.pumpWidget(
      testApp(
        await testPrefs(lang: lang),
        engine: engine,
        extraOverrides: [
          folderDialogProvider.overrideWithValue(({initialDirectory}) async => chosenFolder),
          openFileDialogProvider.overrideWithValue((kind, {initialDirectory}) async => chosenFile),
          openLinkProvider.overrideWithValue((link) async {
            opened.add(link);
            return true;
          }),
          pluginTargetsProvider.overrideWithValue(PluginTargets(temp.path)),
        ],
      ),
    );
    await settleAll(tester);
    context = tester.element(find.byType(HintBar));
    c = ProviderScope.containerOf(context);
    l = L10n.of(context);
    if (scan) {
      unawaited(c.read(pluginLibraryProvider.notifier).scan());
      await few(tester);
    }
  }

  ProjectNotifier pn() => c.read(projectProvider.notifier);
  Project project() => c.read(projectProvider);

  /// A window with the parameters of a plugin that runs.
  Future<int> openPanel(WidgetTester tester, {PluginStatus status = PluginStatus.ready, String message = ''}) async {
    final id = pn().addPluginEffect(1, 0, roomUse);
    engine.showPlugins([view('fx:$id', status: status, message: message, latency: 480, hasWindow: true)]);
    await few(tester);
    c.read(pluginLinkProvider).showPanel('fx:$id');
    await few(tester);
    return id;
  }

  /// Ends the timers of an open panel.
  Future<void> closeAll(WidgetTester tester) async {
    c.read(windowsProvider.notifier).closeAll();
    await tester.pump(const Duration(seconds: 1));
  }

  Finder knob(String name) => find.byWidgetPredicate((w) => w is Mm6Knob && w.label == name);

  testWidgets('a plugin is put into a slot from its menu', (tester) async {
    await pumpShell(tester);
    c.read(mixerSelectionProvider.notifier).select(1);
    await few(tester);
    await tester.tap(find.byType(EffectSlotRow).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l.plugTitle));
    await tester.tap(find.text(l.plugTitle));
    await tester.pumpAndSettle();
    expect(find.text('Keys — Test House'), findsNothing, reason: 'an instrument is no effect');
    await tester.tap(find.text('Room — Test House'));
    await few(tester);
    final slot = project().mixer[1].slot(0)!;
    expect(slot.plugin, roomUse);
    expect(find.descendant(of: find.byType(EffectSlotRow).first, matching: find.text('Room')), findsOneWidget);
    expect(c.read(windowsProvider), isEmpty, reason: 'it is shown once it runs');

    engine.showPlugins([view('fx:${slot.id}')]);
    await few(tester);
    expect(find.byType(PluginPanel), findsOneWidget);
    await closeAll(tester);
  });

  testWidgets('the parameters are shown by group and turned', (tester) async {
    await pumpShell(tester);
    final id = await openPanel(tester);
    expect(find.text('Space'), findsOneWidget);
    expect(knob('Size'), findsOneWidget);
    expect(find.text('Secret'), findsNothing);
    expect(find.textContaining('480'), findsOneWidget);
    expect(tester.widget<Mm6Knob>(knob('Size')).value, 0.5);
    expect(tester.widget<Mm6Knob>(knob('Size')).bipolar, isTrue);

    final edits = c.read(pluginEditsProvider);
    tester.widget<Mm6Knob>(knob('Size')).onChanged!(0.75);
    await few(tester);
    expect(engine.pluginCalls.last, 'set:fx:$id:1:6.000');
    expect(find.text('6.00'), findsOneWidget, reason: 'in the words of the plugin');
    expect(c.read(pluginEditsProvider), edits + 1);

    // Turned in its own window.
    engine.pluginValueMap['fx:$id']![1] = -12;
    engine.pluginController.add(event('fx:$id', PluginEventKind.manyValues));
    await few(tester);
    expect(tester.widget<Mm6Knob>(knob('Size')).value, 0);

    await tester.tap(find.byWidgetPredicate((w) => w is Mm6Button && (w.semanticLabel ?? '').startsWith('Freeze')));
    await few(tester);
    expect(engine.pluginCalls.last, 'set:fx:$id:3:1.000');
    final choice = tester.widget<Mm6Dropdown<int>>(find.byType(Mm6Dropdown<int>).last);
    expect(choice.options.map((x) => x.$2), ['0.00', '1.00', '2.00', '3.00']);
    choice.onChanged!(2);
    await few(tester);
    expect(engine.pluginCalls.last, 'set:fx:$id:2:2.000');
    expect(tester.takeException(), isNull);
    await closeAll(tester);
  });

  testWidgets('a value is typed in the words of the plugin', (tester) async {
    await pumpShell(tester);
    final id = await openPanel(tester);
    tester.widget<Mm6Knob>(knob('Size')).onType!();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.descendant(of: find.byType(Mm6Dialog), matching: find.byType(EditableText)), '99');
    await tester.tap(find.text(l.dialogOk));
    await few(tester);
    expect(engine.pluginCalls.last, 'set:fx:$id:1:12.000', reason: 'kept within its range');
    await closeAll(tester);
  });

  testWidgets('a parameter gets an automation clip from its menu', (tester) async {
    await pumpShell(tester);
    final id = await openPanel(tester);
    await tester.tap(knob('Size'), buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(l.autoCreateClip));
    await few(tester);
    final clip = project().arrangement.clips.singleWhere((x) => x.isAutomation);
    expect((clip.target, clip.name), (pluginTarget('fx:$id', 1), 'Room · Size'));
    expect(project().pluginUse('fx:$id')!.params, {1: const PluginParamRange('Size', -12, 12)});
    await closeAll(tester);
  });

  testWidgets('many parameters can be searched', (tester) async {
    engine.pluginParamList = [for (var i = 0; i < 3000; i++) param(i, 'P $i', group: 'G ${i ~/ 100}')];
    await pumpShell(tester);
    await openPanel(tester);
    expect(find.byType(Mm6Knob).evaluate().length, lessThan(120), reason: 'only those in view are built');
    final field = find.descendant(of: find.byType(PluginPanel), matching: find.byType(EditableText));
    await tester.enterText(field, 'p 2999');
    await few(tester);
    expect(knob('P 2999'), findsOneWidget);
    await tester.enterText(field, 'nothing like it');
    await few(tester);
    expect(find.text(l.plugNoMatch), findsOneWidget);
    await closeAll(tester);
  });

  testWidgets('a plugin that does not run says why and what can be done', (tester) async {
    await pumpShell(tester);
    final id = await openPanel(tester, status: PluginStatus.missing);
    expect(find.text(l.plugMissing), findsOneWidget);
    expect(find.text(room.path), findsOneWidget);
    await tester.tap(find.text(l.plugTryAgain));
    expect(engine.pluginCalls.last, 'retry:fx:$id');

    engine.showPlugins([view('fx:$id', status: PluginStatus.failed, message: 'No licence')]);
    await few(tester);
    expect(find.textContaining('No licence'), findsOneWidget);

    engine.showPlugins([view('fx:$id', status: PluginStatus.blocked)]);
    await few(tester);
    expect(find.text(l.plugBlocked), findsOneWidget);
    await tester.tap(find.text(l.plugStartAnyway));
    expect(engine.blockedPlugins, isEmpty);
    await closeAll(tester);
  });

  testWidgets('Persian: the window reads from the right, the controls keep their layout', (tester) async {
    await pumpShell(tester, lang: 'fa');
    await openPanel(tester);
    expect(tester.takeException(), isNull);
    expect(Directionality.of(tester.element(find.text(l.plugOpenWindow))), TextDirection.rtl);
    expect(Directionality.of(tester.element(knob('Size'))), TextDirection.ltr);
    expect(find.ancestor(of: knob('Size'), matching: find.byType(LtrEditor)), findsWidgets);
    await closeAll(tester);
  });

  for (final lang in const ['en', 'fa']) {
    testWidgets('everything has a name, at the smallest size too · $lang', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpShell(tester, lang: lang);
      final id = await openPanel(tester);
      expect(spokenProblems(tester), isEmpty);
      c.read(windowsProvider.notifier).reshape(id, (_) => Offset.zero & pluginFxWindowMin);
      await few(tester);
      expect(tester.takeException(), isNull);
      await closeAll(tester);

      final ch = pn().addInstrumentChannel(Instrument.plugin(keysUse), 'Keys');
      engine.showPlugins([view('ch:$ch', ref: keys, name: 'Keys')]);
      await few(tester);
      c.read(pluginLinkProvider).showPanel('ch:$ch');
      await few(tester);
      expect(find.byType(PluginPanel), findsOneWidget);
      expect(spokenProblems(tester), isEmpty);
      c.read(windowsProvider.notifier).reshape(ch, (_) => Offset.zero & pluginChannelWindowMin);
      await few(tester);
      expect(tester.takeException(), isNull);
      await closeAll(tester);

      engine.pluginFiles = {...twoFiles, r'C:\Plugins\Bad.clap': const []};
      c.read(pluginLibraryProvider.notifier).addFolder(r'D:\More');
      await c.read(pluginLibraryProvider.notifier).scan();
      unawaited(showMm6SettingsDialog(context));
      await few(tester);
      await tester.ensureVisible(find.byType(PluginSettings));
      await few(tester);
      expect(spokenProblems(tester), isEmpty);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  }

  testWidgets('the settings look for plugins, also in another folder', (tester) async {
    await pumpShell(tester, scan: false);
    unawaited(showMm6SettingsDialog(context));
    await few(tester);
    await tester.ensureVisible(find.byType(PluginSettings));
    await few(tester);
    Finder inside(String text) => find.descendant(of: find.byType(PluginSettings), matching: find.text(text));
    expect(inside(l.plugNever), findsOneWidget);
    await tester.tap(inside(l.plugScan));
    await few(tester);
    expect(inside(l.plugFound('2')), findsOneWidget);

    engine.pluginFiles = {
      ...twoFiles,
      r'D:\More\Third.clap': [scanned(const PluginRef(format: 'clap', path: '', id: 'third'), 'Third')],
    };
    chosenFolder = r'D:\More';
    await tester.tap(inside(l.plugAddFolder));
    await few(tester);
    expect(inside(l.plugFound('3')), findsOneWidget);
    await tester.ensureVisible(inside(l.plugRemoveFolder));
    await few(tester);
    await tester.tap(inside(l.plugRemoveFolder));
    await few(tester);
    expect(inside(l.plugFound('2')), findsOneWidget);
    expect(inside(r'D:\More'), findsNothing);
  });

  testWidgets('a plugin is installed from the settings; an installer is only started when allowed', (tester) async {
    await pumpShell(tester, scan: false);
    unawaited(showMm6SettingsDialog(context));
    await few(tester);
    await tester.ensureVisible(find.text(l.plugInstallPick));
    await few(tester);
    Future<void> pick(String path) async {
      chosenFile = path;
      await tester.tap(find.text(l.plugInstallPick));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    final file = File(p.join(temp.path, 'Third.clap'))..writeAsStringSync('x');
    engine.pluginsOnDisk = {
      'Third.clap': [scanned(const PluginRef(format: 'clap', path: '', id: 'third'), 'Third')],
    };
    await pick(file.path);
    expect(File(p.join(temp.path, 'CLAP', 'Third.clap')).existsSync(), isTrue);
    expect(c.read(appNoticeProvider)?.text, contains('Third'));
    expect(find.text(l.plugFound('2')), findsOneWidget, reason: 'looked for right away');

    engine.pluginsOnDisk = {};
    await pick(file.path);
    expect(find.textContaining('Third.clap'), findsOneWidget, reason: 'says what is wrong');
    await tester.tap(find.text(l.dialogOk));
    await few(tester);

    await pick(r'C:\Downloads\Setup.exe');
    expect(opened, isEmpty);
    await tester.tap(find.text(l.plugInstallerStart));
    await few(tester);
    expect(opened.single.toFilePath(windows: true), r'C:\Downloads\Setup.exe');
    expect(c.read(appNoticeProvider)?.text, l.plugInstallerRunning);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the menu looks for plugins when none are known', (tester) async {
    await pumpShell(tester, scan: false);
    c.read(mixerSelectionProvider.notifier).select(1);
    await few(tester);
    await tester.tap(find.byType(EffectSlotRow).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l.plugTitle));
    await tester.tap(find.text(l.plugTitle));
    await tester.pumpAndSettle();
    expect(find.text(l.plugNever), findsOneWidget);
    await tester.tap(find.text(l.plugMenuScan));
    await few(tester);
    expect(c.read(appNoticeProvider)?.text, l.plugFound('2'));
    await tester.pump(const Duration(seconds: 10));
  });
}
