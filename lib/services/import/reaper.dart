import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../model/project.dart';
import 'draft.dart';
import 'equivalents.dart';
import 'plugin_state.dart';
import 'samples.dart';

/// Reads a REAPER project (`.rpp`): a tree of text lines, with positions in
/// seconds.
DraftSong readReaper(Uint8List bytes, {required String folder, List<String> libraries = const []}) {
  final root = parseRpp(utf8.decode(bytes, allowMalformed: true));
  if (root.name != 'REAPER_PROJECT') throw const FormatException('not a REAPER project');
  return _Reaper(root, folder, libraries).read();
}

/// `<NAME a b c` with the lines up to its `>`.
class RppNode {
  RppNode(this.words);

  /// The words of its first line, the name among them.
  final List<String> words;

  /// Lines and blocks in order; a line is a node without any.
  final List<RppNode> children = [];
  String raw = '';

  String get name => words.isEmpty ? '' : words.first;

  RppNode? child(String name) {
    for (final c in children) {
      if (c.name == name) return c;
    }
    return null;
  }

  Iterable<RppNode> all(String name) => children.where((c) => c.name == name);

  String word(int i) => i < words.length ? words[i] : '';

  double number(int i, [double def = 0]) {
    final v = double.tryParse(word(i));
    return v == null || !v.isFinite ? def : v;
  }
}

RppNode parseRpp(String text) {
  final stack = <RppNode>[RppNode(const [])];
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line == '>') {
      if (stack.length > 1) stack.removeLast();
      continue;
    }
    final block = line.startsWith('<');
    final node = RppNode(_words(block ? line.substring(1) : line))..raw = line;
    stack.last.children.add(node);
    if (block) stack.add(node);
  }
  return stack.first.children.firstOrNull ?? RppNode(const []);
}

/// Words between spaces; one with spaces stands in quotes of any kind.
List<String> _words(String line) {
  final out = <String>[];
  var i = 0;
  while (i < line.length) {
    final c = line[i];
    if (c == ' ' || c == '\t') {
      i++;
      continue;
    }
    if (c == '"' || c == "'" || c == '`') {
      final end = line.indexOf(c, i + 1);
      out.add(line.substring(i + 1, end < 0 ? line.length : end));
      i = end < 0 ? line.length : end + 1;
    } else {
      var end = i;
      while (end < line.length && line[end] != ' ' && line[end] != '\t') {
        end++;
      }
      out.add(line.substring(i, end));
      i = end;
    }
  }
  return out;
}

/// Seconds ↔ ticks of a song whose tempo may change.
class TempoMap {
  /// [points] are (second, BPM, glides to the next one).
  TempoMap(double tempo, [List<(double, double, bool)> points = const []])
    : _points = points.isEmpty ? [(0, tempo, false)] : points {
    var beats = 0.0;
    for (var i = 0; i < _points.length; i++) {
      if (i > 0) beats += _beats(i - 1, _points[i].$1 - _points[i - 1].$1);
      _at.add(beats);
    }
  }

  final List<(double, double, bool)> _points;
  final List<double> _at = [];

  double _beats(int i, double seconds) {
    final (from, bpm, glides) = _points[i];
    if (!glides || i + 1 >= _points.length) return bpm * seconds / 60;
    final (to, next, _) = _points[i + 1];
    final slope = to <= from ? 0.0 : (next - bpm) / (to - from);
    return (bpm + slope * seconds / 2) * seconds / 60;
  }

  int tick(double second) {
    var i = _points.length - 1;
    while (i > 0 && _points[i].$1 > second) {
      i--;
    }
    return ((_at[i] + _beats(i, second - _points[i].$1)) * ppq).round();
  }
}

class _Track {
  _Track(this.node, this.name, this.insert);

  final RppNode node;
  final String name;
  final DraftInsert insert;
  _Track? parent;
  DraftChannel? channel;
}

class _Reaper {
  _Reaper(this.root, String folder, List<String> libraries) {
    samples = SampleFinder(song, folder, libraries: libraries);
  }

  final RppNode root;
  final song = DraftSong('REAPER');
  late final SampleFinder samples;
  late final TempoMap time;
  final pools = <String, RppNode>{};

  /// Envelopes wait until the length of the song is known.
  final envelopes = <void Function()>[];

  DraftSong read() {
    final tempo = root.child('TEMPO');
    song
      ..tempo = tempo?.number(1, 120) ?? 120
      ..beatsPerBar = (tempo?.number(2, 4) ?? 4).round().clamp(1, 32)
      ..beatUnit = (tempo?.number(3, 4) ?? 4).round().clamp(1, 32);
    _tempo();
    final master = root.child('MASTER_VOLUME');
    if (master != null) {
      song.master
        ..gain = master.number(1, 1)
        ..pan = master.number(2);
    }
    song.master.mute = (root.child('MASTERMUTESOLO')?.number(1) ?? 0).round() & 1 == 1;
    _effects(root.child('MASTERFXLIST'), song.master);

    final tracks = <_Track>[];
    final folders = <_Track>[];
    for (final t in root.all('TRACK')) {
      final name = t.child('NAME')?.word(1) ?? '';
      final volume = t.child('VOLPAN');
      final mute = t.child('MUTESOLO');
      final insert = DraftInsert(name)
        ..gain = (volume?.number(1, 1) ?? 1).abs()
        ..pan = volume?.number(2) ?? 0
        ..invert = (t.child('IPHASE')?.number(1) ?? 0) != 0
        ..mute = (mute?.number(1) ?? 0) != 0
        ..solo = (mute?.number(2) ?? 0) != 0;
      final x = _Track(t, name, insert)..parent = folders.lastOrNull;
      if ((t.child('MAINSEND')?.number(1, 1) ?? 1) != 0) {
        insert.routes = [DraftRoute(x.parent?.insert ?? song.master)];
      }
      song.inserts.add(insert);
      tracks.add(x);
      final bus = t.child('ISBUS');
      switch (bus?.number(1).round()) {
        case 1:
          folders.add(x);
        case 2:
          for (var n = -bus!.number(2).round(); n > 0 && folders.isNotEmpty; n--) {
            folders.removeLast();
          }
      }
    }
    for (final x in tracks) {
      x.channel = _effects(x.node.child('FXCHAIN'), x.insert, instrument: x.name);
      _envelopes(x);
    }
    for (final x in tracks) {
      for (final r in x.node.all('AUXRECV')) {
        final from = r.number(1, -1).round();
        if (from < 0 || from >= tracks.length || r.number(5) != 0 || r.number(8) < 0) continue;
        tracks[from].insert.routes.add(DraftRoute(x.insert, level: r.number(3, 1).abs()));
      }
    }
    for (final x in tracks) {
      _items(x, tracks);
    }
    final named = <String>{};
    for (final m in root.all('MARKER')) {
      // A region is written twice: where it starts and where it ends.
      if (m.number(4) != 0 && !named.add(m.word(1))) continue;
      song.markers.add((tick: time.tick(m.number(2)), name: m.word(3).isEmpty ? m.word(1) : m.word(3)));
    }
    for (final e in envelopes) {
      e();
    }
    return song;
  }

  int get _end => song.clips.fold(ppq * 4, (m, c) => math.max(m, c.start + c.length));

  void _tempo() {
    final points = <(double, double, bool)>[];
    final ticks = <DraftPoint>[];
    for (final pt in root.child('TEMPOENVEX')?.all('PT') ?? const <RppNode>[]) {
      final bpm = pt.number(2);
      if (bpm <= 0) continue;
      points.add((pt.number(1), bpm, pt.number(3).round() == 0));
      final signature = pt.number(4).round();
      if (signature > 0) {
        final count = signature & 0xFFFF, unit = signature >> 16;
        if (points.length == 1 && count > 0 && unit > 0) {
          song
            ..beatsPerBar = count.clamp(1, 32)
            ..beatUnit = unit.clamp(1, 32);
        } else if (count != song.beatsPerBar || unit != song.beatUnit) {
          song.note(RemarkKind.signature, '$count/$unit');
        }
      }
    }
    time = TempoMap(song.tempo, points);
    if (points.isEmpty) return;
    song.tempo = points.first.$2;
    if (points.every((x) => x.$2 == points.first.$2)) return;
    for (final (at, bpm, glides) in points) {
      ticks.add((tick: time.tick(at), value: bpm, curve: glides ? AutoCurve.linear : AutoCurve.step));
    }
    envelopes.add(() {
      final track = DraftTrack('Tempo');
      song.tracks.add(track);
      song.clips.add(
        DraftClip.automation(
          track,
          (owner: song, field: ''),
          ticks,
          start: 0,
          length: math.max(_end, ticks.last.tick + 1),
        )..name = 'Tempo',
      );
    });
  }

  // ---- Effects --------------------------------------------------------------------

  /// Puts the effects of [chain] on [insert]. The first instrument becomes a
  /// channel, if one is wanted ([instrument] is its name).
  DraftChannel? _effects(RppNode? chain, DraftInsert insert, {String? instrument}) {
    DraftChannel? channel;
    var bypass = false;
    DraftEffect? last;
    for (final x in chain?.children ?? const <RppNode>[]) {
      switch (x.name) {
        case 'BYPASS':
          bypass = x.number(1) != 0 || x.number(2) != 0;
          last = null;
        case 'WET':
          last?.mix = x.number(1, 1).clamp(0.0, 1.0).toDouble();
        case 'PARMENV':
          if (last?.plugin?.format == 'vst2') {
            final index = int.tryParse(x.word(1).split(':').first);
            if (index != null) _parameter(x, last!, last.plugin!, index);
          } else if (channel?.plugin?.format == 'vst2' && last == null) {
            final index = int.tryParse(x.word(1).split(':').first);
            if (index != null) _parameter(x, channel!, channel.plugin!, index);
          } else if (x.all('PT').length > 1) {
            song.note(RemarkKind.automation, '${insert.name}: ${x.word(5).isEmpty ? x.word(1) : x.word(5)}');
          }
        case 'VST' || 'CLAP' || 'AU' || 'JS' || 'DX':
          final plays = RegExp('^(VST3?|CLAP|AU|DX)i:').hasMatch(x.word(1));
          if (plays && instrument != null && channel == null) {
            channel = DraftChannel(instrument)..insert = insert;
            _instrument(channel, x);
            song.channels.add(channel);
            last = null;
            if (bypass) channel.params = channel.params.copyWith(mute: true);
            continue;
          }
          last = _effect(x);
          if (last == null) continue;
          last.on = !bypass;
          insert.effects.add(last);
      }
    }
    return channel;
  }

  static final _shown = RegExp(r'^(?:[A-Z0-9]+i?: )?(.*?)(?: \(([^()]*)\))?(?: \(\d+ (?:out|in)[^()]*\))?$');

  DraftEffect? _effect(RppNode x) {
    final m = _shown.firstMatch(x.word(1));
    final name = m?[1] ?? x.word(1), vendor = m?[2] ?? '';
    if (x.name == 'JS') {
      if (x.word(1).toLowerCase().contains('midi')) {
        song.note(RemarkKind.dropped, x.word(1));
        return null;
      }
      return song.effectLike(x.word(1));
    }
    if (vendor == 'Cockos' || x.name == 'AU' || x.name == 'DX') return song.effectLike(name);
    return DraftEffect.plugin(_plugin(x, name, vendor));
  }

  void _instrument(DraftChannel channel, RppNode x) {
    final m = _shown.firstMatch(x.word(1));
    final name = m?[1] ?? x.word(1), vendor = m?[2] ?? '';
    if (name.startsWith('ReaSamplOmatic')) {
      final file = RegExp(
        r'[^\x00-\x1f]{3,}\.(?:wav|mp3|flac|ogg|aiff?)',
        caseSensitive: false,
      ).firstMatch(latin1.decode(_data(x)))?[0];
      if (file != null) {
        channel
          ..sampleId = samples.idOf(file)
          ..params = channel.params.copyWith(oneShot: true);
        return;
      }
    }
    if (vendor == 'Cockos' || x.name == 'AU' || x.name == 'DX') {
      song.instrumentLike(channel, name);
    } else {
      channel.plugin = _plugin(x, name, vendor);
    }
  }

  /// Every line of it is base64 by itself.
  static Uint8List _data(RppNode x) {
    final out = BytesBuilder(copy: false);
    for (final line in x.children.where((c) => c.children.isEmpty)) {
      try {
        out.add(base64Decode(base64.normalize(line.raw)));
      } on FormatException {
        // A line that says something else.
      }
    }
    return out.takeBytes();
  }

  DraftPlugin _plugin(RppNode x, String name, String vendor) {
    if (x.name == 'CLAP') {
      final state = x.child('STATE');
      return DraftPlugin(
        format: 'clap',
        id: x.word(2),
        name: name,
        vendor: vendor,
        state: state == null ? null : _data(state),
      );
    }
    final file = x.word(2);
    final number = RegExp(r'^(-?\d+)').firstMatch(x.word(5))?[1];
    final data = _data(x);
    final settings = _settings(data);
    final longId = RegExp(r'\{([0-9A-Fa-f]{32})\}').firstMatch(x.raw)?[1]?.toUpperCase();
    if (longId != null || x.word(1).startsWith('VST3')) {
      return DraftPlugin(
        format: 'vst3',
        id: longId ?? '',
        name: name,
        vendor: vendor,
        path: file,
        state: longId == null || settings == null ? null : _vst3(longId, settings),
      );
    }
    final id =
        int.tryParse(number ?? '') ?? (data.length >= 4 ? ByteData.sublistView(data).getInt32(0, Endian.little) : 0);
    return DraftPlugin(
      format: 'vst2',
      id: id == 0 ? '' : vst2Id(id),
      name: name,
      vendor: vendor,
      path: file,
      state: settings == null || settings.isEmpty ? null : vst2Bank(id, settings),
    );
  }

  /// The plugin's own part: after the number of the plugin and its pins
  /// come its size and two more numbers, behind it the name of the preset.
  static Uint8List? _settings(Uint8List data) {
    final view = ByteData.sublistView(data);
    var at = 8;
    for (var side = 0; side < 2; side++) {
      if (at + 4 > data.length) return null;
      final pins = view.getUint32(at, Endian.little);
      if (pins > 1024) return null;
      at += 4 + 8 * pins;
    }
    if (at + 12 > data.length) return null;
    final size = view.getUint32(at, Endian.little);
    at += 12;
    return at + size > data.length ? null : Uint8List.sublistView(data, at, at + size);
  }

  static Uint8List? _vst3(String id, Uint8List data) {
    final view = ByteData.sublistView(data);
    final parts = <Uint8List>[];
    for (var at = 0; at + 8 <= data.length && parts.length < 2;) {
      final size = view.getUint32(at, Endian.little);
      if (at + 8 + size > data.length) break;
      parts.add(Uint8List.sublistView(data, at + 8, at + 8 + size));
      at += 8 + size;
    }
    return parts.isEmpty ? null : vst3Preset(id, parts.first, parts.length > 1 ? parts[1] : const []);
  }

  // ---- Envelopes --------------------------------------------------------------------

  static AutoCurve _shape(double shape) => switch (shape.round()) {
    1 => AutoCurve.step,
    2 => AutoCurve.smooth,
    _ => AutoCurve.linear,
  };

  void _envelope(RppNode x, DraftTarget target, String name, {double scale = 1}) {
    if ((x.child('ACT')?.number(1, 1) ?? 1) == 0) return;
    final points = [
      for (final pt in x.all('PT'))
        (tick: math.max(0, time.tick(pt.number(1))), value: pt.number(2) * scale, curve: _shape(pt.number(3))),
    ];
    // A flat one changes nothing but the level.
    if (points.isEmpty || points.every((x) => x.value == scale)) return;
    envelopes.add(() {
      final track = DraftTrack(name);
      song.tracks.add(track);
      song.clips.add(
        DraftClip.automation(track, target, points, start: 0, length: math.max(_end, points.last.tick + 1))
          ..name = name,
      );
    });
  }

  void _envelopes(_Track x) {
    for (final (key, field) in const [('VOLENV2', 'vol'), ('VOLENV', 'vol'), ('PANENV2', 'pan'), ('PANENV', 'pan')]) {
      final e = x.node.child(key);
      // The fader goes on working on top of the envelope there.
      if (e != null) _envelope(e, (owner: x.insert, field: field), x.name, scale: field == 'vol' ? x.insert.gain : 1);
    }
  }

  void _parameter(RppNode x, Object owner, DraftPlugin plugin, int index) {
    final name = x.word(5);
    plugin.params[index] = PluginParamRange(name.isEmpty ? '$index' : name, 0, 1);
    _envelope(x, (owner: owner, field: '$index'), '${plugin.name}: $name');
  }

  // ---- Items ------------------------------------------------------------------------

  void _items(_Track x, List<_Track> tracks) {
    DraftTrack? row;
    for (final item in x.node.all('ITEM')) {
      final take = _take(item);
      final source = take.lastWhere((c) => c.name == 'SOURCE', orElse: () => RppNode(const []));
      if (source.words.isEmpty) continue;
      RppNode? line(String name) => take.where((c) => c.name == name).firstOrNull ?? item.child(name);
      final track = row ??= DraftTrack(x.name)..insert = x.insert;
      if (!song.tracks.contains(track)) song.tracks.add(track);
      final position = item.child('POSITION')?.number(1) ?? 0;
      final length = item.child('LENGTH')?.number(1) ?? 0;
      final start = math.max(0, time.tick(position));
      final end = time.tick(position + length);
      if (end <= start) continue;
      final rateLine = line('PLAYRATE');
      final rate = (rateLine?.number(1, 1) ?? 1).clamp(0.01, 100.0).toDouble();
      final offset = line('SOFFS');
      final looped = (item.child('LOOP')?.number(1) ?? 0) != 0;
      final muted = (item.child('MUTE')?.number(1) ?? 0) != 0;
      final name = line('NAME')?.word(1) ?? '';
      if (source.word(1).startsWith('MIDI')) {
        final pattern = _pattern(source, _channelOf(x, tracks), name, rate, position);
        if (pattern == null) continue;
        final skipped = offset == null
            ? 0
            : offset.words.length > 2
            ? (offset.number(2) * ppq / rate).round()
            : (offset.number(1) / rate * song.tempo / 60 * ppq).round();
        song.patterns.add(pattern);
        song.clips.add(
          DraftClip.pattern(
            track,
            pattern,
            start: start,
            length: looped ? end - start : math.min(end - start, math.max(1, pattern.length - skipped)),
            offset: math.max(0, skipped),
          )..muted = muted,
        );
      } else {
        _audio(item, source, track, line, start, end, length, rate, name, muted, looped);
      }
    }
  }

  /// The lines of the take that plays.
  static List<RppNode> _take(RppNode item) {
    final takes = <List<RppNode>>[[]];
    var chosen = 0;
    for (final c in item.children) {
      if (c.name == 'TAKE') {
        takes.add([]);
        if (c.word(1) == 'SEL') chosen = takes.length - 1;
      } else {
        takes.last.add(c);
      }
    }
    return takes[chosen];
  }

  /// What plays the notes of [x]: its own instrument, or that of a track
  /// they get to.
  DraftChannel _channelOf(_Track x, List<_Track> tracks) {
    final seen = {x};
    final next = [x];
    while (next.isNotEmpty) {
      final here = next.removeAt(0);
      if (here.channel case final c?) return c;
      final index = tracks.indexOf(here);
      bool receives(_Track to) => to.node
          .all('AUXRECV')
          .any((r) => r.number(1, -1).round() == index && r.number(5) == 0 && r.number(11).round() & 31 != 31);
      next.addAll([...tracks.where(receives), ?here.parent].where(seen.add));
    }
    final channel = DraftChannel(x.name)..insert = x.insert;
    song.silent(channel);
    song.channels.add(channel);
    return x.channel = channel;
  }

  DraftPattern? _pattern(RppNode source, DraftChannel channel, String name, double rate, double position) {
    var events = source;
    final pool = source.child('POOLEDEVTS')?.word(1);
    final head = source.child('HASDATA');
    if (head != null && pool != null) pools[pool] = source;
    if (head == null && pool != null) events = pools[pool] ?? source;
    final resolution = events.child('HASDATA')?.number(2, 960) ?? 960;
    if (events.child('HASDATA') == null) {
      if (source.child('FILE') != null) song.note(RemarkKind.dropped, source.child('FILE')!.word(1));
      return null;
    }
    final scale = ppq / resolution / rate;
    final pattern = DraftPattern(name, shared: true);
    final sounding = <int, (int, int)>{};
    var at = 0;
    void end(int key) {
      final on = sounding.remove(key);
      if (on == null) return;
      final (start, velocity) = on;
      pattern.add(
        channel,
        Note(
          start: (start * scale).round(),
          length: math.max(1, ((at - start) * scale).round()),
          key: key & 0x7F,
          velocity: velocity / 127,
        ),
      );
    }

    for (final e in events.children) {
      switch (e.name) {
        case 'X' || 'x' || 'Xm' || 'xm':
          at += e.number(1).round();
        case 'E' || 'e' || 'Em' || 'em':
          at += e.number(1).round();
          final status = int.tryParse(e.word(2), radix: 16) ?? 0;
          final key = (int.tryParse(e.word(3), radix: 16) ?? 0) & 0x7F;
          final velocity = (int.tryParse(e.word(4), radix: 16) ?? 0) & 0x7F;
          final slot = (status & 15) << 7 | key;
          if (status & 0xF0 == 0x90 && velocity > 0) {
            end(slot);
            if (!e.name.endsWith('m')) sounding[slot] = (at, velocity);
          } else if (status & 0xF0 == 0x80 || status & 0xF0 == 0x90) {
            end(slot);
          }
      }
    }
    sounding.keys.toList().forEach(end);
    if (pattern.notes.isEmpty) return null;
    // The last event marks the end.
    pattern.length = math.max(1, (at * scale).round());
    return pattern;
  }

  void _audio(
    RppNode item,
    RppNode source,
    DraftTrack track,
    RppNode? Function(String) line,
    int start,
    int end,
    double seconds,
    double rate,
    String name,
    bool muted,
    bool looped,
  ) {
    var file = source.child('FILE');
    var from = 0.0;
    double? whole;
    if (source.word(1) == 'SECTION') {
      from = source.child('STARTPOS')?.number(1) ?? 0;
      whole = source.child('LENGTH')?.number(1);
      file = source.child('SOURCE')?.child('FILE');
    }
    if (file == null) {
      song.note(RemarkKind.dropped, name.isEmpty ? source.word(1) : name);
      return;
    }
    final id = samples.idOf(file.word(1));
    final pitchLine = line('PLAYRATE');
    final keepsPitch = (pitchLine?.number(2, 1) ?? 1) != 0;
    final own = item.child('VOLPAN');
    final later = line('TAKEVOLPAN');
    final gain = (own?.number(1, 1) ?? 1) * (later?.number(2, 1) ?? own?.number(3, 1) ?? 1).abs();
    double fade(String key) {
      final f = item.child(key);
      return f == null ? 0 : math.max(f.number(2), f.number(3));
    }

    DraftClip clip(int start, int length, double offset) => DraftClip.audio(track, id, start: start, length: length)
      ..name = name.isEmpty ? p.basenameWithoutExtension(SampleFinder.nameOf(file!.word(1))) : name
      ..sourceOffset = offset
      ..gain = gain
      ..pitch = pitchLine?.number(3) ?? 0
      ..mode = rate == 1
          ? StretchMode.off
          : keepsPitch
          ? StretchMode.stretch
          : StretchMode.resample
      ..timeRatio = 1 / rate
      ..muted = muted;

    final offset = line('SOFFS')?.number(1) ?? 0;
    final ticksPerSecond = (end - start) / seconds;
    final made = <DraftClip>[];
    whole ??= looped ? secondsOf(id) : null;
    if (looped && whole != null && whole > 0.01 && (offset % whole) + seconds * rate > whole + 0.001) {
      // The sound starts over until the item ends.
      var at = 0.0;
      var inside = offset % whole;
      while (at < seconds - 1e-6 && made.length < 4096) {
        final piece = math.min((whole - inside) / rate, seconds - at);
        final a = start + (at * ticksPerSecond).round(), b = start + ((at + piece) * ticksPerSecond).round();
        if (b > a) made.add(clip(a, b - a, from + inside));
        at += piece;
        inside = 0;
      }
    } else {
      made.add(clip(start, end - start, from + offset));
    }
    if (made.isEmpty) return;
    made.first.fadeIn = (fade('FADEIN') * ticksPerSecond).round();
    made.last.fadeOut = (fade('FADEOUT') * ticksPerSecond).round();
    song.clips.addAll(made);
  }
}
