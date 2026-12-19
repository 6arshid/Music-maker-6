import 'package:file/file.dart';
import 'package:file/memory.dart';

import 'web_disk.dart';

final FileSystem fileSystem = MemoryFileSystem();

Future<void> open() => WebDisk.start(fileSystem);
