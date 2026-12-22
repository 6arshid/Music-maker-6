import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/song_settings.dart';
import 'package:edner_records_6/services/export/dawproject_writer.dart';
import 'package:edner_records_6/services/import/dawproject.dart';
import 'package:edner_records_6/services/import/samples.dart';
import 'package:path/path.dart' as p;

import '../helpers/foreign_files.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mm6_dawx'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a song goes out as DAWproject and comes back the same', () {
    final wav = (File(p.join(dir.path, 'loop.wav'))..writeAsBytesSync(wavOf(2))).path;
    final base = Project.initial();
    final ch = base.channels.first;
    final pattern = base.pattern.withNotes(ch.id, const [
      Note(start: 0, length: ppq ~/ 4, key: 60, velocity: 0.9),
      Note(start: ppq * 2, length: ppq, key: 64, velocity: 0.5),
    ]);
    final tracks = base.arrangement.tracks;
    final a = base.arrangement
        .withClips([
          Clip(
            id: 800,
            trackId: tracks[0].id,
            kind: ClipKind.pattern,
            start: ppq * 4,
            length: ppq * 8,
            patternId: pattern.id,
          ),
          Clip(
            id: 801,
            trackId: tracks[1].id,
            kind: ClipKind.audio,
            start: 0,
            length: ppq * 2,
            sampleId: 'file:$wav',
            name: 'Loop',
            sourceOffset: 0.5,
            fadeIn: ppq ~/ 2,
          ),
        ])
        .withMarkers(const [Marker(id: 900, tick: ppq * 4, name: 'Verse')]);
    final project = base.copyWith(
      patterns: [pattern, ...base.patterns.skip(1)],
      arrangement: a,
      channels: [
        ch.copyWith(params: ch.params.copyWith(pan: -0.5, volume: 0.4)),
        ...base.channels.skip(1),
      ],
    );
    final out = p.join(dir.path, 'out.dawproject');
    final report = writeDawProject(out, project, const SongSettings(tempo: 100, beatsPerBar: 3), title: 'Song');
    expect(report.embedded, 1);
    expect(report.missing, isEmpty);
    expect(report.notes, contains('instruments'));

    final draft = readDawProject(out, mediaDir: p.join(dir.path, 'media'));
    draft.fit({for (final id in draft.unmeasured) id: ?secondsOf(id)});
    final made = draft.finish(names: names, find: (_) => null);
    expect((made.song.tempo, made.song.beatsPerBar), (100, 3));
    final back = made.project;
    final lead = back.channels.firstWhere((c) => c.name == ch.name);
    expect(back.mixer[lead.params.insert].pan, closeTo(-0.5, 1e-6));
    final pclip = back.arrangement.clips.firstWhere(
      (c) => c.isPattern && (back.patternById(c.patternId)?.notesOf(lead.id).isNotEmpty ?? false),
    );
    expect((pclip.start, pclip.length), (ppq * 4, ppq * 8));
    final notes = back.patternById(pclip.patternId)!.notesOf(lead.id);
    expect([for (final n in notes) (n.start, n.key)], [(0, 60), (ppq * 2, 64)]);
    expect(notes.first.velocity, closeTo(0.9, 1e-6));
    final audio = back.arrangement.clips.firstWhere((c) => c.isAudio);
    expect((audio.start, audio.length), (0, ppq * 2));
    expect(audio.sourceOffset, closeTo(0.5, 1e-6));
    expect(audio.fadeIn, ppq ~/ 2);
    expect(File(audio.sampleId!.substring(5)).existsSync(), isTrue);
    expect(back.arrangement.markers.single.name, 'Verse');
  });
}
