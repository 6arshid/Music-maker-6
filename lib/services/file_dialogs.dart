import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Audio formats the engine decodes.
const audioExtensions = ['wav', 'flac', 'mp3', 'ogg', 'oga', 'm4a', 'mp4', 'aac', 'aif', 'aiff'];

/// Opens a native "open audio file" dialog; null when cancelled. A provider
/// so tests can substitute it.
typedef AudioFilePicker = Future<String?> Function({String? title});

final audioFilePickerProvider = Provider<AudioFilePicker>(
  (ref) => ({String? title}) async {
    final f = await FilePicker.pickFile(dialogTitle: title, type: FileType.custom, allowedExtensions: audioExtensions);
    return f?.path;
  },
);

/// Opens a native "open SoundFont" dialog (.sf2); null when cancelled.
final soundFontPickerProvider = Provider<AudioFilePicker>(
  (ref) => ({String? title}) async {
    final f = await FilePicker.pickFile(dialogTitle: title, type: FileType.custom, allowedExtensions: const ['sf2']);
    return f?.path;
  },
);
