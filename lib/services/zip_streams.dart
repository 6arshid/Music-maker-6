import 'package:archive/archive_io.dart';

import '../core/fs.dart';
import '../core/os.dart';

/// The ZIP file at [path] to read. On a computer it is read from the disk
/// as needed; in a web page the files live in [fs], which `archive_io`'s
/// file streams cannot reach, so it is read whole.
InputStream zipInput(String path) => onWeb ? InputMemoryStream(fs.file(path).readAsBytesSync()) : InputFileStream(path);

/// Where to write [path]. In a web page the bytes are collected and written
/// to [fs] when the stream is closed.
OutputStream zipOutput(String path) => onWeb ? _FsOutput(path) : OutputFileStream(path);

class _FsOutput extends OutputMemoryStream {
  _FsOutput(this.path);

  final String path;
  bool _closed = false;

  @override
  void closeSync() {
    if (_closed) return;
    _closed = true;
    fs.file(path).writeAsBytesSync(getBytes(), flush: true);
  }

  @override
  Future<void> close() async => closeSync();
}

/// The ZIP file [entries] (stored as they are) and [extra] written to [path]
/// at once, for a web page; a computer streams them with `ZipFileEncoder`.
void writeZipInMemory(String path, Map<String, String> entries, List<ArchiveFile> extra) {
  final archive = Archive();
  extra.forEach(archive.addFile);
  for (final MapEntry(key: from, value: name) in entries.entries) {
    archive.addFile(ArchiveFile.bytes(name, fs.file(from).readAsBytesSync())..compression = CompressionType.none);
  }
  fs.file(path).writeAsBytesSync(ZipEncoder().encodeBytes(archive), flush: true);
}
