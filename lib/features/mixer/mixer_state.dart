import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../model/mixer.dart';
import '../../model/project_notifier.dart';

/// The insert whose effects and routes the mixer shows (0 = master).
final mixerSelectionProvider = NotifierProvider<MixerSelection, int>(MixerSelection.new);

class MixerSelection extends Notifier<int> {
  @override
  int build() => masterInsert;

  void select(int i) {
    if (i >= 0 && i < mixerInsertCount && i != state) state = i;
  }
}

/// "Master", "Insert 3", or the insert's own name.
String insertName(L10n l, AppSettings s, MixerInsert ins, int i) {
  if (ins.name.isNotEmpty) return ins.name;
  return i == masterInsert ? l.mixMaster : l.mixInsertN(s.uiDigits('$i'));
}

/// The inserts that feed [to], as one line. Runs of three or more unnamed
/// inserts sending plain audio fold into a range ("Inserts 1–32"), so the
/// master's list stays readable; sidechain sources are tagged.
String sourcesText(L10n l, AppSettings s, Mixer mixer, int to, {required bool persian}) {
  final sources = mixer.sourcesOf(to);
  if (sources.isEmpty) return l.mixNothing;
  bool plain(int k) => mixer[k].name.isEmpty && !mixer[k].route(to)!.sidechain;
  final parts = <String>[];
  var a = 0;
  while (a < sources.length) {
    var b = a;
    while (b + 1 < sources.length && sources[b + 1] == sources[b] + 1 && plain(sources[b]) && plain(sources[b + 1])) {
      b++;
    }
    if (b - a >= 2) {
      parts.add(l.mixInsertRange(s.uiDigits('${sources[a]}'), s.uiDigits('${sources[b]}')));
      a = b + 1;
      continue;
    }
    final k = sources[a];
    final tag = mixer[k].route(to)!.sidechain ? ' (${l.mixSidechainShort})' : '';
    parts.add('${insertName(l, s, mixer[k], k)}$tag');
    a++;
  }
  return parts.join(persian ? '، ' : ', ');
}

/// Strip number: "M" for the master, "01"… for inserts.
String insertNumber(AppSettings s, int i) => i == masterInsert ? 'M' : s.uiDigits(i.toString().padLeft(2, '0'));

/// Fader position → gain in dB ("+3.9", "0.0", "−∞").
String faderDbText(AppSettings s, double volume) {
  if (volume <= 0.0005) return '−∞';
  final db = 40 * math.log(volume / unityVolume) / math.ln10;
  final t = db.abs() < 0.05 ? '0.0' : (db > 0 ? '+${db.toStringAsFixed(1)}' : db.toStringAsFixed(1));
  return s.uiDigits(t.replaceAll('-', '−'));
}

String fxCategoryName(L10n l, FxCategory c) => switch (c) {
  FxCategory.eqFilter => l.fxCatEqFilter,
  FxCategory.dynamics => l.fxCatDynamics,
  FxCategory.space => l.fxCatSpace,
  FxCategory.modulation => l.fxCatModulation,
  FxCategory.color => l.fxCatColor,
  FxCategory.stereo => l.fxCatStereo,
  FxCategory.analysis => l.fxCatAnalysis,
};

/// "Press — Compressor" / «Press — کمپرسور».
String fxTitle(FxKindSpec k, {required bool persian}) => '${k.name} — ${persian ? k.fa : k.en}';

/// An open effect editor window (floating over the workspace).
@immutable
class FxWindow {
  const FxWindow({required this.effectId, required this.rect});
  final int effectId;
  final Rect rect;

  FxWindow withRect(Rect r) => FxWindow(effectId: effectId, rect: r);
}

/// Default editor size per effect kind.
Size fxWindowSize(int kind) => switch (kind) {
  FxKind.contour => const Size(700, 440),
  FxKind.press || FxKind.sluice => const Size(680, 340),
  FxKind.ceiling || FxKind.tide || FxKind.tame => const Size(600, 320),
  FxKind.prism => const Size(660, 380),
  FxKind.trace => const Size(540, 380),
  FxKind.fork => const Size(420, 320),
  _ => Size(math.max(360, 76.0 * math.min(7, fxKindSpecs[kind].params.length)) + 40, 280),
};

/// The smallest editor body per effect kind: a window does not shrink
/// below it, and a workspace too small for it scrolls the editor rather
/// than squeezing it.
Size fxEditorMinSize(int kind) => switch (kind) {
  FxKind.contour => const Size(520, 270),
  FxKind.press || FxKind.sluice || FxKind.tide => const Size(470, 200),
  FxKind.ceiling || FxKind.tame => const Size(360, 200),
  FxKind.prism => const Size(460, 210),
  FxKind.trace => const Size(380, 210),
  FxKind.fork => const Size(300, 200),
  _ => const Size(274, 144),
};

/// Window chrome around an editor body: the header and the two rings.
const Size fxWindowChrome = Size(6, 36);

/// The smallest window per effect kind.
Size fxWindowMinSize(int kind) {
  final m = fxEditorMinSize(kind);
  return Size(m.width + fxWindowChrome.width, m.height + fxWindowChrome.height);
}

final fxWindowsProvider = NotifierProvider<FxWindows, List<FxWindow>>(FxWindows.new);

/// Effect editor windows, last = front.
class FxWindows extends Notifier<List<FxWindow>> {
  int _generation = 0;

  @override
  List<FxWindow> build() {
    // Another project's effects reuse ids: close every editor.
    ref.listen(projectProvider, (_, _) {
      final g = ref.read(projectProvider.notifier).generation;
      if (g == _generation) return;
      _generation = g;
      if (state.isNotEmpty) state = const [];
    });
    return const [];
  }

  bool isOpen(int effectId) => state.any((w) => w.effectId == effectId);

  /// Opens (or brings to front) the editor of an effect, cascading new
  /// windows inside [area].
  void open(int effectId, int kind, Size area) {
    if (isOpen(effectId)) {
      front(effectId);
      return;
    }
    final size = fxWindowSize(kind);
    final min = fxWindowMinSize(kind);
    final w = math.min(size.width, math.max(min.width, area.width - 16));
    final h = math.min(size.height, math.max(min.height, area.height - 16));
    final step = 24.0 * (state.length % 6);
    final left = ((area.width - w) / 2 + step).clamp(0.0, math.max(0.0, area.width - w)).toDouble();
    final top = ((area.height - h) / 4 + step).clamp(0.0, math.max(0.0, area.height - h)).toDouble();
    state = [...state, FxWindow(effectId: effectId, rect: Rect.fromLTWH(left, top, w, h))];
  }

  void close(int effectId) {
    if (isOpen(effectId)) state = [...state.where((w) => w.effectId != effectId)];
  }

  void front(int effectId) {
    final i = state.indexWhere((w) => w.effectId == effectId);
    if (i < 0 || i == state.length - 1) return;
    final w = state[i];
    state = [...state.where((x) => x.effectId != effectId), w];
  }

  void move(int effectId, Rect rect) => reshape(effectId, (_) => rect);

  /// Changes a window's rectangle from its current one. Drags go through
  /// here: several pointer moves can arrive within one frame, before the
  /// window rebuilds, and each must build on the last.
  void reshape(int effectId, Rect Function(Rect current) f) {
    state = [for (final w in state) w.effectId == effectId ? w.withRect(f(w.rect)) : w];
  }

  /// Closes windows whose effect is gone (removed, undone, new project).
  void retain(bool Function(int effectId) exists) {
    if (state.every((w) => exists(w.effectId))) return;
    state = [...state.where((w) => exists(w.effectId))];
  }

  void closeAll() => state = const [];
}
