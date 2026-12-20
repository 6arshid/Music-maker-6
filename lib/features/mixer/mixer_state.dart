import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../model/mixer.dart';
import '../workspace/windows_state.dart' show pluginFxWindow, pluginFxWindowMin, windowChrome;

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

/// Default editor size per effect kind.
Size fxWindowSize(int kind) => switch (kind) {
  FxKind.contour => const Size(700, 440),
  FxKind.press || FxKind.sluice => const Size(680, 340),
  FxKind.ceiling || FxKind.tide || FxKind.tame => const Size(600, 320),
  FxKind.prism => const Size(660, 380),
  FxKind.trace => const Size(540, 380),
  FxKind.fork => const Size(420, 320),
  FxKind.kiln => const Size(640, 340),
  pluginFxKind => pluginFxWindow,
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
  FxKind.kiln => const Size(540, 250),
  _ => const Size(274, 144),
};

/// The smallest window per effect kind.
Size fxWindowMinSize(int kind) {
  if (kind == pluginFxKind) return pluginFxWindowMin;
  final m = fxEditorMinSize(kind);
  return Size(m.width + windowChrome.width, m.height + windowChrome.height);
}
