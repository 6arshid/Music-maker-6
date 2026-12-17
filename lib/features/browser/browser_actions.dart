import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../design/dialog.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/arrange_tools.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../channel_rack/rack_state.dart';
import '../instruments/instrument_editor.dart' show loadSoundFontInstrument;
import '../playlist/playlist_state.dart';
import '../playlist/waveform_cache.dart';
import '../project/project_actions.dart';
import '../transport/transport_state.dart';
import 'browser_model.dart';

/// What a row says: built-in sounds in the UI language, files by name.
String entryName(L10n l, BrowserEntry e) =>
    e.kind == EntryKind.builtin ? (builtinSoundName(l, e.path) ?? e.name) : e.name;

/// Makes the sound of [e] ready for the project. Built-in sounds are
/// always there; files are decoded by the engine. A file that fails says
/// why in a dialog, and the result is null.
Future<SampleInfo?> loadBrowserSound(BuildContext context, WidgetRef ref, BrowserEntry e) async {
  final engine = ref.read(engineApiProvider);
  if (e.kind == EntryKind.builtin) return engine.sampleInfo(e.path);
  if (e.kind != EntryKind.audio) return null;
  final l = L10n.of(context);
  try {
    return await engine.loadSample(e.path);
  } catch (err) {
    if (context.mounted) {
      await showMessageDialog(
        context,
        title: l.rackLoadFile,
        message: l.rackLoadFailed(e.path, err is EngineException ? err.message : '$err'),
        okLabel: l.dialogOk,
      );
    }
    return null;
  }
}

/// A new channel for [e] after channel [after] (or at the end), selected:
/// sounds play in a sampler, SoundFonts on their first preset. Returns
/// its id, or null when the file could not be loaded.
Future<int?> addChannelFromBrowser(BuildContext context, WidgetRef ref, BrowserEntry e, {int? after}) async {
  final l = L10n.of(context);
  final pn = ref.read(projectProvider.notifier);
  int id;
  String name;
  if (e.kind == EntryKind.soundFont) {
    final inst = await loadSoundFontInstrument(context, ref, e.path);
    if (inst == null || !context.mounted) return null;
    name = inst.presetName.isEmpty ? l.instSoundFont : inst.presetName;
    id = pn.addInstrumentChannel(inst, name, after: after);
  } else {
    final info = await loadBrowserSound(context, ref, e);
    if (info == null || !context.mounted) return null;
    name = e.kind == EntryKind.builtin ? entryName(l, e) : info.name;
    id = pn.addChannel(sampleId: info.id, name: name, after: after);
  }
  ref.read(rackViewProvider.notifier).select(id);
  ref.read(appNoticeProvider.notifier).show(l.browserChannelAdded(name));
  return id;
}

/// Sampler channel [channelId] plays the sound of [e] from now on (and
/// takes its name).
Future<void> replaceChannelSound(BuildContext context, WidgetRef ref, int channelId, BrowserEntry e) async {
  final info = await loadBrowserSound(context, ref, e);
  if (info == null || !context.mounted) return;
  final l = L10n.of(context);
  ref
      .read(projectProvider.notifier)
      .setChannelSample(
        channelId,
        sampleId: info.id,
        name: e.kind == EntryKind.builtin ? entryName(l, e) : info.name,
        rootKey: 60,
      );
  ref.read(rackViewProvider.notifier).select(channelId);
}

/// An audio clip of [e] at [tick] on track row [row] (rows past the last
/// track add tracks), selected. The sound becomes the playlist's audio
/// source, so the pencil goes on placing it.
Future<void> placeAudioClip(
  BuildContext context,
  WidgetRef ref,
  BrowserEntry e, {
  required int row,
  required int tick,
}) async {
  final info = await loadBrowserSound(context, ref, e);
  if (info == null || !context.mounted) return;
  final l = L10n.of(context);
  ref.read(waveformCacheProvider).evict(info.id);
  final clip = Clip(
    id: 0,
    trackId: 0,
    kind: ClipKind.audio,
    start: tick < 0 ? 0 : tick,
    length: 1,
    sampleId: info.id,
    name: e.kind == EntryKind.builtin ? entryName(l, e) : info.name,
  );
  final placed = clip.copyWith(length: naturalAudioLength(clip, info.durationSecs, ref.read(transportProvider).tempo));
  final wasEmpty = ref.read(projectProvider).arrangement.clips.isEmpty;
  final ids = ref.read(projectProvider.notifier).addClips([placed], [row < 0 ? 0 : row], label: l.histAddClips);
  if (ids.isEmpty) return;
  // The first clip of a song switches to song mode, so play plays it.
  if (wasEmpty) ref.read(transportProvider.notifier).setSongMode(true);
  ref.read(playlistProvider.notifier)
    ..useAudio(info.id)
    ..select(ids);
}

/// Double click or Enter on a file: sounds and SoundFonts get a channel,
/// projects open (asking about unsaved changes), MIDI files, scores and
/// presets are added to the project.
Future<void> activateEntry(BuildContext context, WidgetRef ref, BrowserEntry e) async {
  switch (e.kind) {
    case EntryKind.audio || EntryKind.builtin || EntryKind.soundFont:
      await addChannelFromBrowser(context, ref, e);
    case EntryKind.project || EntryKind.preset || EntryKind.score || EntryKind.archive || EntryKind.closed:
      await ProjectActions(context, ref).open(e.path);
    case EntryKind.midi:
      await ProjectActions(context, ref).importMidi(e.path);
    case EntryKind.folder:
      break;
  }
}
