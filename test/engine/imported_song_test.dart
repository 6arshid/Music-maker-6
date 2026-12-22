import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/services/import/draft.dart';
import 'package:edner_records_6/services/import/fl_studio.dart';
import 'package:edner_records_6/services/import/lmms.dart';

import '../helpers/foreign_files.dart';
import '../helpers/real_engine.dart';
import '../helpers/wav.dart';

/// Songs of other programs in the real engine: they have to be heard.
void main() {
  final library = builtEngine();
  final skip = library == null ? 'build the app first: no engine library found' : false;

  // The library can only be loaded once.
  late final engine = loadRealEngine(library!);

  Future<WavAudio> play(DraftSong draft) async {
    final dir = Directory.systemTemp.createTempSync('mm6_imported');
    addTearDown(() => dir.deleteSync(recursive: true));
    final (:project, :song) = draft.finish(names: names, find: (_) => null);
    final report = await renderSong(await engine, project, song, '${dir.path}${Platform.pathSeparator}song');
    expect(report.silent, isFalse);
    return WavAudio.read(report.files.single);
  }

  test('an imported beat starts and ends where it did', () async {
    final flp = FlpFile(tempo: 120)
      ..channel(0, name: 'Kick', sample: '%FLStudioFactoryData%/Drums/Kick.wav')
      ..pattern(1, 'Beat', [(0, 0, 60, 0), (96, 0, 60, 0), (192, 0, 60, 0), (288, 0, 60, 0)])
      ..playlist([(384, 384, 20481, 0)]);
    final wav = await play(readFlStudio(flp.take(), folder: ''));
    expect(wav.rmsDb(0, 1.95), lessThan(-80), reason: 'the first bar is empty');
    for (final beat in [2.0, 2.5, 3.0, 3.5]) {
      expect(wav.rmsDb(beat, beat + 0.2), greaterThan(-30), reason: 'a kick at $beat s');
    }
    expect(wav.peak, lessThan(1));
  }, skip: skip);

  test('an imported song plays its parts through its effects', () async {
    final draft = readLmms(lmmsFile(), folder: '');
    draft.clips.removeWhere((c) => c.sampleId != null);
    final wav = await play(draft);
    // A beat of three quarters at 100 BPM, then the bass with its reverb.
    expect(wav.rmsDb(0, 0.3), greaterThan(-30));
    expect(wav.rmsDb(2.4, 3), greaterThan(-50));
    expect(draft.clips.where((c) => c.target != null).single.points.last.value, 0);
  }, skip: skip);

  test('what the clips play is what was placed', () {
    final draft = readLmms(lmmsFile(), folder: '');
    final (:project, song: _) = draft.finish(names: names, find: (_) => null);
    expect({for (final c in project.arrangement.clips) c.kind}, ClipKind.values.toSet());
  });
}
