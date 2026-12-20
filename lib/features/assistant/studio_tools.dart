import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../core/app_dirs.dart';

import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/audio_results.dart';
import '../../model/automix.dart';
import '../../model/mastering.dart';
import '../../model/music_theory.dart';
import '../../model/part_maker.dart';
import '../../model/part_place.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../model/sample_maker.dart';
import '../../model/sections.dart';
import '../../services/ai/ai_client.dart';
import '../analysis/audio_tools_dialog.dart' show stemName;
import '../generate/generate_actions.dart';
import '../mixing/mix_actions.dart';
import '../transport/transport_state.dart';
import 'app_help.dart';
import 'tool_args.dart';

/// A studio tool for the assistant: its spec, its title, what it does.
typedef StudioTool = ({AiTool spec, String Function(L10n l) title, FutureOr<Object> Function(ToolArgs a) run});

const _stemCodes = {'vocals': 0, 'drums': 1, 'bass': 2, 'other': 3, 'kick': 4, 'snare': 5, 'hihat': 6};

/// Generating, mixing, mastering, audio analysis and help, for any model and
/// for the built-in assistant.
List<StudioTool> studioTools(Ref ref, L10n Function() l) {
  TransportState t() => ref.read(transportProvider);
  Project p() => ref.read(projectProvider);

  Clip audioClip(ToolArgs a) {
    final id = a.integer('clip');
    final clips = p().arrangement.clips.where((c) => c.isAudio && (id == null || c.id == id));
    if (clips.isEmpty) {
      throw ToolError(id == null ? 'The song has no audio clip.' : 'There is no audio clip $id.');
    }
    return clips.first;
  }

  Future<Object> part(ToolArgs a) async {
    final bar = t().ticksPerBar;
    final text = a.text('description') ?? '';
    final roleName = a.text('instrument');
    final role = PartRole.values.where((r) => r.name == roleName).firstOrNull;
    final prompt = PartPrompt.parse(text, role: role);
    final pic = pictureOf(p(), barTicks: bar);
    var style = styleById(a.text('style') ?? '') ?? prompt.style;
    var energy = switch (a.text('energy')) {
      'calm' => 0.25,
      'busy' => 0.85,
      'medium' => 0.5,
      _ => prompt.energy,
    };
    if (style == null || (role != null && style.role != role)) {
      final (s, e) = autoMatch(pic, t().tempo, role: role ?? prompt.role);
      style = s;
      energy ??= e;
    }
    final key = keyOfProject(p())?.$1 ?? pic.key;
    final playhead = 0;
    var start = ((a.number('from_bar') ?? 1) - 1).round().clamp(0, 9999) * bar;
    var end = start + (a.integer('bars') ?? prompt.bars ?? 8).clamp(1, 128) * bar;
    final sectionName = a.text('section');
    if (sectionName != null) {
      final s = sectionsOf(
        p().arrangement,
        barTicks: bar,
      ).where((s) => s.marker.name.toLowerCase() == sectionName.toLowerCase()).firstOrNull;
      if (s == null) throw ToolError('There is no section "$sectionName".');
      start = s.start;
      end = s.end;
    }
    final gen = Generator(ref.read, l());
    final (chords, fromTrack) = gen.chordsFor(p(), key, start, end);
    final track = await gen.part(
      PartRequest(
        style: style,
        key: key,
        start: start + playhead,
        end: end,
        barTicks: bar,
        chords: chords,
        energy: energy ?? 0.5,
        octave: prompt.octave,
        seed: a.integer('seed') ?? 1,
      ),
      writeChords: !fromTrack,
      trackId: a.integer('replace_track'),
      audio: a.flag('audio') ?? false,
    );
    return {
      'done':
          'Added a ${style.role.name} part (${style.name}) in ${musicKeyName(key)} from bar ${start ~/ bar + 1} '
          'to bar ${end ~/ bar + 1} on track $track.',
      'role': style.role.name,
      'style': style.id,
      'key': musicKeyName(key),
      'from_bar': start ~/ bar + 1,
      'to_bar': end ~/ bar + 1,
      'track': track,
    };
  }

  Future<Object> sample(ToolArgs a) async {
    final idea = parseSampleIdea(a.textOf('description'), oneShot: a.flag('one_shot'), bars: a.integer('bars'));
    final key = keyOfProject(p())?.$1 ?? (tonic: 9, minor: true);
    final gen = Generator(ref.read, l());
    final (wav, mid, _) = await gen.sample(idea, key);
    if (a.flag('add_to_song') ?? true) {
      final bar = t().ticksPerBar;
      await gen.addSample(wav, oneShot: idea.oneShot, at: 0 ~/ bar * bar, name: idea.sound.name);
    }
    return {
      'done': 'Made ${idea.oneShot ? 'a one-shot' : 'a ${idea.bars}-bar loop'} of ${idea.sound.name}.',
      'one_shot': idea.oneShot,
      'bars': idea.bars,
      'sound': idea.sound.name,
      'wav': wav,
      'midi': mid,
    };
  }

  Future<Object> mix(ToolArgs a) async {
    final r = await Mixing(ref.read, l()).autoMix(mixStyleById(a.text('style') ?? 'balanced'));
    return {
      'done': 'Mixed ${r.lines.length} inserts${r.measured ? '' : ' (levels not measured)'}.',
      'count': r.lines.length,
      'measured': r.measured,
      'inserts': [for (final x in r.lines) '${x.name}: ${x.role.name}'],
    };
  }

  Future<Object> master(ToolArgs a) async {
    final style = masterStyles.where((s) => s.id == a.text('style')).firstOrNull ?? masterStyles.first;
    final target = masterTargets.where((s) => s.id == a.text('loudness')).firstOrNull ?? masterTargets.first;
    final r = await Mixing(ref.read, l()).master(style, target);
    return {
      'done': 'Mastered to ${r.lufs.toStringAsFixed(1)} LUFS, true peak ${r.truePeak.toStringAsFixed(1)} dBTP.',
      'lufs': double.parse(r.lufs.toStringAsFixed(1)),
      'true_peak_db': double.parse(r.truePeak.toStringAsFixed(1)),
    };
  }

  Future<Object> analyze(ToolArgs a) async {
    final clip = audioClip(a);
    final r = await ref.read(engineApiProvider).analyze(clip.sampleId!);
    if (a.flag('write_chords') ?? false) {
      final chords = chordsOnTimeline(clip, [
        for (final c in r.chords) (start: c.startSec, end: c.endSec, root: c.root, quality: c.quality),
      ], t().tempo);
      ref
          .read(projectProvider.notifier)
          .setChords(chords, start: clip.start, end: clip.end, label: l().histDetectChords);
    }
    if (a.flag('use_tempo') ?? false) {
      if (r.bpm > 0) ref.read(transportProvider.notifier).setTempo((r.bpm * 10).round() / 10);
    }
    return {
      'clip': clip.id,
      'bpm': double.parse(r.bpm.toStringAsFixed(1)),
      'key': keyName(r.keyRoot, r.keyMinor),
      'other_key': keyName(r.key2Root, r.key2Minor),
      'chords': [for (final c in r.chords.take(32)) c.name],
      'lufs': double.parse(r.lufs.toStringAsFixed(1)),
      'true_peak_db': double.parse(r.truePeakDb.toStringAsFixed(1)),
      'clipped_samples': r.clippedSamples.toInt(),
    };
  }

  Future<Object> toMidi(ToolArgs a) async {
    final clip = audioClip(a);
    final mode = switch (a.text('mode')) {
      'chords' => 1,
      'drums' => 2,
      _ => 0,
    };
    final notes = await ref.read(engineApiProvider).transcribe(clip.sampleId!, mode);
    final part = notesOnTimeline(
      clip,
      [for (final n in notes) (start: n.startSec, length: n.lengthSec, key: n.key, velocity: n.velocity)],
      t().tempo,
      drums: mode == 2,
      barTicks: t().ticksPerBar,
    );
    if (part.count == 0) throw ToolError('No notes were heard in clip ${clip.id}.');
    final role = [PartRole.melody, PartRole.chords, PartRole.drums][mode];
    final style = stylesOf(role).first;
    final name = '${clip.name.isEmpty ? roleName(l(), role) : clip.name} · MIDI';
    final placed = placePart(
      p(),
      part,
      start: clip.start,
      barTicks: t().ticksPerBar,
      tempo: t().tempo,
      patternName: name,
      trackName: name,
      newChannel: (lane, id, color) => partChannel(l(), style, lane, id, color),
    );
    ref.read(projectProvider.notifier).edit(l().histAudioToMidi, (_) => placed.project);
    return {
      'done': 'Wrote ${part.count} notes on a new channel, track ${placed.trackId}.',
      'notes': part.count,
      'track': placed.trackId,
    };
  }

  Future<Object> stems(ToolArgs a) async {
    final clip = audioClip(a);
    final want = a.texts('stems');
    final codes = [
      for (final w in want.isEmpty ? const ['vocals', 'drums', 'bass', 'other'] : want) ?_stemCodes[w.toLowerCase()],
    ];
    if (codes.isEmpty) throw ToolError('Name stems from: ${_stemCodes.keys.join(', ')}.');
    final engine = ref.read(engineApiProvider);
    final dir = path.join(ref.read(appDirsProvider).generated, 'Stems', '${DateTime.now().millisecondsSinceEpoch}');
    final files = await engine.separate(clip.sampleId!, dir, codes);
    final loaded = <(String, String)>[];
    for (final f in files) {
      loaded.add((stemName(l(), f.kind), (await engine.loadSample(f.path)).id));
    }
    final (project, tracks) = withStems(p(), clip.id, loaded);
    ref.read(projectProvider.notifier).edit(l().histSeparate, (_) => project);
    return {
      'done':
          'Separated clip ${clip.id} into ${loaded.length} stems on tracks ${tracks.join(', ')}; the clip is muted.',
      'stems': [for (final x in loaded) x.$1],
      'tracks': tracks,
    };
  }

  return [
    (
      spec: AiTool(
        name: 'generate_part',
        description:
            'Writes a new part that fits the song (its key, tempo and chord track): drums, bass, chords, melody or pad, '
            'in one of ${partStyles.length} styles. Without a style it picks one for the tempo. It goes on a new track, '
            'or replaces what replace_track plays in that range (regenerating a section).',
        parameters: {
          'type': 'object',
          'properties': {
            'instrument': {
              'type': 'string',
              'enum': [for (final r in PartRole.values) r.name],
            },
            'style': {
              'type': 'string',
              'enum': [for (final s in partStyles) s.id],
            },
            'description': {'type': 'string', 'description': 'Free words, e.g. "busy funk bass", in any language.'},
            'energy': {
              'type': 'string',
              'enum': ['calm', 'medium', 'busy'],
            },
            'from_bar': {'type': 'number', 'description': 'First bar, default 1.'},
            'bars': {'type': 'integer', 'description': 'Length in bars, default 8.'},
            'section': {'type': 'string', 'description': 'Name of a marker section to fill instead of bars.'},
            'replace_track': {'type': 'integer', 'description': 'Track id whose clips in the range are replaced.'},
            'audio': {'type': 'boolean', 'description': 'Render to audio instead of notes.'},
            'seed': {'type': 'integer', 'description': 'Another number gives another take.'},
          },
        },
      ),
      title: (l) => l.aiToolGeneratePart,
      run: part,
    ),
    (
      spec: const AiTool(
        name: 'make_sample',
        description:
            'Makes a one-shot or loop sample from a description with the built-in synths and drums, in the song key '
            'and tempo; saves a WAV and a MIDI file and (by default) adds it to the song.',
        parameters: {
          'type': 'object',
          'properties': {
            'description': {'type': 'string'},
            'one_shot': {'type': 'boolean'},
            'bars': {'type': 'integer', 'description': 'Loop length, 1 to 8.'},
            'add_to_song': {'type': 'boolean'},
          },
          'required': ['description'],
        },
      ),
      title: (l) => l.aiToolMakeSample,
      run: sample,
    ),
    (
      spec: AiTool(
        name: 'auto_mix',
        description:
            'Mixes the song: routes each part to its own insert, adds EQ, compression, reverb and delay sends and '
            'panning, and sets levels from a measured render.',
        parameters: {
          'type': 'object',
          'properties': {
            'style': {
              'type': 'string',
              'enum': [for (final s in mixStyles) s.id],
            },
          },
        },
      ),
      title: (l) => l.aiToolAutoMix,
      run: mix,
    ),
    (
      spec: AiTool(
        name: 'master_song',
        description: 'Masters the song to a loudness target with a chain on the master, measuring the result.',
        parameters: {
          'type': 'object',
          'properties': {
            'style': {
              'type': 'string',
              'enum': [for (final s in masterStyles) s.id],
            },
            'loudness': {
              'type': 'string',
              'enum': [for (final s in masterTargets) s.id],
            },
          },
        },
      ),
      title: (l) => l.aiToolMaster,
      run: master,
    ),
    (
      spec: const AiTool(
        name: 'analyze_audio',
        description:
            'Finds the tempo, key, chords, loudness and clipping of an audio clip (the first one when no clip is '
            'given). It can also set the song tempo and write the chords into the chord track.',
        parameters: {
          'type': 'object',
          'properties': {
            'clip': {'type': 'integer'},
            'write_chords': {'type': 'boolean'},
            'use_tempo': {'type': 'boolean'},
          },
        },
      ),
      title: (l) => l.aiToolAnalyze,
      run: analyze,
    ),
    (
      spec: const AiTool(
        name: 'audio_to_midi',
        description: 'Writes the notes of an audio clip onto a new channel and track.',
        parameters: {
          'type': 'object',
          'properties': {
            'clip': {'type': 'integer'},
            'mode': {
              'type': 'string',
              'enum': ['melody', 'chords', 'drums'],
            },
          },
        },
      ),
      title: (l) => l.aiToolToMidi,
      run: toMidi,
    ),
    (
      spec: const AiTool(
        name: 'separate_stems',
        description:
            'Splits an audio clip into stems on new tracks (vocals, drums, bass, other; kick, snare, hihat) and mutes '
            'the clip. Signal processing, no model: drums and bass separate well, the rest roughly.',
        parameters: {
          'type': 'object',
          'properties': {
            'clip': {'type': 'integer'},
            'stems': {
              'type': 'array',
              'items': {
                'type': 'string',
                'enum': ['vocals', 'drums', 'bass', 'other', 'kick', 'snare', 'hihat'],
              },
            },
          },
        },
      ),
      title: (l) => l.aiToolStems,
      run: stems,
    ),
    (
      spec: AiTool(
        name: 'app_help',
        description:
            'How a part of the app works, to answer "how does … work?" exactly. Topics: '
            '${[for (final h in helpTopics) h.id].join(', ')}.',
        parameters: {
          'type': 'object',
          'properties': {
            'topic': {'type': 'string'},
          },
          'required': ['topic'],
        },
      ),
      title: (l) => l.aiToolHelp,
      run: (a) {
        final q = a.textOf('topic');
        final h = helpTopics.where((h) => h.id == q).firstOrNull ?? helpFor(q);
        if (h == null) throw ToolError('No topic like "$q". Topics: ${[for (final h in helpTopics) h.id].join(', ')}.');
        return h.en;
      },
    ),
  ];
}
