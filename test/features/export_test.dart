import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/icon.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/project/export_dialog.dart';
import 'package:edner_records_6/features/project/export_options.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/model/song_settings.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/reveal.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_app.dart';

ExportStatus status(
  ExportPhase phase, {
  double progress = 0,
  List<String> files = const [],
  double seconds = 0,
  double peakDb = 0,
  double gainDb = 0,
  bool clipped = false,
  List<String> skippedPlugins = const [],
  String? error,
}) => ExportStatus(
  phase: phase,
  progress: progress,
  error: error,
  files: files,
  seconds: seconds,
  peakDb: peakDb,
  gainDb: gainDb,
  clipped: clipped,
  silent: false,
  skippedPlugins: skippedPlugins,
);

void main() {
  group('export plan', () {
    const song = SongSettings(tempo: 120, beatsPerBar: 4, beatUnit: 4, songMode: true);

    Clip patternClip(int id, int track, int start, int length) =>
        Clip(id: id, trackId: track, kind: ClipKind.pattern, start: start, length: length, patternId: 1);

    test('the song ends on a whole bar; ranges and lengths follow', () {
      var project = const Project();
      expect(songEndTicks(project, song), 0);
      expect(songHasClips(project), isFalse);
      project = project.copyWith(
        arrangement: Arrangement(
          tracks: const [Track(id: 1, name: 'T')],
          clips: [patternClip(2, 1, 0, 5000)],
          loopStart: 3840,
          loopEnd: 7680,
        ),
      );
      expect(songHasClips(project), isTrue);
      expect(songEndTicks(project, song), 7680);
      expect(rangeTicks(project, song, ExportRange.song), (0, 7680));
      expect(rangeTicks(project, song, ExportRange.loop), (3840, 7680));
      expect(rangeTicks(project, song, ExportRange.pattern), (0, 3840));
      // Two bars at 120 BPM; a pattern bar played four times.
      expect(exportSeconds(project, song, ExportRange.song, 1), closeTo(4, 1e-9));
      expect(exportSeconds(project, song, ExportRange.pattern, 4), closeTo(8, 1e-9));
      const waltz = SongSettings(tempo: 120, beatsPerBar: 3, beatUnit: 4, songMode: true);
      expect(songEndTicks(project, waltz), 5760);
    });

    test('stems come from inserts in use and what they feed', () {
      var mixer = const Mixer();
      // Insert 3 sends to a return on 7; insert 1 only sidechains 2.
      mixer = mixer.update(3, (x) => x.copyWith(routes: const [MixerRoute(to: 0), MixerRoute(to: 7, level: 0.3)]));
      mixer = mixer.update(1, (x) => x.copyWith(routes: const [MixerRoute(to: 0), MixerRoute(to: 2, sidechain: true)]));
      final project = Project(
        channels: [
          const Channel(id: 1, name: 'Kick', params: ChannelParams(insert: 1)),
          const Channel(id: 2, name: 'Keys', params: ChannelParams(insert: 3)),
          const Channel(id: 3, name: 'Dry'),
        ],
        arrangement: const Arrangement(
          tracks: [
            Track(id: 10, name: 'Vox', insert: 5),
            Track(id: 11, name: 'Empty', insert: 9),
          ],
          clips: [Clip(id: 20, trackId: 10, kind: ClipKind.audio, start: 0, length: 960, sampleId: 'file:a.wav')],
        ),
        mixer: mixer,
      );
      expect(usedInserts(project), [1, 3, 5, 7]);
      expect(stemBase(p.join('out', 'Song'), 3, 'Keys: left'), p.join('out', 'Song - 03 Keys_ left'));
    });

    test('options survive a round trip and reject nonsense', () {
      const o = ExportOptions(
        wav: false,
        flac: true,
        flacBits: 24,
        mp3: true,
        mp3Kbps: 256,
        sampleRate: 48000,
        normalize: true,
        tail: false,
        stems: true,
        loops: 4,
        folder: 'C:/x',
      );
      expect(ExportOptions.fromJson(jsonDecode(jsonEncode(o.toJson())) as Map<String, Object?>), o);
      expect(o.formats(mp3Available: true), [ExportFormat.flac24, ExportFormat.mp3]);
      expect(o.formats(mp3Available: false), [ExportFormat.flac24]);
      final bad = ExportOptions.fromJson({'wavBits': 20, 'sampleRate': 22050, 'loops': 3, 'tail': 'yes', 'folder': ''});
      expect(bad, const ExportOptions());
      expect(const ExportOptions(wavBits: 32).formats(mp3Available: false), [ExportFormat.wav32F]);
    });
  });

  group('export dialog', () {
    late L10n l;
    late ProviderContainer c;
    late FakeEngineApi engine;
    late Directory out;
    final revealed = <String>[];

    Future<void> pumpShell(WidgetTester tester, {String? ffmpeg}) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      engine = FakeEngineApi()..ffmpeg = ffmpeg;
      revealed.clear();
      out = Directory.systemTemp.createTempSync('mm6_export_ui');
      addTearDown(() => out.deleteSync(recursive: true));
      await prepareAssets(tester);
      final prefs = await testPrefs();
      await prefs.setString(ExportOptionsNotifier.key, jsonEncode({'folder': out.path}));
      await tester.pumpWidget(
        testApp(
          prefs,
          engine: engine,
          extraOverrides: [
            folderDialogProvider.overrideWithValue(({initialDirectory}) async => out.path),
            revealFileProvider.overrideWithValue((path) async => revealed.add(path)),
          ],
        ),
      );
      await settleAll(tester);
      final ctx = tester.element(find.byType(HintBar));
      l = L10n.of(ctx);
      c = ProviderScope.containerOf(ctx);
    }

    Future<void> openDialog(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(ExportDialog), findsOneWidget);
    }

    Future<void> poll(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    }

    testWidgets('Ctrl+R exports the pattern with the chosen formats', (tester) async {
      await pumpShell(tester);
      await openDialog(tester);
      await tester.tap(find.text('FLAC'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();

      expect(engine.exportJobs, hasLength(1));
      final job = engine.exportJobs.single;
      expect(job.songMode, isFalse, reason: 'the playlist is empty');
      expect(job.loops, 1);
      expect(job.formats, [ExportFormat.wav24, ExportFormat.flac16]);
      expect(job.sampleRate, 44100);
      expect(job.tail, isTrue);
      expect(job.normalize, isFalse);
      expect(job.stems, isEmpty);
      expect(job.ffmpeg, isNull);
      expect(job.mixPath, p.join(out.path, l.docUntitled));
      expect(c.read(exportOptionsProvider).flac, isTrue);

      engine.exportStatusValue = status(ExportPhase.encoding, progress: 0.95);
      await poll(tester);
      expect(find.text(l.exportEncoding), findsOneWidget);
      expect(find.text('95%'), findsOneWidget);

      final files = [p.join(out.path, '${l.docUntitled}.wav'), p.join(out.path, '${l.docUntitled}.flac')];
      engine.exportStatusValue = status(
        ExportPhase.done,
        progress: 1,
        files: files,
        seconds: 2,
        peakDb: -0.1,
        gainDb: 3.2,
      );
      await poll(tester);
      expect(find.text(l.exportDone), findsOneWidget);
      expect(find.text(l.exportDoneSummary('2', '0:02', '−0.1')), findsOneWidget);
      expect(find.text('${l.docUntitled}.flac'), findsOneWidget);
      expect(c.read(appNoticeProvider)?.text, l.exportNotice('${l.docUntitled}.wav'));
      await tester.tap(find.text(l.exportShowFolder));
      await tester.pumpAndSettle();
      expect(revealed, [files.first]);
      await tester.tap(find.text(l.exportClose).last);
      await tester.pumpAndSettle();
      expect(find.byType(ExportDialog), findsNothing);
    });

    testWidgets('says which plug-ins did not take part', (tester) async {
      await pumpShell(tester);
      await openDialog(tester);
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      final file = p.join(out.path, '${l.docUntitled}.wav');
      engine.exportStatusValue = status(ExportPhase.done, files: [file], seconds: 2, skippedPlugins: ['Room', 'Keys']);
      await poll(tester);
      expect(find.textContaining('Room'), findsOneWidget);
      expect(find.textContaining('Keys'), findsOneWidget);
      await tester.tap(find.text(l.exportClose).last);
      await tester.pumpAndSettle();
    });

    testWidgets('closing while rendering cancels the export', (tester) async {
      await pumpShell(tester);
      await openDialog(tester);
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      expect(find.text(l.exportRendering), findsOneWidget);
      // The close button cannot just drop the dialog: it cancels.
      await tester.tap(
        find.descendant(
          of: find.byType(ExportDialog),
          matching: find.byWidgetPredicate((w) => w is Mm6Button && w.icon == Mm6Icons.close),
        ),
      );
      await tester.pump();
      expect(engine.exportCancels, 1);
      expect(find.byType(ExportDialog), findsOneWidget);
      engine.exportStatusValue = status(ExportPhase.cancelled);
      await poll(tester);
      await tester.pumpAndSettle();
      expect(find.byType(ExportDialog), findsNothing);
      expect(c.read(appNoticeProvider)?.text, l.exportCancelled);
    });

    testWidgets('existing files are only replaced after asking', (tester) async {
      await pumpShell(tester);
      File(p.join(out.path, '${l.docUntitled}.wav')).writeAsStringSync('old');
      await openDialog(tester);
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      expect(find.text(l.exportReplaceMessage('${l.docUntitled}.wav')), findsOneWidget);
      await tester.tap(find.text(l.dialogCancel).last);
      await tester.pumpAndSettle();
      expect(engine.exportJobs, isEmpty);
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.docReplace));
      await tester.pumpAndSettle();
      expect(engine.exportJobs, hasLength(1));
      engine.exportStatusValue = status(ExportPhase.failed, error: 'disk full');
      await poll(tester);
      expect(find.text(l.exportFailed('disk full')), findsOneWidget);
      await tester.tap(find.text(l.exportClose).last);
      await tester.pumpAndSettle();
      expect(find.byType(ExportDialog), findsNothing);
    });

    testWidgets('MP3 needs ffmpeg', (tester) async {
      await pumpShell(tester);
      await openDialog(tester);
      expect(find.text(l.exportMp3Missing), findsOneWidget);
      await tester.tap(find.text('MP3'));
      await tester.pumpAndSettle();
      expect(c.read(exportOptionsProvider).mp3, isFalse);
      await tester.tap(find.text(l.dialogCancel));
      await tester.pumpAndSettle();
      expect(find.byType(ExportDialog), findsNothing);
    });

    testWidgets('MP3 through ffmpeg when it is installed', (tester) async {
      await pumpShell(tester, ffmpeg: 'C:/tools/ffmpeg.exe');
      await openDialog(tester);
      await tester.tap(find.text('MP3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.exportKbps('256')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      final job = engine.exportJobs.single;
      expect(job.formats, [ExportFormat.wav24, ExportFormat.mp3]);
      expect(job.mp3Kbps, 256);
      expect(job.ffmpeg, 'C:/tools/ffmpeg.exe');
      engine.exportStatusValue = status(ExportPhase.done, files: const []);
      await poll(tester);
      await tester.tap(find.text(l.exportClose).last);
      await tester.pumpAndSettle();
    });

    testWidgets('the song, its loop range and stems', (tester) async {
      await pumpShell(tester);
      final pn = c.read(projectProvider.notifier);
      final project = c.read(projectProvider);
      final kick = project.channels.first.id;
      pn.setParams(kick, (x) => x.copyWith(insert: 2));
      final patternId = project.pattern.id;
      pn.addClips(
        [Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: 0, length: 3 * 3840, patternId: patternId)],
        const [0],
      );
      pn.setLoopRange(3840, 7680);
      c.read(exportOptionsProvider.notifier).set(c.read(exportOptionsProvider).copyWith(stems: true));
      await openDialog(tester);
      // Song mode is off, but the playlist has clips: pick the song.
      await tester.tap(find.text(l.exportWholeSong));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      var job = engine.exportJobs.last;
      expect(job.songMode, isTrue);
      expect((job.startTicks, job.endTicks), (0.0, 3 * 3840.0));
      final inserts = usedInserts(c.read(projectProvider));
      expect(job.stems.map((s) => s.insert), inserts);
      expect(inserts, contains(2));
      final stem2 = job.stems.firstWhere((s) => s.insert == 2);
      expect(stem2.path, p.join(out.path, '${l.docUntitled} - 02 ${l.mixInsertN('2')}'));
      engine.exportStatusValue = status(ExportPhase.done, files: const []);
      await poll(tester);
      await tester.tap(find.text(l.exportClose).last);
      await tester.pumpAndSettle();

      await openDialog(tester);
      await tester.tap(find.text(l.exportLoopRange));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.exportStart));
      await tester.pumpAndSettle();
      job = engine.exportJobs.last;
      expect((job.startTicks, job.endTicks), (3840.0, 7680.0));
      engine.exportStatusValue = status(ExportPhase.done, files: const []);
      await poll(tester);
      await tester.tap(find.text(l.exportClose).last);
      await tester.pumpAndSettle();
    });
  });
}
