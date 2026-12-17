import 'package:flutter/foundation.dart';

/// The format and length of a RIFF/WAVE file, read from its header.
@immutable
class WavInfo {
  const WavInfo({
    required this.format,
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.dataBytes,
    this.dataStart = 44,
  });

  /// 1 = PCM, 3 = IEEE float, 0xFFFE = extensible.
  final int format;
  final int channels;
  final int sampleRate;
  final int bitsPerSample;

  /// Length of the sample data.
  final int dataBytes;

  /// Where it begins in the file.
  final int dataStart;

  int get frameBytes => channels * ((bitsPerSample + 7) ~/ 8);

  double get seconds => frameBytes <= 0 || sampleRate <= 0 ? 0 : dataBytes / frameBytes / sampleRate;
}

/// Reads the header of a WAV file in [bytes]; null when it is not one (or
/// is damaged). A data size that is unknown (0 or 0xFFFFFFFF, as streams
/// write it) or larger than the file means "to the end of the file".
WavInfo? parseWav(Uint8List bytes) {
  if (bytes.length < 12) return null;
  final d = ByteData.sublistView(bytes);
  String tag(int at) => String.fromCharCodes(bytes, at, at + 4);
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  var at = 12;
  int? format, channels, rate, bits;
  while (at + 8 <= bytes.length) {
    final id = tag(at);
    final size = d.getUint32(at + 4, Endian.little);
    final body = at + 8;
    if (id == 'fmt ') {
      if (size < 16 || body + 16 > bytes.length) return null;
      format = d.getUint16(body, Endian.little);
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (format == null || channels == null || rate == null || bits == null) return null;
      if (channels == 0 || rate == 0 || bits == 0) return null;
      final rest = bytes.length - body;
      final len = size == 0 || size == 0xFFFFFFFF || size > rest ? rest : size;
      return WavInfo(
        format: format,
        channels: channels,
        sampleRate: rate,
        bitsPerSample: bits,
        dataBytes: len,
        dataStart: body,
      );
    }
    // Chunks are padded to an even size.
    at = body + size + (size & 1);
  }
  return null;
}

/// A WAV file of raw 16-bit little-endian samples.
Uint8List pcm16Wav(Uint8List pcm, {required int sampleRate, int channels = 1}) {
  final size = pcm.length & ~1;
  final out = Uint8List(44 + size);
  final d = ByteData.sublistView(out);
  void tag(int at, String text) => out.setAll(at, text.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, 36 + size, Endian.little);
  tag(8, 'WAVEfmt ');
  d
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * channels * 2, Endian.little)
    ..setUint16(32, channels * 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, size, Endian.little);
  out.setRange(44, 44 + size, pcm);
  return out;
}
