import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/hint.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/channel_rack/channel_rack.dart';
import 'package:edner_records_6/features/mixer/mixer_panel.dart';
import 'package:edner_records_6/features/playlist/playlist_painters.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/settings/settings_dialog.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/foreign_files.dart';
import '../helpers/test_app.dart';

const _a = r'C:\Sounds\one.wav';
const _b = r'C:\Sounds\two.wav';

void main() {
  late L10n l;
  late ProviderContainer c;

  Future<void> start(WidgetTester tester, {double scale = 1, double ratio = 1}) async {
    tester.view.physicalSize = const Size(1440, 900) * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await prepareAssets(tester);
    final prefs = await testPrefs(more: {'settings.uiScale': scale});
    await tester.pumpWidget(testApp(prefs, engine: FakeEngineApi()));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(HintBar));
    l = L10n.of(context);
    c = ProviderScope.containerOf(context);
  }

  /// What the runner sends while files are dragged; its answer.
  Future<Object?> send(WidgetTester tester, String method, [List<String>? paths, Offset? at]) async {
    final px = at == null ? null : at * tester.view.devicePixelRatio;
    const codec = StandardMethodCodec();
    final reply = await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'mm6/window',
      codec.encodeMethodCall(MethodCall(method, px == null ? null : {'paths': paths, 'x': px.dx, 'y': px.dy})),
      null,
    );
    await tester.pump();
    await tester.pump();
    return reply == null ? null : codec.decodeEnvelope(reply);
  }

  Offset rackBottom(WidgetTester tester) {
    final rack = tester.getRect(find.byType(ChannelRack));
    return Offset(rack.center.dx, rack.bottom - 12);
  }

  testWidgets('a sound from outside adds a channel, or replaces the sound of a sampler', (tester) async {
    await start(tester);
    final before = c.read(projectProvider).channels;
    expect(await send(tester, 'fileDrag', [_a], rackBottom(tester)), isTrue);
    expect(c.read(hintProvider), l.browserDropAdd);
    await send(tester, 'fileDrop', [_a], rackBottom(tester));
    expect(c.read(hintProvider), isNull);
    expect(c.read(projectProvider).channels, hasLength(before.length + 1));
    expect(c.read(projectProvider).channels.last.sampleId, 'file:$_a');

    final row = tester.getCenter(find.byType(ChannelRow).first);
    expect(await send(tester, 'fileDrag', [_b], row), isTrue);
    expect(c.read(hintProvider), l.browserDropReplace(before.first.name));
    await send(tester, 'fileDrop', [_b], row);
    expect(c.read(projectProvider).channels, hasLength(before.length + 1));
    expect(c.read(projectProvider).channels.first.sampleId, 'file:$_b');
  });

  testWidgets('several sounds add several channels, even over a sampler', (tester) async {
    await start(tester);
    final before = c.read(projectProvider).channels.length;
    final row = tester.getCenter(find.byType(ChannelRow).first);
    expect(await send(tester, 'fileDrag', [_a, _b, r'C:\Sounds\notes.txt'], row), isTrue);
    expect(c.read(hintProvider), l.browserDropAdd);
    await send(tester, 'fileDrop', [_a, _b, r'C:\Sounds\notes.txt'], row);
    final channels = c.read(projectProvider).channels;
    expect(channels.skip(before).map((x) => x.sampleId), ['file:$_a', 'file:$_b']);
  });

  testWidgets('on the Playlist they land under the pointer, one below the other', (tester) async {
    // The place must be right with a scaled interface on a scaled screen.
    await start(tester, scale: 1.2, ratio: 1.5);
    final grid = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PlaylistClipsPainter);
    final box = tester.renderObject<RenderBox>(grid);
    final g = PlaylistGeometry(c.read(playlistProvider));
    final bar = c.read(projectProvider).pattern.lengthTicks;
    final at = box.localToGlobal(Offset(g.x(bar) + 4, g.y(1) + 4));
    expect(await send(tester, 'fileDrag', [_a, _b], at), isTrue);
    expect(c.read(hintProvider), l.browserDropPlace);
    await send(tester, 'fileDrop', [_a, _b], at);
    final a = c.read(projectProvider).arrangement;
    expect(
      [for (final x in a.clips) (x.sampleId, x.start, a.indexOfTrack(x.trackId))],
      [('file:$_a', bar, 1), ('file:$_b', bar, 2)],
    );
  });

  testWidgets('nothing is taken where nothing can be done with it', (tester) async {
    await start(tester);
    final before = c.read(projectProvider);
    expect(await send(tester, 'fileDrag', [_a], tester.getCenter(find.byType(MixerPanel))), isFalse);
    expect(await send(tester, 'fileDrag', [r'C:\notes.txt'], rackBottom(tester)), isFalse);
    expect(await send(tester, 'fileDrag', const [], rackBottom(tester)), isFalse);
    await send(tester, 'fileDrop', [r'C:\notes.txt'], rackBottom(tester));
    expect(c.read(projectProvider), same(before));
    expect(c.read(hintProvider), isNull);
  });

  testWidgets('leaving takes the hint away', (tester) async {
    await start(tester);
    await send(tester, 'fileDrag', [_a], rackBottom(tester));
    expect(c.read(hintProvider), isNotNull);
    await send(tester, 'fileDragLeave');
    expect(c.read(hintProvider), isNull);
    await send(tester, 'fileDrag', [r'C:\Songs\Demo.mm6'], const Offset(5, 5));
    expect(c.read(hintProvider), l.fileDropOpen('Demo'));
    await send(tester, 'fileDragLeave');
    expect(c.read(hintProvider), isNull);
  });

  testWidgets('a ZIP file is a project when there is one in it, else a plugin', (tester) async {
    final dir = Directory.systemTemp.createTempSync('mm6_drop');
    addTearDown(() => dir.deleteSync(recursive: true));
    String zip(String name, String inside) =>
        (File('${dir.path}/$name')..writeAsBytesSync(
              zipOf({
                inside: const [1],
              }),
            ))
            .path;
    await start(tester);
    expect(await send(tester, 'fileDrag', [zip('Tune.zip', 'a/tune.flp')], const Offset(5, 5)), isTrue);
    expect(c.read(hintProvider), l.fileDropOpen('Tune'));
    await send(tester, 'fileDragLeave');
    expect(await send(tester, 'fileDrag', [zip('Room.zip', 'Room.vst3')], const Offset(5, 5)), isTrue);
    expect(c.read(hintProvider), l.fileDropPlugin('Room'));
    await send(tester, 'fileDragLeave');
  });

  testWidgets('a project or a MIDI file can be dropped anywhere, but not behind a dialog', (tester) async {
    await start(tester);
    expect(await send(tester, 'fileDrag', [r'C:\Songs\Demo.mid'], const Offset(5, 5)), isTrue);
    expect(c.read(hintProvider), l.fileDropMidi('Demo'));
    await send(tester, 'fileDragLeave');
    expect(await send(tester, 'fileDrag', [r'C:\Downloads\Room.vst3'], const Offset(5, 5)), isTrue);
    expect(c.read(hintProvider), l.fileDropPlugin('Room'));
    await send(tester, 'fileDragLeave');
    for (final (name, hint) in [
      ('Tune.flm', l.fileDropOpen('Tune')),
      ('Tune.dawproject', l.fileDropOpen('Tune')),
      ('Lead.fst', l.fileDropPreset('Lead')),
      ('Chords.fsc', l.fileDropScore('Chords')),
      ('Tune.cpr', l.fileDropClosed('Tune', 'Cubase')),
      ('Tune.band', l.fileDropClosed('Tune', 'GarageBand')),
    ]) {
      expect(await send(tester, 'fileDrag', ['C:\\Songs\\$name'], const Offset(5, 5)), isTrue, reason: name);
      expect(c.read(hintProvider), hint);
      await send(tester, 'fileDragLeave');
    }

    unawaited(showMm6SettingsDialog(tester.element(find.byType(HintBar))));
    await tester.pumpAndSettle();
    expect(await send(tester, 'fileDrag', [r'C:\Songs\Demo.mm6'], const Offset(5, 5)), isFalse);
    expect(await send(tester, 'fileDrag', [_a], rackBottom(tester)), isFalse);
  });
}
