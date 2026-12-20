import 'dart:typed_data';

import 'narration/wav.dart';

/// Sound read from a WAV file: interleaved samples in -1..1.
typedef Pcm = ({int sampleRate, int channels, Float32List samples});

/// Reads 16/24/32-bit PCM or 32-bit float WAV data; null when the bytes
/// are not such a file.
Pcm? readWav(Uint8List bytes) {
  final info = parseWav(bytes);
  if (info == null) return null;
  final d = ByteData.sublistView(bytes, info.dataStart, info.dataStart + info.dataBytes);
  final bits = info.bitsPerSample;
  final float = info.format == 3 || (info.format == 0xFFFE && bits == 32 && _extFloat(bytes));
  final width = (bits + 7) ~/ 8;
  final n = info.dataBytes ~/ width;
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final at = i * width;
    out[i] = switch ((width, float)) {
      (4, true) => d.getFloat32(at, Endian.little),
      (2, _) => d.getInt16(at, Endian.little) / 32768,
      (3, _) => ((d.getUint8(at) | d.getUint8(at + 1) << 8 | d.getInt8(at + 2) << 16)) / 8388608,
      (4, false) => d.getInt32(at, Endian.little) / 2147483648,
      _ => 0,
    };
  }
  return (sampleRate: info.sampleRate, channels: info.channels, samples: out);
}

bool _extFloat(Uint8List bytes) {
  // WAVE_FORMAT_EXTENSIBLE: the sub-format GUID starts with the format code.
  for (var at = 12; at + 8 < bytes.length && at < 512; at++) {
    if (bytes[at] == 0x66 && bytes[at + 1] == 0x6d && bytes[at + 2] == 0x74 && bytes[at + 3] == 0x20) {
      final sub = at + 8 + 24;
      return sub + 2 <= bytes.length && bytes[sub] == 3 && bytes[sub + 1] == 0;
    }
  }
  return false;
}

/// A 24-bit PCM WAV file of [samples] (interleaved, clipped to -1..1).
Uint8List wav24(Float32List samples, {required int sampleRate, required int channels}) {
  final size = samples.length * 3;
  final out = Uint8List(44 + size + (size & 1));
  final d = ByteData.sublistView(out);
  void tag(int at, String text) => out.setAll(at, text.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, 36 + size + (size & 1), Endian.little);
  tag(8, 'WAVEfmt ');
  d
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * channels * 3, Endian.little)
    ..setUint16(32, channels * 3, Endian.little)
    ..setUint16(34, 24, Endian.little);
  tag(36, 'data');
  d.setUint32(40, size, Endian.little);
  var at = 44;
  for (final s in samples) {
    final v = (s.clamp(-1.0, 1.0) * 8388607).round();
    out[at] = v & 0xff;
    out[at + 1] = (v >> 8) & 0xff;
    out[at + 2] = (v >> 16) & 0xff;
    at += 3;
  }
  return out;
}

/// A 32-bit float WAV file of [samples] (interleaved).
Uint8List wavFloat(Float32List samples, {required int sampleRate, required int channels}) {
  final size = samples.length * 4;
  final out = Uint8List(44 + size);
  final d = ByteData.sublistView(out);
  void tag(int at, String text) => out.setAll(at, text.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, 36 + size, Endian.little);
  tag(8, 'WAVEfmt ');
  d
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 3, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * channels * 4, Endian.little)
    ..setUint16(32, channels * 4, Endian.little)
    ..setUint16(34, 32, Endian.little);
  tag(36, 'data');
  d.setUint32(40, size, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    d.setFloat32(44 + i * 4, samples[i], Endian.little);
  }
  return out;
}

/// Interleaved stereo of [pcm] (mono is doubled; more channels keep the
/// first two).
Float32List toStereo(Pcm pcm) {
  if (pcm.channels == 2) return pcm.samples;
  final frames = pcm.samples.length ~/ pcm.channels;
  final out = Float32List(frames * 2);
  for (var f = 0; f < frames; f++) {
    final l = pcm.samples[f * pcm.channels];
    final r = pcm.channels > 1 ? pcm.samples[f * pcm.channels + 1] : l;
    out[f * 2] = l;
    out[f * 2 + 1] = r;
  }
  return out;
}
