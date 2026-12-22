import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/services/import/draft.dart';
import 'package:edner_records_6/services/import/equivalents.dart';
import 'package:edner_records_6/services/import/plugin_state.dart';
import 'package:edner_records_6/services/import/xml.dart';

import '../../helpers/foreign_files.dart';

void main() {
  Project finish(DraftSong s, {PluginUse? Function(DraftPlugin)? find}) =>
      s.finish(names: names, find: find ?? (_) => null).project;

  test('more inserts than there are get joined, without losing level', () {
    final s = DraftSong('');
    for (var i = 0; i < 40; i++) {
      final insert = DraftInsert('In $i')
        ..gain = 0.25
        ..routes = [DraftRoute(s.master)];
      s.inserts.add(insert);
      s.channels.add(DraftChannel('Ch $i')..insert = insert);
    }
    final p = finish(s);
    expect(p.mixer.inserts, hasLength(mixerInsertCount));
    expect(s.remarks.single.kind, RemarkKind.merged);
    expect(s.remarks.single.name, '8');
    final joined = p.channels.where((c) => c.params.insert == 0).toList();
    expect(joined, hasLength(8));
    expect(joined.first.params.volume, closeTo(0.4, 1e-6));
  });

  test('a long pattern is cut, and its clip with it', () {
    final s = DraftSong('');
    final c = DraftChannel('A');
    s.channels.add(c);
    const longest = maxPatternSteps * stepTicks;
    final pattern = DraftPattern('Long', length: longest + 4 * ppq)
      ..add(c, const Note(start: 0, length: 100, key: 60))
      ..add(c, const Note(start: longest + 960, length: 100, key: 61));
    s.patterns.add(pattern);
    final t = DraftTrack('T');
    s.tracks.add(t);
    s.clips.add(DraftClip.pattern(t, pattern, start: 960, length: longest + 4 * ppq));
    final p = finish(s);
    expect([for (final x in p.patterns) (x.name, x.steps)], [('Long 1', maxPatternSteps), ('Long 2', 16)]);
    expect(p.patterns[1].notes.values.single.single.start, 960);
    expect([for (final x in p.arrangement.clips) (x.start, x.length)], [(960, longest), (960 + longest, 4 * ppq)]);
  });

  test('equal parts of clips become one pattern', () {
    final s = DraftSong('');
    final c = DraftChannel('A');
    s.channels.add(c);
    for (final key in [60, 60, 62]) {
      s.patterns.add(DraftPattern('', shared: true)..add(c, Note(start: 0, length: 100, key: key)));
    }
    expect(finish(s).patterns, hasLength(2));
  });

  test('a sound fitted to a length', () {
    final s = DraftSong('');
    final t = DraftTrack('T');
    s.tracks.add(t);
    DraftClip clip(String id) => DraftClip.audio(t, id, start: 0, length: 960)
      ..mode = StretchMode.stretch
      ..fitSeconds = 4
      ..sourceOffset = 1;
    s.clips.addAll([clip('file:a'), clip('file:b')..guessSeconds = 8, clip('file:c')]);
    expect(s.unmeasured, {'file:a', 'file:b', 'file:c'});
    s.fit({'file:a': 2});
    final [a, b, c] = finish(s).arrangement.clips;
    expect((a.timeRatio, a.sourceOffset), (2, 0.5));
    expect((b.timeRatio, b.sourceOffset), (0.5, 2));
    expect((c.timeRatio, c.mode), (1, StretchMode.off), reason: 'nobody knows how long it is');
  });

  test('a fader above ours is made up for', () {
    final s = DraftSong('');
    s.inserts.add(
      DraftInsert('Loud')
        ..gain = 4
        ..routes = [DraftRoute(s.master)],
    );
    final x = finish(s).mixer[1];
    expect(x.volume, 1);
    final span = x.slots.nonNulls.single;
    expect(span.v(span.spec.params.indexWhere((p) => p.key == 'output')), closeTo(dbOfGain(4 * 0.64), 1e-6));
  });

  test('inserts that lead back to themselves do not', () {
    final s = DraftSong('');
    final a = DraftInsert('A'), b = DraftInsert('B');
    a.routes = [DraftRoute(b)];
    b.routes = [DraftRoute(a), DraftRoute(s.master)];
    s.inserts.addAll([a, b]);
    final m = finish(s).mixer;
    expect([for (final r in m[1].routes) r.to], [2]);
    expect([for (final r in m[2].routes) r.to], [0]);
  });

  group('plugins', () {
    final state = vst2Bank(0, [1, 2, 3]);
    DraftSong song(DraftPlugin plugin) => DraftSong('')..channels.add(DraftChannel('A')..plugin = plugin);
    PluginUse use(String format, String id) => PluginUse(
      ref: PluginRef(format: format, path: 'x', id: id),
      name: 'Synth',
    );

    test('one that is not here keeps its settings', () {
      final s = song(DraftPlugin(format: 'vst3', id: 'AB', name: 'Synth', state: state));
      final kept = finish(s).channels.single.instrument.plugin!;
      expect((kept.ref.id, kept.state), ('AB', state));
      expect(s.remarks.single.kind, RemarkKind.missingPlugin);
    });

    test('one in another form starts anew, and the user is told', () {
      final s = song(
        DraftPlugin(format: 'vst2', id: 'AB', name: 'Synth', state: state)
          ..params[3] = const PluginParamRange('x', 0, 1),
      );
      final fresh = finish(s, find: (_) => use('vst3', 'CD')).channels.single.instrument.plugin!;
      expect((fresh.ref.id, fresh.state), ('CD', null));
      expect(fresh.params, isEmpty);
      expect(s.remarks.single, (kind: RemarkKind.freshPlugin, name: 'Synth', by: 'VST3'));
    });

    test('settings without an owner get the one that was found', () {
      final s = song(DraftPlugin(format: 'vst2', id: '', name: 'Synth', state: state));
      final found = finish(s, find: (_) => use('vst2', '41424344')).channels.single.instrument.plugin!;
      expect(String.fromCharCodes(Uint8List.sublistView(found.state!, 16, 20)), 'ABCD');
      expect(found.state!.length, state.length);
      expect(s.remarks, isEmpty);
    });
  });

  test('what is nearest to what', () {
    expect(
      {
        for (final x in ['Fruity Reeverb 2', 'Glue Compressor', 'EQ Eight', 'ReaDelay', 'Spectrum', 'Pitch Shifter'])
          x: nearestEffect(x),
      },
      {
        'Fruity Reeverb 2': 'Nave',
        'Glue Compressor': 'Press',
        'EQ Eight': 'Contour',
        'ReaDelay': 'Relay',
        'Spectrum': null,
        'Pitch Shifter': null,
      },
    );
    expect(
      {
        for (final x in ['Hat-o.ds', '909 OH 1.wav', 'HiHat_05.wav', 'large_open_hh.wav', 'SD 12.wav', 'Vocal.wav'])
          x: nearestSound(x),
      },
      {
        'Hat-o.ds': 'builtin:hat_open',
        '909 OH 1.wav': 'builtin:hat_open',
        'HiHat_05.wav': 'builtin:hat_closed',
        'large_open_hh.wav': 'builtin:hat_open',
        'SD 12.wav': 'builtin:snare',
        'Vocal.wav': null,
      },
    );
  });

  group('XML', () {
    test('elements, attributes, text', () {
      final x = parseXml('''<?xml version="1.0"?><!DOCTYPE a [<!ENTITY b "c">]><!-- no --><a x='1 &amp; 2' y="&#65;">
        <b/> one <c><![CDATA[<raw>]]></c></a>''');
      expect((x.name, x['x'], x['y'], x.text), ('a', '1 & 2', 'A', 'one'));
      expect(x.at('c')!.text, '<raw>');
      expect(x.children, hasLength(2));
    });

    test('damaged', () {
      for (final s in ['', '<a>', '<a></b>', '<a x></a>', '<a x=1/>', '<a', 'text']) {
        expect(() => parseXml(s), throwsFormatException, reason: s);
      }
    });
  });
}
