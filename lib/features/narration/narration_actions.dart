import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../design/dialog.dart';
import '../../engine/engine_sync.dart' show playheadProvider;
import '../../l10n/app_localizations.dart';
import '../../model/narration_mix.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../mixer/mixer_state.dart';
import '../playlist/playlist_state.dart';
import '../transport/transport_state.dart';
import '../workspace/workspace_state.dart';
import 'narration_state.dart';
import 'narration_status.dart';
import 'voicestudio_install_dialog.dart';

/// Sample ids of the audio clips on the playlist.
final placedSamplesProvider = Provider<Set<String>>((ref) {
  final clips = ref.watch(projectProvider.select((p) => p.arrangement.clips));
  return {
    for (final c in clips)
      if (c.isAudio && c.sampleId != null) c.sampleId!,
  };
});

bool linePlaced(NarrationLine line, Set<String> placed) => line.takes.any((t) => placed.contains(t.sampleId));

/// Lines "Generate all" speaks: text without a take, or changed since.
List<int> linesToGenerate(NarrationScript script) => [
  for (final l in script.lines)
    if (l.text.trim().isNotEmpty && (l.take == null || l.outdated)) l.id,
];

/// Lines "Place all" places: finished and not on the playlist yet.
List<int> linesToPlace(NarrationScript script, Set<String> placed) => [
  for (final l in script.lines)
    if (l.take != null && !linePlaced(l, placed)) l.id,
];

/// What the narration panel's buttons do.
class NarrationActions {
  NarrationActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  L10n get _l => L10n.of(context);
  AppNotice get _notice => ref.read(appNoticeProvider.notifier);
  ProjectNotifier get _pn => ref.read(projectProvider.notifier);

  /// Makes a take of each line (offering to start VoiceStudio first when
  /// it is not running).
  Future<void> generate(Iterable<int> lineIds) async {
    final ids = lineIds.toList();
    if (ids.isEmpty || !await _ready() || !context.mounted) return;
    ref.read(narrationJobsProvider.notifier).generate(ids);
  }

  /// Whether requests can be sent. When nothing answers: offers to start
  /// (or install) VoiceStudio on this computer, and waits for it.
  Future<bool> _ready() async {
    final service = ref.read(narrationServiceProvider.notifier);
    NarrationServiceView view() => ref.read(narrationServiceProvider);
    if (view().launching) return service.launch();
    if (view().ready) return true;
    // It may have come up (or gone away) since the last look.
    await service.refresh();
    if (!context.mounted) return false;
    // Loading or refusing the key: the request itself says what is wrong.
    if (view().status?.answers ?? false) return true;
    final l = _l;
    final prefs = ref.read(narrationPrefsProvider);
    if (prefs.cloud != null) {
      _notice.warn(l.narrCloudOffline(prefs.serviceName));
      return false;
    }
    if (!prefs.isLocal || !ref.read(voiceStudioHostProvider).canRunLocally) {
      _notice.warn(l.narrNoAnswer(ltrPart(narrationAddress(prefs))));
      return false;
    }
    if (!view().installed) {
      await showVoiceStudioInstallDialog(context);
      return false;
    }
    final start = await showChoiceDialog<bool>(
      context,
      title: l.narrStartTitle,
      message: l.narrStartMessage,
      choices: [Choice(false, l.dialogCancel), Choice(true, l.narrStartGo, primary: true)],
      closeLabel: l.dialogCancel,
    );
    if (start != true) return false;
    return service.launch();
  }

  /// Plays a take, or stops it when it is the one sounding.
  Future<void> togglePlay(NarrationTake take) async {
    final preview = ref.read(narrationPreviewProvider.notifier);
    if (ref.read(narrationSoundingProvider) == take.id) {
      preview.stop();
      return;
    }
    final missing = _l.narrTakeMissing;
    final notice = _notice;
    if (!await preview.play(take)) notice.warn(missing);
  }

  /// Puts lines on the narrator track: from the song's playhead (in
  /// pattern mode there is none, so from the start), after what the
  /// narrator already says there, or on the markers.
  void place(List<int> lineIds) {
    if (lineIds.isEmpty) return;
    final l = _l;
    final ts = ref.read(transportProvider);
    final from = ts.songMode ? math.max(0, ref.read(playheadProvider).floor()) : 0;
    final wasEmpty = ref.read(projectProvider).arrangement.clips.isEmpty;
    final ids = _pn.insertNarration(lineIds, from: from, tempo: ts.tempo);
    if (ids.isEmpty) {
      _notice.warn(l.narrNoInsert);
      return;
    }
    // The first clips of a song switch to song mode, so play plays them.
    if (wasEmpty) ref.read(transportProvider.notifier).setSongMode(true);
    _show(ids);
    final arrangement = ref.read(projectProvider).arrangement;
    final start = ids.map((id) => arrangement.clipById(id)!.start).reduce(math.min);
    final s = ref.read(settingsProvider);
    _notice.show(l.narrPlaced(s.uiDigits('${ids.length}'), ltrPart(s.uiDigits(ts.positionText(start)))));
  }

  /// Selects the clips of a line on the playlist and scrolls to them.
  void showPlaced(NarrationLine line) {
    final clips = placedClips(ref.read(projectProvider), line);
    if (clips.isNotEmpty) _show([for (final c in clips) c.id]);
  }

  void _show(List<int> clipIds) {
    final arrangement = ref.read(projectProvider).arrangement;
    final clips = [for (final id in clipIds) ?arrangement.clipById(id)];
    if (clips.isEmpty) return;
    ref.read(workspaceProvider.notifier).show(PanelId.playlist);
    final first = clips.reduce((a, b) => b.start < a.start ? b : a);
    final row = arrangement.tracks.indexWhere((t) => t.id == first.trackId);
    ref.read(playlistProvider.notifier)
      ..select(clipIds)
      ..set(
        (v) => v.copyWith(
          scrollX: math.max(0.0, first.start * v.pxPerTick - 80),
          scrollY: math.max(0.0, math.min(v.scrollY, row * v.trackHeight)),
        ),
      );
  }

  /// The narrator's insert in the mixer.
  void showInMixer() {
    final insert = narratorInsertOf(ref.read(projectProvider));
    if (insert < 0) return;
    ref.read(mixerSelectionProvider.notifier).select(insert);
    ref.read(workspaceProvider.notifier).show(PanelId.mixer);
  }

  void setDucking(bool on, {required double depthDb}) {
    if (!_pn.setNarrationDucking(on, depthDb: depthDb)) _notice.warn(_l.narrNoInsert);
  }
}
