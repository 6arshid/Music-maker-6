import 'project.dart';

/// External files a project uses. In the model, samples are ids
/// `file:<absolute path>` (channels, Kitbox pads, audio clips, narration
/// takes); SoundFonts (`Instrument.fontPath`) and amp models
/// (`EffectSlot.file`) are absolute paths. A
/// project file stores embedded files as `media:<name in the archive>`
/// instead.
enum MediaKind { sample, soundFont, ampModel }

const String fileScheme = 'file:';
const String mediaScheme = 'media:';

extension ProjectMedia on Project {
  /// Every file the project plays (absolute paths), with what it is.
  Map<String, MediaKind> get mediaFiles {
    final out = <String, MediaKind>{};
    void sample(String? id) {
      if (id != null && id.startsWith(fileScheme)) out[id.substring(fileScheme.length)] = MediaKind.sample;
    }

    for (final c in channels) {
      sample(c.sampleId);
      for (final pad in c.instrument.pads) {
        sample(pad.sampleId);
      }
      if (c.instrument.fontPath case final f? when f.isNotEmpty && !f.startsWith(mediaScheme)) {
        out[f] = MediaKind.soundFont;
      }
    }
    for (final c in arrangement.clips) {
      sample(c.sampleId);
    }
    for (final t in narration.takes) {
      sample(t.sampleId);
    }
    for (final x in mixer.inserts) {
      for (final fx in x.slots) {
        if (fx?.file case final f? when !f.startsWith(mediaScheme)) out[f] = MediaKind.ampModel;
      }
    }
    return out;
  }

  /// This project with its file references passed through [sample] (sample
  /// ids of any scheme but `builtin:`) and [font] (SoundFont paths, and the
  /// paths of other files: amp models).
  /// Returning null keeps a reference; untouched parts stay identical.
  Project mapMedia({required String? Function(String id) sample, required String? Function(String path) font}) {
    String? mapId(String? id) => id == null || id.startsWith('builtin:') ? id : (sample(id) ?? id);

    var changed = false;
    final nextChannels = <Channel>[];
    for (final c in channels) {
      final inst = c.instrument;
      final pads = <KitPad>[];
      var padsChanged = false;
      for (final pad in inst.pads) {
        final id = mapId(pad.sampleId);
        if (id == pad.sampleId) {
          pads.add(pad);
        } else {
          pads.add(pad.copyWith(sampleId: id));
          padsChanged = true;
        }
      }
      final fp = inst.fontPath;
      final fontNext = fp == null ? null : (font(fp) ?? fp);
      final sid = mapId(c.sampleId);
      if (!padsChanged && fontNext == fp && sid == c.sampleId) {
        nextChannels.add(c);
        continue;
      }
      changed = true;
      nextChannels.add(
        c.copyWith(
          sampleId: sid,
          instrument: inst.copyWith(pads: padsChanged ? List.unmodifiable(pads) : null, fontPath: fontNext),
        ),
      );
    }
    final nextClips = [
      for (final c in arrangement.clips)
        if (mapId(c.sampleId) case final sid when sid != c.sampleId) c.copyWith(sampleId: sid) else c,
    ];
    final nextNarration = narration.mapSamples((id) => mapId(id));
    final clipsChanged = nextClips.indexed.any((e) => !identical(e.$2, arrangement.clips[e.$1]));
    var nextMixer = mixer;
    for (var i = 0; i < mixer.inserts.length; i++) {
      for (var s = 0; s < mixer[i].slots.length; s++) {
        final fx = mixer[i].slot(s);
        final f = fx?.file;
        if (fx == null || f == null) continue;
        final to = font(f);
        if (to != null && to != f) nextMixer = nextMixer.update(i, (x) => x.withSlot(s, fx.withFile(to)));
      }
    }
    final mixerChanged = !identical(nextMixer, mixer);
    if (!changed && !clipsChanged && !mixerChanged && identical(nextNarration, narration)) return this;
    return copyWith(
      mixer: mixerChanged ? nextMixer : null,
      channels: changed ? List.unmodifiable(nextChannels) : null,
      arrangement: clipsChanged ? arrangement.copyWith(clips: List.unmodifiable(nextClips)) : null,
      narration: nextNarration,
    );
  }
}
