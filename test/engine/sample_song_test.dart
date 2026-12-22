import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/l10n/app_localizations_en.dart';
import 'package:edner_records_6/l10n/app_localizations_fa.dart';
import 'package:edner_records_6/model/project.dart';

import '../helpers/real_engine.dart';
import '../helpers/wav.dart';

void main() {
  final songs = {
    for (final l in <L10n>[L10nEn(), L10nFa()]) l.localeName: builtinTemplate(BuiltinTemplate.song, l),
  };
  final (:project, :song) = songs['en']!;

  group('the sample song', () {
    test('shows what the app can do', () {
      expect(song.songMode, isTrue);
      expect(project.patterns.length, greaterThanOrEqualTo(8));
      expect(project.channels.map((c) => c.instrument.kind).toSet(), hasLength(3), reason: 'samples and both synths');
      expect(project.arrangement.markers, hasLength(6));
      expect(project.arrangement.clips.where((c) => c.isAutomation), isNotEmpty);
      final routes = [for (final x in project.mixer.inserts) ...x.routes];
      expect(routes.where((r) => r.sidechain), hasLength(2));
      expect(routes.where((r) => !r.sidechain && r.to != masterInsert).length, greaterThan(5), reason: 'sends');
    });

    test('uses sounds of the engine only', () {
      for (final c in project.channels) {
        expect(c.sampleId ?? 'builtin:', startsWith('builtin:'), reason: c.name);
      }
      expect(project.arrangement.clips.where((c) => c.isAudio), isEmpty);
    });

    test('every pattern is placed, every note is inside its pattern, every value in its range', () {
      final placed = {for (final c in project.arrangement.clips) c.patternId};
      for (final p in project.patterns) {
        expect(placed, contains(p.id), reason: p.name);
        for (final MapEntry(key: channel, value: notes) in p.notes.entries) {
          expect(project.channelById(channel), isNotNull);
          for (final n in notes) {
            expect(n.start, lessThan(p.lengthTicks), reason: p.name);
            expect(n.end, lessThanOrEqualTo(p.lengthTicks), reason: '${p.name} at ${n.start}');
            expect(n.velocity, inInclusiveRange(0, 1));
          }
        }
      }
      for (final x in project.mixer.inserts) {
        for (final fx in x.slots.nonNulls) {
          for (final (i, spec) in fx.spec.params.indexed) {
            expect(fx.v(i), inInclusiveRange(spec.min, spec.max), reason: '${fx.spec.name} ${spec.key}');
          }
        }
      }
    });

    test('is the same music in both languages, with names in each', () {
      final fa = songs['fa']!.project;
      List<Object?> music(Project p) => [for (final x in p.patterns) x.toJson()..remove('name')];
      expect(music(fa), music(project));
      final persian = RegExp('[؀-ۿ]');
      for (final name in [
        for (final c in fa.channels) c.name,
        for (final x in fa.patterns) x.name,
        for (final t in fa.arrangement.tracks) t.name,
        for (final m in fa.arrangement.markers) m.name,
      ]) {
        expect(name, matches(persian));
      }
    });

    final library = builtEngine();
    test('sounds as it should in the real engine', () async {
      final engine = await loadRealEngine(library!);
      final dir = Directory.systemTemp.createTempSync('mm6_song');
      addTearDown(() => dir.deleteSync(recursive: true));
      final report = await renderSong(engine, project, song, '${dir.path}${Platform.pathSeparator}song');
      expect(report.silent, isFalse);
      expect(report.clipped, isFalse);
      expect(report.peakDb, inInclusiveRange(-4, -0.9));
      expect(report.seconds, inInclusiveRange(80, 90));

      final wav = WavAudio.read(report.files.single);
      expect(wav.peak, lessThan(1));
      double rms(double bar, double end) => wav.rmsDb(bar * 4 * 60 / song.tempo, end * 4 * 60 / song.tempo);

      final intro = rms(0, 4), theme = rms(12, 20), rest = rms(20, 23), finale = rms(24, 32);
      expect(finale, inInclusiveRange(-20, -11), reason: 'loud enough, with room left');
      expect(theme - intro, greaterThan(3), reason: 'it builds up');
      expect(theme - rest, greaterThan(3), reason: 'and rests before the finale');
      // Every bar has something to say.
      for (var bar = 0.0; bar < 35; bar++) {
        expect(rms(bar, bar + 1), greaterThan(-45), reason: 'bar ${bar + 1}');
      }
    }, skip: library == null ? 'build the app first: no engine library found' : false);
  });
}
