import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Narration (spoken voice-over made by a speech service): the script, its
/// takes and the voice settings. It belongs to the project, so it is
/// saved in the `.mm6` file and edits to it can be undone.

/// Languages the narration panel offers. [code] is what projects store.
enum NarrationLanguage {
  auto('auto'),
  persian('fa'),
  english('en');

  const NarrationLanguage(this.code);
  final String code;

  static NarrationLanguage fromCode(Object? code) =>
      values.firstWhere((l) => l.code == code, orElse: () => NarrationLanguage.auto);
}

/// How pasted text becomes script lines.
enum NarrationSplit { lines, sentences, whole }

/// Where inserted lines land on the playlist.
enum NarrationPlacement {
  /// One after another from the playhead.
  playhead,

  /// Line n on the n-th marker from the playhead on; lines past the last
  /// marker follow one another.
  markers,
}

/// Voice settings used for new takes.
@immutable
class NarrationSettings {
  const NarrationSettings({
    this.language = NarrationLanguage.auto,
    this.voiceId = '',
    this.voiceName = '',
    this.speed = 1,
    this.steps = defaultSteps,
    this.seed = -1,
    this.preset = defaultPreset,
    this.split = NarrationSplit.lines,
    this.placement = NarrationPlacement.playhead,
    this.gapSecs = 0.5,
  });

  static const defaultSteps = 32;
  static const minSteps = 4;
  static const maxSteps = 64;
  static const minSpeed = 0.5;
  static const maxSpeed = 2.0;
  static const maxSeed = 4294967295;
  static const maxGapSecs = 10.0;
  static const defaultPreset = 'broadcast';

  final NarrationLanguage language;

  /// The service's voice ('' = its default voice) and the name it had when
  /// it was picked (shown while the service is unreachable).
  final String voiceId;
  final String voiceName;

  /// Speaking rate, 0.5 – 2 (1 = natural).
  final double speed;

  /// Quality: diffusion steps of the speech model (more = slower, cleaner).
  final int steps;

  /// −1 = a new random seed for every take; otherwise every take uses it.
  final int seed;

  /// Effect preset id of the service ('raw' = none).
  final String preset;
  final NarrationSplit split;
  final NarrationPlacement placement;

  /// Silence between lines placed one after another.
  final double gapSecs;

  bool get randomSeed => seed < 0;

  NarrationSettings copyWith({
    NarrationLanguage? language,
    String? voiceId,
    String? voiceName,
    double? speed,
    int? steps,
    int? seed,
    String? preset,
    NarrationSplit? split,
    NarrationPlacement? placement,
    double? gapSecs,
  }) => NarrationSettings(
    language: language ?? this.language,
    voiceId: voiceId ?? this.voiceId,
    voiceName: voiceName ?? this.voiceName,
    speed: (speed ?? this.speed).clamp(minSpeed, maxSpeed).toDouble(),
    steps: (steps ?? this.steps).clamp(minSteps, maxSteps),
    seed: (seed ?? this.seed).clamp(-1, maxSeed),
    preset: preset ?? this.preset,
    split: split ?? this.split,
    placement: placement ?? this.placement,
    gapSecs: (gapSecs ?? this.gapSecs).clamp(0.0, maxGapSecs).toDouble(),
  );

  Map<String, Object?> toJson() => {
    'lang': language.code,
    if (voiceId.isNotEmpty) 'voice': voiceId,
    if (voiceName.isNotEmpty) 'voiceName': voiceName,
    'speed': speed,
    'steps': steps,
    'seed': seed,
    'preset': preset,
    'split': split.name,
    'place': placement.name,
    'gap': gapSecs,
  };

  static NarrationSettings fromJson(Object? raw) {
    if (raw is! Map) return const NarrationSettings();
    final j = raw.cast<String, Object?>();
    double d(String k, double def) => switch (j[k]) {
      final num n when n.isFinite => n.toDouble(),
      _ => def,
    };
    int i(String k, int def) => (j[k] as num?)?.toInt() ?? def;
    final preset = j['preset'];
    return const NarrationSettings().copyWith(
      language: NarrationLanguage.fromCode(j['lang']),
      voiceId: j['voice'] as String? ?? '',
      voiceName: j['voiceName'] as String? ?? '',
      speed: d('speed', 1),
      steps: i('steps', defaultSteps),
      seed: i('seed', -1),
      preset: preset is String && preset.isNotEmpty ? preset : defaultPreset,
      split: NarrationSplit.values.asNameMap()[j['split']] ?? NarrationSplit.lines,
      placement: NarrationPlacement.values.asNameMap()[j['place']] ?? NarrationPlacement.playhead,
      gapSecs: d('gap', 0.5),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NarrationSettings &&
      language == other.language &&
      voiceId == other.voiceId &&
      voiceName == other.voiceName &&
      speed == other.speed &&
      steps == other.steps &&
      seed == other.seed &&
      preset == other.preset &&
      split == other.split &&
      placement == other.placement &&
      gapSecs == other.gapSecs;

  @override
  int get hashCode => Object.hash(language, voiceId, voiceName, speed, steps, seed, preset, split, placement, gapSecs);
}

/// One generated recording of a line, with what it was made from.
@immutable
class NarrationTake {
  const NarrationTake({
    required this.id,
    required this.sampleId,
    required this.text,
    required this.seconds,
    this.seed = -1,
    this.voiceId = '',
    this.voiceName = '',
    this.language = NarrationLanguage.auto,
    this.speed = 1,
    this.steps = NarrationSettings.defaultSteps,
    this.preset = NarrationSettings.defaultPreset,
    this.service = '',
    this.route = '',
    this.created,
  });

  final int id;

  /// `file:<absolute path>` of the WAV (`media:` inside a project file).
  final String sampleId;

  /// The line's text when the take was made.
  final String text;
  final double seconds;

  /// The seed the service used (−1 = not reported).
  final int seed;
  final String voiceId;
  final String voiceName;
  final NarrationLanguage language;
  final double speed;
  final int steps;
  final String preset;

  /// Which service and which of its routes made it.
  final String service;
  final String route;
  final DateTime? created;

  String? get path => sampleId.startsWith('file:') ? sampleId.substring(5) : null;

  NarrationTake copyWith({int? id, String? sampleId}) => NarrationTake(
    id: id ?? this.id,
    sampleId: sampleId ?? this.sampleId,
    text: text,
    seconds: seconds,
    seed: seed,
    voiceId: voiceId,
    voiceName: voiceName,
    language: language,
    speed: speed,
    steps: steps,
    preset: preset,
    service: service,
    route: route,
    created: created,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'sample': sampleId,
    'text': text,
    'secs': seconds,
    if (seed >= 0) 'seed': seed,
    if (voiceId.isNotEmpty) 'voice': voiceId,
    if (voiceName.isNotEmpty) 'voiceName': voiceName,
    'lang': language.code,
    'speed': speed,
    'steps': steps,
    'preset': preset,
    if (service.isNotEmpty) 'service': service,
    if (route.isNotEmpty) 'route': route,
    if (created != null) 'at': created!.toUtc().toIso8601String(),
  };

  static NarrationTake? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, Object?>();
    final id = (j['id'] as num?)?.toInt();
    final sample = j['sample'];
    if (id == null || sample is! String || sample.isEmpty) return null;
    final secs = (j['secs'] as num?)?.toDouble() ?? 0;
    return NarrationTake(
      id: id,
      sampleId: sample,
      text: j['text'] as String? ?? '',
      seconds: secs.isFinite ? math.max(0, secs) : 0,
      seed: (j['seed'] as num?)?.toInt() ?? -1,
      voiceId: j['voice'] as String? ?? '',
      voiceName: j['voiceName'] as String? ?? '',
      language: NarrationLanguage.fromCode(j['lang']),
      speed: ((j['speed'] as num?)?.toDouble() ?? 1).clamp(NarrationSettings.minSpeed, NarrationSettings.maxSpeed),
      steps: ((j['steps'] as num?)?.toInt() ?? NarrationSettings.defaultSteps).clamp(
        NarrationSettings.minSteps,
        NarrationSettings.maxSteps,
      ),
      preset: j['preset'] as String? ?? NarrationSettings.defaultPreset,
      service: j['service'] as String? ?? '',
      route: j['route'] as String? ?? '',
      created: DateTime.tryParse(j['at'] as String? ?? ''),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NarrationTake &&
      id == other.id &&
      sampleId == other.sampleId &&
      text == other.text &&
      seconds == other.seconds &&
      seed == other.seed &&
      voiceId == other.voiceId &&
      voiceName == other.voiceName &&
      language == other.language &&
      speed == other.speed &&
      steps == other.steps &&
      preset == other.preset &&
      service == other.service &&
      route == other.route &&
      created == other.created;

  @override
  int get hashCode => Object.hash(
    id,
    sampleId,
    text,
    seconds,
    seed,
    voiceId,
    voiceName,
    language,
    speed,
    steps,
    preset,
    service,
    route,
    created,
  );
}

/// One line of the script: a sentence or a paragraph that becomes one
/// clip, with the takes made of it.
@immutable
class NarrationLine {
  const NarrationLine({required this.id, required this.text, this.takes = const [], this.selected = -1});

  final int id;
  final String text;

  /// Oldest first.
  final List<NarrationTake> takes;

  /// Id of the take that is used; −1 = the newest one.
  final int selected;

  /// The take that is inserted and previewed.
  NarrationTake? get take {
    if (takes.isEmpty) return null;
    for (final t in takes) {
      if (t.id == selected) return t;
    }
    return takes.last;
  }

  /// The chosen take was made from other text.
  bool get outdated => take != null && take!.text != text;

  NarrationLine copyWith({String? text, List<NarrationTake>? takes, int? selected}) =>
      NarrationLine(id: id, text: text ?? this.text, takes: takes ?? this.takes, selected: selected ?? this.selected);

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    if (selected >= 0) 'sel': selected,
    if (takes.isNotEmpty) 'takes': [for (final t in takes) t.toJson()],
  };

  static NarrationLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, Object?>();
    final id = (j['id'] as num?)?.toInt();
    if (id == null) return null;
    return NarrationLine(
      id: id,
      text: j['text'] as String? ?? '',
      takes: List.unmodifiable([for (final t in (j['takes'] as List? ?? const [])) ?NarrationTake.fromJson(t)]),
      selected: (j['sel'] as num?)?.toInt() ?? -1,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NarrationLine &&
      id == other.id &&
      text == other.text &&
      selected == other.selected &&
      listEquals(takes, other.takes);

  @override
  int get hashCode => Object.hash(id, text, selected, Object.hashAll(takes));
}

/// The narration of a project.
@immutable
class NarrationScript {
  const NarrationScript({this.lines = const [], this.settings = const NarrationSettings()});

  final List<NarrationLine> lines;
  final NarrationSettings settings;

  bool get isEmpty => lines.isEmpty && settings == const NarrationSettings();

  NarrationLine? line(int id) {
    for (final l in lines) {
      if (l.id == id) return l;
    }
    return null;
  }

  int indexOf(int id) => lines.indexWhere((l) => l.id == id);

  /// Every take of every line.
  Iterable<NarrationTake> get takes => lines.expand((l) => l.takes);

  NarrationScript copyWith({List<NarrationLine>? lines, NarrationSettings? settings}) =>
      NarrationScript(lines: lines ?? this.lines, settings: settings ?? this.settings);

  NarrationScript updateLine(int id, NarrationLine Function(NarrationLine) f) {
    var changed = false;
    final next = [
      for (final l in lines)
        if (l.id == id)
          () {
            final n = f(l);
            if (n != l) changed = true;
            return n;
          }()
        else
          l,
    ];
    return changed ? copyWith(lines: List.unmodifiable(next)) : this;
  }

  /// Take sample ids passed through [map] (null keeps one); identical when
  /// nothing changes.
  NarrationScript mapSamples(String? Function(String id) map) {
    var changed = false;
    final next = <NarrationLine>[];
    for (final l in lines) {
      var lineChanged = false;
      final takes = <NarrationTake>[];
      for (final t in l.takes) {
        final id = map(t.sampleId);
        if (id == null || id == t.sampleId) {
          takes.add(t);
        } else {
          takes.add(t.copyWith(sampleId: id));
          lineChanged = true;
        }
      }
      if (lineChanged) {
        changed = true;
        next.add(l.copyWith(takes: List.unmodifiable(takes)));
      } else {
        next.add(l);
      }
    }
    return changed ? copyWith(lines: List.unmodifiable(next)) : this;
  }

  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'lines': [for (final l in lines) l.toJson()],
  };

  static NarrationScript fromJson(Object? raw) {
    if (raw is! Map) return const NarrationScript();
    final j = raw.cast<String, Object?>();
    final seen = <int>{};
    return NarrationScript(
      settings: NarrationSettings.fromJson(j['settings']),
      lines: List.unmodifiable([
        for (final l in (j['lines'] as List? ?? const []))
          if (NarrationLine.fromJson(l) case final line? when seen.add(line.id)) line,
      ]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NarrationScript && settings == other.settings && listEquals(lines, other.lines);

  @override
  int get hashCode => Object.hash(settings, Object.hashAll(lines));
}

/// Splits pasted text into script lines: at line breaks, at sentence ends
/// (also at line breaks), or not at all. Blank parts are left out.
List<String> splitScript(String text, NarrationSplit mode) {
  final norm = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  switch (mode) {
    case NarrationSplit.whole:
      final t = norm.trim();
      return t.isEmpty ? const [] : [t];
    case NarrationSplit.lines:
      return [
        for (final l in norm.split('\n'))
          if (l.trim().isNotEmpty) l.trim(),
      ];
    case NarrationSplit.sentences:
      final out = <String>[];
      for (final para in norm.split('\n')) {
        out.addAll(_sentences(para));
      }
      return out;
  }
}

/// Sentence ends: . ! ? … and the Persian/Arabic question mark and full
/// stop, with closing quotes or brackets kept. A full stop between digits
/// (3.5) or before a letter (e.g.) does not end a sentence.
final _sentenceEnd = RegExp(r'''([.!?…؟۔]+)(["'»”’)\]]*)(?=\s|$)''');

List<String> _sentences(String para) {
  final out = <String>[];
  var start = 0;
  for (final m in _sentenceEnd.allMatches(para)) {
    final piece = para.substring(start, m.end).trim();
    if (piece.isNotEmpty) out.add(piece);
    start = m.end;
  }
  final rest = para.substring(start).trim();
  if (rest.isNotEmpty) out.add(rest);
  return out;
}
