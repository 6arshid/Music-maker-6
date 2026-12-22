import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/bidi.dart';
import 'package:edner_records_6/model/media.dart';
import 'package:edner_records_6/model/narration_mix.dart';
import 'package:edner_records_6/model/project.dart';

/// Round-trips through real JSON text, as a saved project does.
Object? viaText(Object? j) => jsonDecode(jsonEncode(j));

NarrationTake take(int id, {String text = 'hello', double seconds = 1.5, String? file, int seed = -1}) =>
    NarrationTake(id: id, sampleId: file ?? 'file:C:/n/take-$id.wav', text: text, seconds: seconds, seed: seed);

void main() {
  group('script', () {
    final script = NarrationScript(
      settings: const NarrationSettings(
        language: NarrationLanguage.persian,
        voiceId: 'v1',
        voiceName: 'Voice one',
        speed: 1.25,
        steps: 48,
        seed: 1234567890,
        preset: 'warm',
        split: NarrationSplit.sentences,
        placement: NarrationPlacement.markers,
        gapSecs: 1.5,
      ),
      lines: [
        NarrationLine(
          id: 5,
          text: 'سلام دنیا',
          selected: 7,
          takes: [
            NarrationTake(
              id: 7,
              sampleId: 'file:C:/n/a.wav',
              text: 'سلام دنیا',
              seconds: 1.25,
              seed: 42,
              voiceId: 'v1',
              voiceName: 'Voice one',
              language: NarrationLanguage.persian,
              speed: 1.25,
              steps: 48,
              preset: 'warm',
              service: 'voicestudio',
              route: 'generate',
              created: DateTime.utc(2026, 12, 15, 10, 30),
            ),
            take(8),
          ],
        ),
        const NarrationLine(id: 6, text: 'Second line'),
      ],
    );

    test('JSON keeps settings, lines and takes', () {
      final back = NarrationScript.fromJson(viaText(script.toJson()));
      expect(back, script);
      expect(back.hashCode, script.hashCode);
      expect(back.line(5)!.take!.id, 7);
      expect(back.takes.map((t) => t.id), [7, 8]);
    });

    test('a project keeps its narration; one without it stays as small as before', () {
      final p = const Project().copyWith(narration: script, nextId: 9);
      final back = Project.fromJson((viaText(p.toJson()) as Map).cast<String, Object?>());
      expect(back.narration, script);
      expect(const Project().toJson().containsKey('narration'), isFalse);
      // Files made before narration existed.
      final old = Project.fromJson((viaText(const Project().toJson()) as Map).cast<String, Object?>());
      expect(old.narration, const NarrationScript());
    });

    test('damaged JSON falls back to defaults and drops what cannot be read', () {
      expect(NarrationScript.fromJson('nope'), const NarrationScript());
      final s = NarrationScript.fromJson(
        viaText({
          'settings': {'speed': 99, 'steps': -5, 'seed': -7, 'lang': 'xx', 'preset': '', 'gap': 400, 'split': 3},
          'lines': [
            {'id': 1, 'text': 'a'},
            {'id': 1, 'text': 'same id again'},
            {'text': 'no id'},
            17,
            {
              'id': 2,
              'text': 'b',
              'takes': [
                {'id': 3},
                {'id': 4, 'sample': 'file:x.wav', 'secs': -3, 'speed': 80, 'steps': 900},
              ],
            },
          ],
        }),
      );
      expect(s.settings.speed, NarrationSettings.maxSpeed);
      expect(s.settings.steps, NarrationSettings.minSteps);
      expect(s.settings.seed, -1);
      expect(s.settings.language, NarrationLanguage.auto);
      expect(s.settings.preset, NarrationSettings.defaultPreset);
      expect(s.settings.gapSecs, NarrationSettings.maxGapSecs);
      expect(s.settings.split, NarrationSplit.lines);
      expect(s.lines.map((l) => l.text), ['a', 'b']);
      final t = s.lines[1].takes.single;
      expect((t.id, t.seconds, t.speed, t.steps), (4, 0.0, NarrationSettings.maxSpeed, NarrationSettings.maxSteps));
    });

    test('the defaults are the ones the panel promises', () {
      const s = NarrationSettings();
      expect(s.steps, 32);
      expect(s.preset, 'broadcast');
      expect(s.randomSeed, isTrue);
      expect(s.speed, 1);
    });

    test('the chosen take, else the newest; outdated when the text changed since', () {
      final line = NarrationLine(id: 1, text: 'hello', takes: [take(2), take(3)]);
      expect(line.take!.id, 3);
      expect(line.copyWith(selected: 2).take!.id, 2);
      expect(line.copyWith(selected: 99).take!.id, 3, reason: 'a take that is gone');
      expect(line.outdated, isFalse);
      expect(line.copyWith(text: 'hello!').outdated, isTrue);
      expect(const NarrationLine(id: 1, text: 'x').outdated, isFalse);
    });

    test('updateLine keeps the script when nothing changes', () {
      expect(identical(script.updateLine(5, (l) => l), script), isTrue);
      expect(identical(script.updateLine(99, (l) => l.copyWith(text: 'x')), script), isTrue);
      expect(script.updateLine(6, (l) => l.copyWith(text: 'x')).line(6)!.text, 'x');
    });
  });

  group('splitting pasted text', () {
    test('at line breaks, leaving blank lines out', () {
      expect(splitScript('one\r\n\r\n  two  \rthree\n', NarrationSplit.lines), ['one', 'two', 'three']);
      expect(splitScript(' \n ', NarrationSplit.lines), isEmpty);
    });

    test('at sentence ends, in English and Persian', () {
      expect(splitScript('Hello there. How are you? Fine!\nNew paragraph', NarrationSplit.sentences), [
        'Hello there.',
        'How are you?',
        'Fine!',
        'New paragraph',
      ]);
      expect(splitScript('سلام. حالت چطور است؟ «خوبم!» خداحافظ…', NarrationSplit.sentences), [
        'سلام.',
        'حالت چطور است؟',
        '«خوبم!»',
        'خداحافظ…',
      ]);
    });

    test('a full stop inside a number or a word does not end a sentence', () {
      expect(splitScript('Version 3.5 is out. See example.com now', NarrationSplit.sentences), [
        'Version 3.5 is out.',
        'See example.com now',
      ]);
    });

    test('whole text as one line', () {
      expect(splitScript('  a.\nb.  ', NarrationSplit.whole), ['a.\nb.']);
      expect(splitScript('   ', NarrationSplit.whole), isEmpty);
    });
  });

  group('take files are project media', () {
    final p = const Project().copyWith(
      narration: NarrationScript(
        lines: [
          NarrationLine(id: 1, text: 'a', takes: [take(2), take(3)]),
        ],
      ),
    );

    test('every take is packed into the project file', () {
      expect(p.mediaFiles, {'C:/n/take-2.wav': MediaKind.sample, 'C:/n/take-3.wav': MediaKind.sample});
    });

    test('moved files are followed, also when only takes use them', () {
      final q = p.mapMedia(sample: (id) => id == 'file:C:/n/take-3.wav' ? 'media:take-3.wav' : null, font: (_) => null);
      expect(q.narration.takes.map((t) => t.sampleId), ['file:C:/n/take-2.wav', 'media:take-3.wav']);
      expect(q.narration.lines.single.takes.last.path, isNull, reason: 'not a file on disk');
      expect(identical(q.channels, p.channels), isTrue);
      expect(identical(p.mapMedia(sample: (_) => null, font: (_) => null), p), isTrue);
    });
  });

  test('the narrator mark of a track is saved', () {
    const t = Track(id: 4, name: 'Narrator', insert: 32, narrator: true);
    expect(Track.fromJson((viaText(t.toJson()) as Map).cast<String, Object?>()), t);
    expect(const Track(id: 1, name: 'x').toJson().containsKey('narrator'), isFalse);
  });

  group('clip names', () {
    test('are one line, cut between letters', () {
      expect(narrationClipName('  one\n two  '), 'one two');
      final long = narrationClipName('سلام ' * 20);
      expect(long.runes.length, lessThanOrEqualTo(40));
      expect(long.endsWith('…'), isTrue);
      final emoji = narrationClipName('\u{1F3B5}' * 50, max: 10);
      expect(emoji, '${'\u{1F3B5}' * 9}…');
    });
  });

  group('text direction follows the first strong letter', () {
    const cases = <(String, String)>[
      ('سلام hello', 'rtl'),
      ('hello سلام', 'ltr'),
      ('123 سلام', 'rtl'),
      ('۱۲۳ hello', 'ltr'),
      ('«خوبم»', 'rtl'),
      ('…', 'none'),
      ('', 'none'),
      ('۱۲۳', 'none'),
      ('שלום', 'rtl'),
      ('Привет', 'ltr'),
    ];
    for (final (text, want) in cases) {
      test('"$text" → $want', () => expect(detectTextDirection(text)?.name ?? 'none', want));
    }
  });
}
