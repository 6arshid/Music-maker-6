import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/media.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/services/project_file.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late String media;

  String file(String rel, List<int> bytes) {
    final f = File(p.join(tmp.path, rel))..createSync(recursive: true);
    f.writeAsBytesSync(bytes);
    return f.path;
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mm6_project_file_');
    media = p.join(tmp.path, 'cache', 'Media');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Project sampleProject() {
    final kick = file('samples/kick.wav', List.filled(300, 1));
    final loopA = file('samples/a/loop.wav', List.filled(200, 2));
    final loopB = file('samples/b/loop.wav', List.filled(100, 3));
    final snare = file('samples/snare.flac', [9, 8, 7]);
    final font = file('fonts/Piano.sf2', List.filled(50, 4));
    final base = Project.initial();
    return base.copyWith(
      channels: [
        ...base.channels,
        Channel(id: 50, name: 'Kick', sampleId: '$fileScheme$kick'),
        Channel(id: 51, name: 'Loop A', sampleId: '$fileScheme$loopA'),
        Channel(
          id: 52,
          name: 'Kit',
          instrument: Instrument.kit([
            KitPad(sampleId: '$fileScheme$snare'),
            const KitPad(sampleId: 'builtin:clap'),
            KitPad(sampleId: '$fileScheme${p.join(tmp.path, 'gone', 'lost.wav')}'),
          ]),
        ),
        Channel(id: 53, name: 'Piano', instrument: Instrument.soundFont(font, preset: 3)),
      ],
      arrangement: base.arrangement.copyWith(
        clips: [
          Clip(
            id: 60,
            trackId: base.arrangement.tracks.first.id,
            kind: ClipKind.audio,
            start: 0,
            length: 3840,
            sampleId: '$fileScheme$loopB',
          ),
        ],
      ),
      nextId: 70,
    );
  }

  test('media files and mapping cover channels, pads, clips and SoundFonts', () {
    final project = sampleProject();
    final files = project.mediaFiles;
    expect(files.length, 6);
    expect(files.values.where((k) => k == MediaKind.soundFont).length, 1);
    expect(identical(project.mapMedia(sample: (_) => null, font: (_) => null), project), isTrue);
    final upper = project.mapMedia(sample: (id) => id.toUpperCase(), font: (f) => 'X');
    expect(upper.channels.first.sampleId, 'builtin:kick', reason: 'built-ins are not media');
    expect(upper.channels.firstWhere((c) => c.id == 53).instrument.fontPath, 'X');
    expect(upper.arrangement.clips.single.sampleId, startsWith('FILE:'));
  });

  test('an amp model goes into the project file and comes back with it', () {
    final model = file('amps/Plexi.nam', utf8.encode('{"version":"0.5.4"}'));
    final base = Project.initial();
    final amp = EffectSlot.create(base.nextId, FxKind.kiln).withFile(model);
    final project = base.copyWith(
      mixer: base.mixer.update(1, (x) => x.withSlot(0, amp)),
      nextId: base.nextId + 1,
    );
    expect(project.mediaFiles, {model: MediaKind.ampModel});
    final path = p.join(tmp.path, 'amp.mm6');
    expect(saveProjectFileSync(path, project, const SongSettings()).embedded, 1);
    // The model moves away: the project still has it.
    File(model).deleteSync();
    final opened = openProjectFileSync(path, mediaDir: media);
    final back = opened.project.mixer.effect(amp.id)!.file!;
    expect(back, isNot(model));
    expect(p.basename(back), 'Plexi.nam');
    expect(File(back).readAsStringSync(), '{"version":"0.5.4"}');
    expect(opened.missing, isEmpty);
  });

  test('a saved project opens with its files extracted and the same content', () async {
    final project = sampleProject();
    const song = SongSettings(tempo: 97.5, beatsPerBar: 3, beatUnit: 8, songMode: true);
    final path = p.join(tmp.path, 'out', 'My song.mm6');
    final saved = saveProjectFileSync(path, project, song, app: '1.0.0+1');
    expect(saved.embedded, 5);
    expect(saved.missing.single, endsWith('lost.wav'));
    expect(File('$path.saving').existsSync(), isFalse);

    final opened = openProjectFileSync(path, mediaDir: media);
    expect(opened.song, song);
    expect(opened.app, '1.0.0+1');
    expect(opened.missing.single, endsWith('lost.wav'));
    // Every embedded file now lives in the media cache with the same bytes.
    final files = opened.project.mediaFiles.keys.where((f) => !f.endsWith('lost.wav')).toList();
    expect(files, hasLength(5));
    for (final f in files) {
      expect(p.isWithin(media, f), isTrue, reason: f);
    }
    final original = project.mediaFiles.keys.toList();
    for (final name in ['kick.wav', 'snare.flac', 'Piano.sf2']) {
      final a = original.firstWhere((f) => p.basename(f) == name);
      final b = files.firstWhere((f) => p.basename(f) == name);
      expect(File(b).readAsBytesSync(), File(a).readAsBytesSync(), reason: name);
    }
    // Two different files with the same name both survive.
    final loops = files.where((f) => p.basename(f) == 'loop.wav').toList();
    expect(loops, hasLength(2));
    expect(loops.map((f) => File(f).lengthSync()).toSet(), {200, 100});
    // Apart from the paths, the project is the same.
    String strip(Project x) =>
        jsonEncode(x.mapMedia(sample: (id) => id.startsWith(fileScheme) ? 'F' : null, font: (_) => 'F').toJson());
    expect(strip(opened.project), strip(project));
    expect(opened.project.channels.firstWhere((c) => c.id == 53).instrument.preset, 3);
  });

  test('reopening reuses extracted files; saving again replaces the file', () async {
    final project = sampleProject();
    final path = p.join(tmp.path, 'song.mm6');
    saveProjectFileSync(path, project, const SongSettings());
    final first = openProjectFileSync(path, mediaDir: media);
    final kick = first.project.mediaFiles.keys.firstWhere((f) => f.endsWith('kick.wav'));
    final stamp = File(kick).lastModifiedSync();
    final again = openProjectFileSync(path, mediaDir: media);
    expect(again.project.mediaFiles.keys, contains(kick));
    expect(File(kick).lastModifiedSync(), stamp);

    // Save the opened project (now pointing at the cache) over the old file.
    saveProjectFileSync(path, again.project, const SongSettings(tempo: 140));
    final third = openProjectFileSync(path, mediaDir: media);
    expect(third.song.tempo, 140);
    expect(third.project.mediaFiles.keys, contains(kick));
  });

  test('the archive holds a readable project.json and the media table', () {
    final path = p.join(tmp.path, 'x.mm6');
    saveProjectFileSync(path, sampleProject(), const SongSettings());
    final input = InputFileStream(path);
    final archive = ZipDecoder().decodeStream(input);
    final doc = jsonDecode(utf8.decode(archive.findFile(projectEntry)!.content)) as Map<String, Object?>;
    input.closeSync();
    expect(doc['format'], projectFormat);
    expect(doc['version'], projectFormatVersion);
    final names = [for (final m in doc['media']! as List) (m as Map)['name']];
    expect(names, containsAll(['audio/kick.wav', 'audio/loop.wav', 'audio/loop (2).wav', 'soundfonts/Piano.sf2']));
    expect(jsonEncode(doc['project']), contains('media:audio/kick.wav'));
    expect(jsonEncode(doc['project']), isNot(contains(tmp.path.replaceAll(r'\', r'\\') + r'\\samples')));
  });

  test('bad files are refused with the reason', () {
    expect(
      () => openProjectFileSync(p.join(tmp.path, 'none.mm6'), mediaDir: media),
      throwsA(isA<ProjectFileException>().having((e) => e.error, 'error', ProjectFileError.notFound)),
    );
    final junk = file('junk.mm6', utf8.encode('not a zip at all'));
    expect(
      () => openProjectFileSync(junk, mediaDir: media),
      throwsA(isA<ProjectFileException>().having((e) => e.error, 'error', ProjectFileError.unreadable)),
    );
    final other = p.join(tmp.path, 'other.mm6');
    final enc = ZipFileEncoder()..create(other);
    enc.addArchiveFile(ArchiveFile.string('readme.txt', 'hello'));
    enc.closeSync();
    expect(
      () => openProjectFileSync(other, mediaDir: media),
      throwsA(isA<ProjectFileException>().having((e) => e.error, 'error', ProjectFileError.notAProject)),
    );
    final future = p.join(tmp.path, 'future.mm6');
    final enc2 = ZipFileEncoder()..create(future);
    enc2.addArchiveFile(
      ArchiveFile.string(projectEntry, jsonEncode({'format': projectFormat, 'version': 99, 'project': {}})),
    );
    enc2.closeSync();
    expect(
      () => openProjectFileSync(future, mediaDir: media),
      throwsA(isA<ProjectFileException>().having((e) => e.error, 'error', ProjectFileError.newerVersion)),
    );
  });

  test('a failed save keeps the previous file', () {
    final path = p.join(tmp.path, 'keep.mm6');
    saveProjectFileSync(path, Project.initial(), const SongSettings(tempo: 111));
    // A folder where the temporary file must go makes the write fail.
    Directory('$path.saving').createSync();
    expect(
      () => saveProjectFileSync(path, Project.initial(), const SongSettings(tempo: 150)),
      throwsA(isA<ProjectFileException>().having((e) => e.error, 'error', ProjectFileError.writeFailed)),
    );
    expect(openProjectFileSync(path, mediaDir: media).song.tempo, 111);
  });

  test('song settings are validated', () {
    expect(SongSettings.fromJson(null), const SongSettings());
    final s = SongSettings.fromJson({'tempo': 9999, 'beatsPerBar': 40, 'beatUnit': 7, 'songMode': 'yes'});
    expect(s.tempo, 400);
    expect(s.beatsPerBar, 16);
    expect(s.beatUnit, 4);
    expect(s.songMode, isFalse);
    expect(SongSettings.fromJson(const SongSettings(tempo: 88.25, songMode: true).toJson()).tempo, 88.25);
  });

  test('the async API runs the same code off the UI isolate', () async {
    final path = p.join(tmp.path, 'async.mm6');
    final saved = await saveProjectFile(path, sampleProject(), const SongSettings(tempo: 101));
    expect(saved.embedded, 5);
    final opened = await openProjectFile(path, mediaDir: media);
    expect(opened.song.tempo, 101);
  });
}
