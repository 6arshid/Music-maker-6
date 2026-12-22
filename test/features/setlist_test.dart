import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/setlist/setlist_export.dart';
import 'package:edner_records_6/features/setlist/setlist_model.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/services/project_file.dart';
import 'package:edner_records_6/services/wav_tools.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mm6_setlist_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('setlists are kept, listed, reordered and deleted', () async {
    final store = SetlistStore(tmp.path);
    final s = store.create('Friday show');
    store.save(
      s.copyWith(
        items: const [
          SetlistItem(path: 'C:/a.mm6', notes: 'capo 2'),
          SetlistItem(path: 'C:/b.mm6', pause: 5),
          SetlistItem(path: 'C:/c.mm6'),
        ],
      ),
    );
    store.create('Friday show');
    final lists = await store.list();
    expect(lists.length, 2, reason: 'a second one with the same name gets a file of its own');
    final back = lists.firstWhere((x) => x.items.isNotEmpty);
    expect([for (final i in back.items) i.title], ['a', 'b', 'c']);
    expect(back.items.first.notes, 'capo 2');
    expect(back.items[1].pause, 5);
    expect([for (final i in back.moved(2, 0).items) i.title], ['c', 'a', 'b']);
    store.delete(back);
    expect((await store.list()).length, 1);
  });

  test('a song file tells its tempo and length without being opened', () {
    final path = p.join(tmp.path, 'song.mm6');
    final base = Project.initial();
    final a = base.arrangement
        .withClips([
          const Clip(id: 500, trackId: 1, kind: ClipKind.pattern, start: 0, length: ppq * 4 * 3, patternId: 1),
        ])
        .withChords(const [ChordEvent(id: 501, tick: 0, length: ppq * 4, root: 2, quality: 'm')]);
    saveProjectFileSync(path, base.copyWith(arrangement: a), const SongSettings(tempo: 120));
    final f = peekSongSync(path)!;
    expect(f.tempo, 120);
    expect(f.seconds, closeTo(6, 1e-9), reason: '3 bars of 4/4 at 120 BPM');
    expect(f.key, 'Dm');
    expect(peekSongSync(p.join(tmp.path, 'nothing.mm6')), isNull);
  });

  test('WAV files join with pauses between them', () {
    Float32List ramp(int frames, double v) => Float32List.fromList([for (var i = 0; i < frames * 2; i++) v]);
    final a = p.join(tmp.path, 'a.wav');
    final b = p.join(tmp.path, 'b.wav');
    File(a).writeAsBytesSync(wav24(ramp(100, 0.5), sampleRate: 1000, channels: 2));
    File(b).writeAsBytesSync(wav24(ramp(50, -0.25), sampleRate: 1000, channels: 2));
    final out = p.join(tmp.path, 'all.wav');
    joinWavs([a, b], out, pauses: const [0.02, 9]);
    final pcm = readWav(File(out).readAsBytesSync())!;
    expect(pcm.sampleRate, 1000);
    expect(pcm.channels, 2);
    expect(pcm.samples.length, (100 + 20 + 50) * 2, reason: 'the pause after the last song is left out');
    expect(pcm.samples.first, closeTo(0.5, 1e-6));
    expect(pcm.samples[100 * 2 + 4], 0);
    expect(pcm.samples.last, closeTo(-0.25, 1e-6));
    File(b).writeAsBytesSync(wavFloat(ramp(50, 0), sampleRate: 1000, channels: 2));
    expect(() => joinWavs([a, b], out), throwsFormatException, reason: 'different formats');
  });
}
