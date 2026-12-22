import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/automix.dart';
import 'package:edner_records_6/model/mastering.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/services/loudness.dart';

Float32List sine(double amp, {int sr = 48000, double secs = 3, double hz = 997, int ch = 2}) {
  final out = Float32List((sr * secs).round() * ch);
  for (var i = 0; i < out.length ~/ ch; i++) {
    final v = amp * math.sin(2 * math.pi * hz * i / sr);
    for (var c = 0; c < ch; c++) {
      out[i * ch + c] = v;
    }
  }
  return out;
}

Project song() {
  var p = Project.initial();
  // Kick and a bass synth on the master, a vocal recording on a track.
  final bass = Channel(
    id: 60,
    name: 'Bass',
    instrument: Instrument.trio(const {}, ''),
    params: const ChannelParams(oneShot: false),
  );
  p = p.copyWith(channels: [...p.channels, bass], nextId: 100);
  final kick = p.channels.firstWhere((c) => c.sampleId == 'builtin:kick');
  p = p.updatePattern(
    (x) => x.withNotes(kick.id, const [Note(start: 0), Note(start: 960)]).withNotes(60, const [
      Note(start: 0, length: 960, key: 36),
      Note(start: 960, length: 960, key: 38),
    ]),
  );
  final a = p.arrangement;
  final vocalTrack = a.tracks[1].copyWith(name: 'Lead vocal');
  return p.copyWith(
    arrangement: a.copyWith(tracks: [a.tracks[0], vocalTrack, ...a.tracks.skip(2)]).withClips([
      Clip(id: 99, trackId: vocalTrack.id, kind: ClipKind.audio, start: 0, length: 3840, sampleId: 'x'),
    ]),
  );
}

void main() {
  test('loudness follows BS.1770 for a sine', () {
    final l = measureLoudness(sine(0.1), sampleRate: 48000, channels: 2);
    expect(l.lufs, closeTo(-20, 0.1));
    expect(l.peakDb, closeTo(-20, 0.05));
    expect(l.truePeakDb, closeTo(-20, 0.1));
    final mono = measureLoudness(sine(1, sr: 44100, ch: 1), sampleRate: 44100, channels: 1);
    expect(mono.lufs, closeTo(-3.01, 0.1));
    expect(measureLoudness(Float32List(48000 * 2), sampleRate: 48000, channels: 2).lufs, silentLufs);
  });

  test('sources are found and given roles', () {
    final roles = {for (final s in mixSources(song())) s.name: s.role};
    expect(roles['Bass'], MixRole.bass);
    expect(roles['Lead vocal'], MixRole.vocal);
    expect(roles.values, contains(MixRole.kick));
  });

  test('a plan routes each source to its own insert with EQ, compression and sends', () {
    final p = song();
    final plan = planMix(p, mixStyleById('pop'), reverbName: 'Rev', delayName: 'Dly');
    final q = plan.project;
    expect(plan.inserts.length, 3);
    final ins = {for (final x in plan.inserts) x.insert};
    expect(ins.contains(masterInsert), isFalse);
    expect(ins.length, 3, reason: 'one insert each');
    for (final x in plan.inserts) {
      final m = q.mixer[x.insert];
      expect(m.slots.whereType<EffectSlot>().map((f) => f.spec.name), contains('Contour'));
      if (x.role == MixRole.vocal) {
        expect(m.slots.whereType<EffectSlot>().map((f) => f.spec.name), contains('Press'));
        expect(m.routes.any((r) => r.to == plan.reverb), isTrue);
      }
    }
    expect(q.mixer[plan.reverb!].name, 'Rev');
    expect(q.mixer[plan.reverb!].slot(0)!.spec.name, 'Nave');
    // Running it again reuses the buses and replaces its own effects.
    final again = planMix(q, mixStyleById('pop'), reverbName: 'Rev', delayName: 'Dly');
    expect(again.reverb, plan.reverb);
    for (final x in again.inserts) {
      final names = again.project.mixer[x.insert].slots.whereType<EffectSlot>().map((f) => f.spec.name).toList();
      expect(names.where((n) => n == 'Contour').length, 1);
    }
  });

  test('levels put each insert on its target', () {
    const style = MixStyle('t', 't');
    final ins = [(insert: 3, role: MixRole.vocal, name: 'v'), (insert: 4, role: MixRole.pad, name: 'p')];
    final lv = levelsFor(ins, {3: -16, 4: -18, 5: -10}, style);
    expect(lv[3], closeTo(unityVolume, 1e-9), reason: 'already on target');
    // The pad is 6 dB too loud: half the gain.
    expect(math.pow(lv[4]! / unityVolume, 2), closeTo(math.pow(10, -6 / 20), 1e-6));
    expect(levelsFor(ins, {3: -80}, style), isEmpty, reason: 'silence keeps its fader');
  });

  test('the mastering chain goes into free slots and is replaced next time', () {
    final p = Project.initial();
    final slot = chainSlot(p.mixer[masterInsert])!;
    final q = withMasterChain(p, masterStyles.first, masterTargets.first, slot: slot, gainDb: 6);
    final m = q.mixer[masterInsert];
    expect([for (var i = 0; i < 4; i++) m.slot(slot + i)!.spec.name], ['Contour', 'Press', 'Span', 'Ceiling']);
    final ceiling = m.slot(slot + 3)!;
    expect(ceiling.params[ceiling.spec.params.indexWhere((x) => x.key == 'gain')], 6);
    expect(chainSlot(m), slot);
    final again = withMasterChain(q, masterStyles.first, masterTargets.first, slot: slot, gainDb: -3);
    expect(again.mixer[masterInsert].slot(slot + 3)!.id, ceiling.id);
    expect(nextGain(0, -20, -14), greaterThan(6));
    expect(nextGain(6, -12, -14), 4);
  });
}
