import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/midi_file.dart';

/// Bytes of a track chunk around [body].
List<int> track(List<int> body) => [
  ...ascii.encode('MTrk'),
  (body.length >> 24) & 0xff,
  (body.length >> 16) & 0xff,
  (body.length >> 8) & 0xff,
  body.length & 0xff,
  ...body,
];

List<int> header({int format = 1, int tracks = 1, int division = 480}) => [
  ...ascii.encode('MThd'),
  0, 0, 0, 6, //
  0, format, 0, tracks, (division >> 8) & 0xff, division & 0xff,
];

void main() {
  test('a written song reads back the same', () {
    const song = MidiSong(
      name: 'Night drive',
      tempos: [(0, 128), (3840, 140.5)],
      beatsPerBar: 7,
      beatUnit: 8,
      markers: [(0, 'Intro'), (7680, 'دراپ')],
      parts: [
        MidiPart(
          name: 'Bass',
          channel: 0,
          program: 38,
          bank: 130,
          volume: 100,
          pan: 20,
          notes: [
            MidiNote(start: 0, length: 480, key: 36, velocity: 100),
            MidiNote(start: 200, length: 100, key: 48, velocity: 1),
            MidiNote(start: 100000, length: 960, key: 40, velocity: 127),
          ],
        ),
        MidiPart(name: 'کیک', channel: 9, notes: [MidiNote(start: 0, length: 240, key: 36, velocity: 90)]),
      ],
    );
    final back = decodeMidi(encodeMidi(song));
    expect(back.ppq, 960);
    expect(back.name, 'Night drive');
    expect(back.tempos.map((t) => t.$1), [0, 3840]);
    expect(back.tempos[0].$2, closeTo(128, 0.001));
    expect(back.tempos[1].$2, closeTo(140.5, 0.001));
    expect((back.beatsPerBar, back.beatUnit), (7, 8));
    expect(back.markers, [(0, 'Intro'), (7680, 'دراپ')]);
    expect(back.parts, hasLength(2));
    final bass = back.parts[0];
    expect(bass.name, 'Bass');
    expect((bass.channel, bass.program, bass.bank, bass.volume, bass.pan), (0, 38, 130, 100, 20));
    expect(bass.notes, song.parts[0].notes);
    expect(back.parts[1].name, 'کیک');
    expect(back.parts[1].isDrums, isTrue);
    expect(back.noteCount, 4);
    expect(back.endTick, 100960);
  });

  test('notes of one key never overlap in the file', () {
    const song = MidiSong(
      parts: [
        MidiPart(
          name: '',
          channel: 2,
          notes: [
            MidiNote(start: 0, length: 960, key: 60, velocity: 80),
            MidiNote(start: 480, length: 960, key: 60, velocity: 90),
          ],
        ),
      ],
    );
    final notes = decodeMidi(encodeMidi(song)).parts.single.notes;
    expect(notes, const [
      MidiNote(start: 0, length: 480, key: 60, velocity: 80),
      MidiNote(start: 480, length: 960, key: 60, velocity: 90),
    ]);
  });

  test('reads running status, zero-velocity note-offs, channels, sysex and open notes', () {
    final body = <int>[
      0x00, 0xff, 0x03, 0x03, 0x43, 0xe9, 0x74, // track name "Cét" in Latin-1
      0x00, 0xff, 0x51, 0x03, 0x07, 0xa1, 0x20, // 500000 µs = 120 BPM
      0x00, 0xf0, 0x03, 0x7e, 0x09, 0xf7, // sysex, skipped
      0x00, 0xc1, 0x05, // program 5 on channel 2
      0x00, 0x90, 0x3c, 0x40, // note on, channel 1
      0x00, 0x3e, 0x50, // running status: another note on
      0x81, 0x70, 0x3c, 0x00, // 240 ticks later: velocity 0 = note off
      0x00, 0x91, 0x40, 0x70, // channel 2 note
      0x60, 0x80, 0x3e, 0x00, // 96 ticks later: note off, channel 1
      0x60, 0xff, 0x2f, 0x00, // end of track; the channel 2 note is still on
    ];
    final song = decodeMidi(Uint8List.fromList([...header(format: 0), ...track(body)]));
    expect(song.ppq, 480);
    expect(song.tempo, closeTo(120, 1e-9));
    expect(song.parts, hasLength(2));
    final ch1 = song.parts.firstWhere((p) => p.channel == 0);
    final ch2 = song.parts.firstWhere((p) => p.channel == 1);
    expect(ch1.name, 'Cét 1');
    expect(ch1.notes, const [
      MidiNote(start: 0, length: 240, key: 60, velocity: 64),
      MidiNote(start: 0, length: 336, key: 62, velocity: 80),
    ]);
    expect(ch2.program, 5);
    expect(ch2.notes, const [MidiNote(start: 240, length: 192, key: 64, velocity: 112)]);
  });

  test('unknown chunks are skipped; a conductor track names the song', () {
    final bytes = Uint8List.fromList([
      ...header(tracks: 2),
      ...ascii.encode('XFIH'), 0, 0, 0, 2, 1, 2, // a vendor chunk
      ...track([0x00, 0xff, 0x03, 0x04, ...ascii.encode('Tune'), 0x00, 0xff, 0x2f, 0x00]),
      ...track([0x00, 0x99, 0x24, 0x64, 0x83, 0x60, 0x89, 0x24, 0x00, 0x00, 0xff, 0x2f, 0x00]),
    ]);
    final song = decodeMidi(bytes);
    expect(song.name, 'Tune');
    expect(song.parts.single.isDrums, isTrue);
    expect(song.parts.single.notes.single, const MidiNote(start: 0, length: 480, key: 36, velocity: 100));
  });

  test('broken files are refused', () {
    Matcher refused(String what) =>
        throwsA(isA<MidiFormatException>().having((e) => e.message, 'message', contains(what)));
    expect(() => decodeMidi(Uint8List.fromList(ascii.encode('RIFF....not midi'))), refused('not a MIDI file'));
    expect(() => decodeMidi(Uint8List.fromList(header(division: 0xe250))), refused('SMPTE'));
    // The note-on lacks its velocity.
    expect(
      () => decodeMidi(
        Uint8List.fromList([
          ...header(),
          ...track([0x00, 0x90, 0x3c]),
        ]),
      ),
      refused('truncated'),
    );
    // The chunk claims more bytes than the file has.
    final short = [
      ...header(),
      ...track([0x00, 0xff, 0x2f, 0x00]),
    ]..removeLast();
    expect(() => decodeMidi(Uint8List.fromList(short)), refused('truncated'));
    expect(
      () => decodeMidi(
        Uint8List.fromList([
          ...header(),
          ...track([0x00, 0x3c, 0x40]),
        ]),
      ),
      refused('status'),
    );
  });
}
