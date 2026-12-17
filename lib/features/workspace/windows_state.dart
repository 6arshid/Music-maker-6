import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../model/project.dart';
import '../../model/project_notifier.dart';

/// What a window over the panels edits.
enum WindowKind { effect, channel, audio, automation }

/// What the title row and the two hairline rings add to the content of a
/// window.
const windowChrome = Size(6, 36);

/// The windows with the parameters of a plugin: one in an effect slot, and
/// one in a channel, with the channel's own controls below.
const pluginFxWindow = Size(620, 420);
const pluginFxWindowMin = Size(340, 200);
const pluginChannelWindow = Size(680, 600);
const pluginChannelWindowMin = Size(420, 240);

/// An editor window over the panels.
@immutable
class OpenWindow {
  const OpenWindow(this.kind, this.id, this.rect);

  final WindowKind kind;

  /// The effect, channel or clip it edits (ids are unique in a project).
  final int id;
  final Rect rect;

  bool _livesIn(Project p) => switch (kind) {
    WindowKind.effect => p.mixer.effect(id) != null,
    WindowKind.channel => p.channelById(id) != null,
    WindowKind.audio => p.arrangement.clipById(id)?.isAudio ?? false,
    WindowKind.automation => p.arrangement.clipById(id)?.isAutomation ?? false,
  };
}

final windowsProvider = NotifierProvider<WindowsNotifier, List<OpenWindow>>(WindowsNotifier.new);

/// The editor windows, the front one last. A window closes by itself when
/// what it edits goes away (deleted, undone, another project opened).
class WindowsNotifier extends Notifier<List<OpenWindow>> {
  late int _generation;

  /// The room there is for windows: the size of the workspace, as it was
  /// laid out last.
  Size area = const Size(1160, 740);

  @override
  List<OpenWindow> build() {
    _generation = ref.read(projectProvider.notifier).generation;
    ref.listen<Project>(projectProvider, (_, p) {
      // Another project uses the same ids for other things.
      final g = ref.read(projectProvider.notifier).generation;
      final same = g == _generation;
      _generation = g;
      if (state.every((w) => same && w._livesIn(p))) return;
      state = [
        for (final w in state)
          if (same && w._livesIn(p)) w,
      ];
    });
    return const [];
  }

  bool isOpen(int id) => state.any((w) => w.id == id);

  /// Opens the window of [id], or brings it to the front: at its [size], or
  /// as much of it (down to [min]) as there is room for, each new one a
  /// little further on.
  void open(WindowKind kind, int id, {required Size size, required Size min}) {
    if (isOpen(id)) return front(id);
    final w = math.min(size.width, math.max(min.width, area.width - 16));
    final h = math.min(size.height, math.max(min.height, area.height - 16));
    final step = 24.0 * (state.length % 6);
    final left = ((area.width - w) / 2 + step).clamp(0.0, math.max(0.0, area.width - w)).toDouble();
    final top = ((area.height - h) / 4 + step).clamp(0.0, math.max(0.0, area.height - h)).toDouble();
    state = [...state, OpenWindow(kind, id, Rect.fromLTWH(left, top, w, h))];
  }

  void close(int id) {
    if (isOpen(id)) state = [...state.where((w) => w.id != id)];
  }

  void closeAll() => state = const [];

  void front(int id) {
    final i = state.indexWhere((w) => w.id == id);
    if (i < 0 || i == state.length - 1) return;
    state = [...state.where((w) => w.id != id), state[i]];
  }

  /// Changes a window's rectangle from its current one. Drags go through
  /// here: several pointer moves can arrive within one frame, before the
  /// window rebuilds, and each must build on the last.
  void reshape(int id, Rect Function(Rect current) f) =>
      state = [for (final w in state) w.id == id ? OpenWindow(w.kind, id, f(w.rect)) : w];
}
