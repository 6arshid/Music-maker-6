import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Standard MIDI files: reads types 0, 1 and 2, writes type 1.

class MidiFormatException implements Exception {
  const MidiFormatException(this.message);
  final String message;

  @override
  String toString() => 'MidiFormatException: $message';
}

@immutable
class MidiNote {
  const MidiNote({
    required this.start,
    required this.length,
    required this.key,
    required this.velocity,
    this.pan = 0,
    this.slide = false,
  });

  /// Ticks of the file's resolution.
  final int start;
  final int length;
  final int key;

  /// 1..127.
  final int velocity;

  /// -1..1, and whether it bends the note before it. MIDI files have
  /// neither; the scores of other programs do.
  final double pan;
  final bool slide;

  int get end => start + length;

  @override
  bool operator ==(Object other) =>
      other is MidiNote &&
      other.start == start &&
      other.length == length &&
      other.key == key &&
      other.velocity == velocity &&
      other.pan == pan &&
      other.slide == slide;

  @override
  int get hashCode => Object.hash(start, length, key, velocity, pan, slide);

  @override
  String toString() => 'MidiNote($start+$length k$key v$velocity)';
}

/// One instrument part: the notes of one MIDI channel in one track.
@immutable
class MidiPart {
  const MidiPart({
    required this.name,
    required this.channel,
    required this.notes,
    this.program,
    this.bank = 0,
    this.volume,
    this.pan,
  });

  final String name;

  /// 0..15 (9 = General MIDI drums).
  final int channel;
  final List<MidiNote> notes;

  /// General MIDI program 0..127, if set.
  final int? program;

  /// Bank select (MSB × 128 + LSB).
  final int bank;

  /// Controller 7 and 10 (0..127), if set.
  final int? volume;
  final int? pan;

  bool get isDrums => channel == 9;
}

@immutable
class MidiSong {
  const MidiSong({
    this.ppq = 960,
    this.name = '',
    this.tempos = const [],
    this.beatsPerBar,
    this.beatUnit,
    this.markers = const [],
    this.parts = const [],
  });

  /// Ticks per quarter note.
  final int ppq;
  final String name;

  /// Tempo changes (tick, BPM), by tick.
  final List<(int, double)> tempos;
  final int? beatsPerBar;
  final int? beatUnit;
  final List<(int, String)> markers;
  final List<MidiPart> parts;

  /// The tempo at the start (the first change), if the file has one.
  double? get tempo => tempos.isEmpty ? null : tempos.first.$2;

  int get noteCount => parts.fold(0, (n, p) => n + p.notes.length);

  int get endTick => parts.fold(0, (e, p) => p.notes.fold(e, (e2, n) => math.max(e2, n.end)));
}

// ---- writing ------------------------------------------------------------

/// A type 1 file: a conductor track (name, tempo, time signature,
/// markers), then one track per part.
Uint8List encodeMidi(MidiSong song) {
  final out = BytesBuilder(copy: false);
  void u32(int v) => out.add([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]);
  void u16(int v) => out.add([(v >> 8) & 0xff, v & 0xff]);
  out.add(ascii.encode('MThd'));
  u32(6);
  u16(1);
  u16(1 + song.parts.length);
  u16(song.ppq.clamp(1, 0x7fff));

  final conductor = _TrackWriter();
  if (song.name.isNotEmpty) conductor.meta(0, 0x03, utf8.encode(song.name));
  for (final (tick, bpm) in song.tempos) {
    final us = (60000000 / bpm.clamp(1, 1000)).round().clamp(1, 0xffffff);
    conductor.meta(tick, 0x51, [(us >> 16) & 0xff, (us >> 8) & 0xff, us & 0xff]);
  }
  if (song.beatsPerBar != null && song.beatUnit != null) {
    final dd = (math.log(song.beatUnit!) / math.ln2).round();
    conductor.meta(0, 0x58, [song.beatsPerBar!, dd, 24, 8]);
  }
  for (final (tick, text) in song.markers) {
    conductor.meta(tick, 0x06, utf8.encode(text));
  }
  for (final w in [conductor, for (final part in song.parts) _TrackWriter.part(part)]) {
    final body = w.bytes();
    out.add(ascii.encode('MTrk'));
    u32(body.length);
    out.add(body);
  }
  return out.toBytes();
}

class _TrackWriter {
  _TrackWriter();

  /// Notes of one key never overlap: a note ends where the next one of
  /// the same key starts, or the next note-on would be cut by its note-off.
  factory _TrackWriter.part(MidiPart part) {
    final w = _TrackWriter();
    final ch = part.channel & 0x0f;
    if (part.name.isNotEmpty) w.meta(0, 0x03, utf8.encode(part.name));
    if (part.program != null) {
      if (part.bank != 0) {
        w.event(0, 1, [0xb0 | ch, 0, (part.bank >> 7) & 0x7f]);
        w.event(0, 1, [0xb0 | ch, 32, part.bank & 0x7f]);
      }
      w.event(0, 1, [0xc0 | ch, part.program! & 0x7f]);
    }
    if (part.volume != null) w.event(0, 1, [0xb0 | ch, 7, part.volume!.clamp(0, 127)]);
    if (part.pan != null) w.event(0, 1, [0xb0 | ch, 10, part.pan!.clamp(0, 127)]);
    final byKey = <int, List<MidiNote>>{};
    for (final n in part.notes) {
      if (n.length > 0 && n.key >= 0 && n.key < 128) byKey.putIfAbsent(n.key, () => []).add(n);
    }
    for (final notes in byKey.values) {
      notes.sort((a, b) => a.start.compareTo(b.start));
      for (var i = 0; i < notes.length; i++) {
        final n = notes[i];
        final end = i + 1 < notes.length ? math.min(n.end, notes[i + 1].start) : n.end;
        if (end <= n.start) continue;
        w.event(n.start, 3, [0x90 | ch, n.key, n.velocity.clamp(1, 127)]);
        w.event(end, 2, [0x80 | ch, n.key, 0]);
      }
    }
    return w;
  }

  /// (tick, order, bytes): at one tick, meta events, then controllers,
  /// then note-offs, then note-ons.
  final List<(int, int, List<int>)> _events = [];

  void meta(int tick, int type, List<int> data) =>
      _events.add((tick, 0, [0xff, type, ..._varLen(data.length), ...data]));

  void event(int tick, int order, List<int> bytes) => _events.add((tick, order, bytes));

  Uint8List bytes() {
    final sorted = [..._events]
      ..sort((a, b) {
        final t = a.$1.compareTo(b.$1);
        return t != 0 ? t : a.$2.compareTo(b.$2);
      });
    final b = BytesBuilder(copy: false);
    var last = 0;
    for (final (tick, _, data) in sorted) {
      b.add(_varLen(tick - last));
      b.add(data);
      last = tick;
    }
    b.add([0, 0xff, 0x2f, 0]);
    return b.toBytes();
  }
}

List<int> _varLen(int value) {
  var v = value.clamp(0, 0x0fffffff);
  final out = [v & 0x7f];
  while ((v >>= 7) > 0) {
    out.insert(0, 0x80 | (v & 0x7f));
  }
  return out;
}

// ---- reading ------------------------------------------------------------

/// Reads a standard MIDI file. Throws [MidiFormatException].
MidiSong decodeMidi(Uint8List bytes) {
  final r = _Reader(bytes);
  if (r.remaining < 14 || r.tag() != 'MThd') throw const MidiFormatException('not a MIDI file');
  final headerLength = r.u32();
  if (headerLength < 6) throw const MidiFormatException('bad header');
  r.u16(); // format: 0, 1 and 2 read alike
  final tracks = r.u16();
  final division = r.u16();
  if (division & 0x8000 != 0) throw const MidiFormatException('SMPTE time code is not supported');
  if (division == 0) throw const MidiFormatException('bad resolution');
  r.skip(headerLength - 6);

  final tempos = <(int, double)>[];
  final markers = <(int, String)>[];
  final parts = <MidiPart>[];
  int? beats;
  int? unit;
  var songName = '';
  for (var t = 0; t < tracks && r.remaining >= 8; t++) {
    final tag = r.tag();
    final length = r.u32();
    if (length > r.remaining) throw const MidiFormatException('truncated');
    if (tag != 'MTrk') {
      r.skip(length);
      t--;
      continue;
    }
    final track = _readTrack(Uint8List.sublistView(bytes, r.pos, r.pos + length));
    r.skip(length);
    tempos.addAll(track.tempos);
    markers.addAll(track.markers);
    beats ??= track.beats;
    unit ??= track.unit;
    if (t == 0 && track.parts.isEmpty) songName = track.name;
    final withNotes = [
      for (final e in track.parts.entries)
        if (e.value.notes.isNotEmpty) e,
    ];
    for (final e in withNotes) {
      final b = e.value;
      final name = withNotes.length > 1 && track.name.isNotEmpty ? '${track.name} ${e.key + 1}' : track.name;
      parts.add(
        MidiPart(
          name: name,
          channel: e.key,
          notes: List.unmodifiable(b.notes..sort((x, y) => x.start.compareTo(y.start))),
          program: b.program,
          bank: b.bank,
          volume: b.volume,
          pan: b.pan,
        ),
      );
    }
  }
  tempos.sort((a, b) => a.$1.compareTo(b.$1));
  markers.sort((a, b) => a.$1.compareTo(b.$1));
  return MidiSong(
    ppq: division,
    name: songName,
    tempos: List.unmodifiable(tempos),
    beatsPerBar: beats,
    beatUnit: unit,
    markers: List.unmodifiable(markers),
    parts: List.unmodifiable(parts),
  );
}

class _PartBuilder {
  final List<MidiNote> notes = [];
  int? program;
  int bank = 0;
  int? volume;
  int? pan;
}

class _TrackData {
  String name = '';
  final List<(int, double)> tempos = [];
  final List<(int, String)> markers = [];
  int? beats;
  int? unit;
  final Map<int, _PartBuilder> parts = {};
}

_TrackData _readTrack(Uint8List data) {
  final r = _Reader(data);
  final out = _TrackData();
  final pending = <int, List<(int, int)>>{}; // channel << 8 | key → (start, velocity)
  final bankMsb = List.filled(16, 0);
  final bankLsb = List.filled(16, 0);
  var tick = 0;
  var status = 0;
  _PartBuilder part(int ch) => out.parts.putIfAbsent(ch, _PartBuilder.new);
  void noteOff(int ch, int key) {
    final queue = pending[ch << 8 | key];
    if (queue == null || queue.isEmpty) return;
    final (start, velocity) = queue.removeAt(0);
    part(ch).notes.add(MidiNote(start: start, length: math.max(1, tick - start), key: key, velocity: velocity));
  }

  while (r.remaining > 0) {
    tick += r.varLen();
    var b = r.u8();
    if (b == 0xff) {
      final type = r.u8();
      final len = r.varLen();
      final body = r.take(len);
      status = 0;
      switch (type) {
        case 0x2f:
          r.skip(r.remaining);
        case 0x03 when out.name.isEmpty:
          out.name = _text(body).trim();
        case 0x06:
          out.markers.add((tick, _text(body).trim()));
        case 0x51 when body.length >= 3:
          final us = body[0] << 16 | body[1] << 8 | body[2];
          // Microsecond resolution: 3 decimals of BPM are all it holds.
          if (us > 0) out.tempos.add((tick, (60000000000 / us).round() / 1000));
        case 0x58 when body.length >= 2 && out.beats == null:
          out.beats = body[0];
          out.unit = 1 << body[1].clamp(0, 6);
      }
      continue;
    }
    if (b == 0xf0 || b == 0xf7) {
      r.skip(r.varLen());
      status = 0;
      continue;
    }
    if (b >= 0xf1) {
      // System common and real-time messages: nothing we use.
      r.skip(b == 0xf2 ? 2 : (b == 0xf1 || b == 0xf3 ? 1 : 0));
      status = 0;
      continue;
    }
    int d1;
    if (b < 0x80) {
      if (status == 0) throw const MidiFormatException('data without a status byte');
      d1 = b;
      b = status;
    } else {
      status = b;
      d1 = r.u8();
    }
    final ch = b & 0x0f;
    switch (b & 0xf0) {
      case 0x80:
        r.u8();
        noteOff(ch, d1 & 0x7f);
      case 0x90:
        final v = r.u8() & 0x7f;
        if (v == 0) {
          noteOff(ch, d1 & 0x7f);
        } else {
          pending.putIfAbsent(ch << 8 | (d1 & 0x7f), () => []).add((tick, v));
          part(ch);
        }
      case 0xa0 || 0xe0:
        r.u8();
      case 0xb0:
        final v = r.u8() & 0x7f;
        switch (d1) {
          case 0:
            bankMsb[ch] = v;
          case 32:
            bankLsb[ch] = v;
          case 7:
            part(ch).volume ??= v;
          case 10:
            part(ch).pan ??= v;
        }
      case 0xc0:
        final p = part(ch);
        if (p.program == null) {
          p.program = d1 & 0x7f;
          p.bank = bankMsb[ch] << 7 | bankLsb[ch];
        }
      default:
        // Channel pressure: nothing to keep.
        break;
    }
  }
  // Notes still sounding end with the track.
  for (final e in pending.entries) {
    for (final (start, velocity) in e.value) {
      part(e.key >> 8).notes
          .add(MidiNote(start: start, length: math.max(1, tick - start), key: e.key & 0xff, velocity: velocity));
    }
  }
  return out;
}

/// Text events have no declared encoding: UTF-8 when valid, else Latin-1.
String _text(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

class _Reader {
  _Reader(this.data);

  final Uint8List data;
  int pos = 0;

  int get remaining => data.length - pos;

  void _need(int n) {
    if (n < 0 || pos + n > data.length) throw const MidiFormatException('truncated');
  }

  int u8() {
    _need(1);
    return data[pos++];
  }

  int u16() => u8() << 8 | u8();

  int u32() => u16() << 16 | u16();

  String tag() {
    _need(4);
    return String.fromCharCodes(data, pos, pos += 4);
  }

  int varLen() {
    var v = 0;
    for (var i = 0; i < 4; i++) {
      final b = u8();
      v = v << 7 | (b & 0x7f);
      if (b & 0x80 == 0) return v;
    }
    throw const MidiFormatException('bad variable-length number');
  }

  List<int> take(int n) {
    _need(n);
    return Uint8List.sublistView(data, pos, pos += n);
  }

  void skip(int n) {
    _need(n);
    pos += n;
  }
}
