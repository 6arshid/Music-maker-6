/// The files the app reads and writes.
///
/// On a computer or phone this is the system's own disk. A browser has
/// none: there the files live in memory and are kept in the browser's
/// storage (IndexedDB) between visits, see `web_disk.dart`. Code that may
/// run in a browser uses [fs] instead of `dart:io`'s `File` and
/// `Directory`; the types come from `package:file`, which has the same API.
library;

import 'package:file/file.dart';

import 'fs_io.dart' if (dart.library.js_interop) 'fs_web.dart' as impl;

export 'package:file/file.dart';

/// Where every file of the app is.
FileSystem get fs => impl.fileSystem;

/// Makes the files of earlier visits available (in a browser); call once
/// before anything reads a file.
Future<void> openFileSystem() => impl.open();
