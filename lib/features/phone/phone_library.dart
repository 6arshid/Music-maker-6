import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import '../../engine/engine_sync.dart' show playheadProvider;
import '../../model/project.dart' show ppq;
import '../../model/project_notifier.dart';
import '../../services/file_dialogs.dart';
import '../../services/sync/sync_files.dart';
import '../project/document.dart';
import '../sync/sync_state.dart';
import '../transport/transport_state.dart';

enum PhoneFileKind { project, audio, other }

/// A file of the library.
@immutable
class PhoneFile {
  const PhoneFile({required this.file, required this.path, required this.size, required this.modified});

  final String file;

  /// Its path among the synced folders, see [SyncFile].
  final String path;
  final int size;
  final DateTime modified;

  /// Of other files the ending tells what they are.
  String get name => kind == PhoneFileKind.other ? p.basename(file) : p.basenameWithoutExtension(file);

  PhoneFileKind get kind => hasExtension(file, projectExtensions)
      ? PhoneFileKind.project
      : hasExtension(file, _playable)
      ? PhoneFileKind.audio
      : PhoneFileKind.other;

  static const _playable = ['wav', 'flac', 'mp3', 'ogg', 'oga', 'm4a', 'aac'];
}

/// All songs and files on the phone, the latest first. Read again when
/// something arrives.
final phoneFilesProvider = FutureProvider<List<PhoneFile>>((ref) async {
  ref.watch(syncProvider.select((s) => s.changes));
  ref.watch(libraryViewProvider);
  final store = ref.watch(syncStoreProvider);
  final out = <PhoneFile>[];
  for (final f in const [SyncFolder.projects, SyncFolder.exports, SyncFolder.recordings, SyncFolder.shared]) {
    final root = store.roots[f];
    if (root == null || !await fs.directory(root).exists()) continue;
    await for (final e in fs.directory(root).list(recursive: true, followLinks: false).handleError((Object _) {})) {
      final path = e is File ? store.pathOf(e.path) : null;
      if (path == null || !isSafeSyncPath(path)) continue;
      final stat = await e.stat();
      out.add(PhoneFile(file: e.path, path: path, size: stat.size, modified: stat.modified));
    }
  }
  return out..sort((a, b) => b.modified.compareTo(a.modified));
});

/// Plays an audio file; a faked one stands in for it in tests.
abstract interface class SongPlayer {
  Stream<({bool playing, bool ended})> get state;
  Stream<Duration> get position;

  /// Its length, when that is known.
  Future<Duration?> open(String file);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> close();
}

class _SystemPlayer implements SongPlayer {
  final _p = AudioPlayer();

  @override
  Stream<({bool playing, bool ended})> get state =>
      _p.playerStateStream.map((s) => (playing: s.playing, ended: s.processingState == ProcessingState.completed));
  @override
  Stream<Duration> get position => _p.positionStream;
  @override
  Future<Duration?> open(String file) => _p.setFilePath(file);
  // It completes when the song ends.
  @override
  Future<void> play() async => unawaited(_p.play());
  @override
  Future<void> pause() => _p.pause();
  @override
  Future<void> seek(Duration to) => _p.seek(to);
  @override
  Future<void> close() => _p.dispose();
}

final songPlayerProvider = Provider<SongPlayer Function()>((ref) => _SystemPlayer.new);

@immutable
class PhonePlaying {
  const PhonePlaying({this.file, this.loading = false, this.playing = false, this.at = 0, this.length, this.error});

  final PhoneFile? file;

  /// A project is being opened.
  final bool loading;
  final bool playing;

  /// Seconds.
  final double at;
  final double? length;
  final String? error;

  double? get progress => length == null || length! <= 0 ? null : (at / length!).clamp(0, 1);
}

final phonePlayerProvider = NotifierProvider<PhonePlayer, PhonePlaying>(PhonePlayer.new);

/// One player for both kinds of songs: finished audio goes to the player of
/// the system, projects to our own engine.
class PhonePlayer extends Notifier<PhonePlaying> {
  SongPlayer? _audio;
  final _streams = <StreamSubscription<void>>[];
  int _turn = 0;

  @override
  PhonePlaying build() {
    ref.onDispose(_drop);
    ref.listen(transportProvider.select((t) => t.playing), (_, playing) {
      if (_isProject && !state.loading) _show(playing: playing);
    });
    ref.listen(playheadProvider, (_, ticks) {
      if (!_isProject || state.loading) return;
      final tempo = ref.read(transportProvider).tempo;
      final at = ticks / ppq * 60 / tempo;
      // The list does not need to know sixty times a second.
      if ((at - state.at).abs() >= 0.25) _show(at: at);
    });
    return const PhonePlaying();
  }

  bool get _isProject => state.file?.kind == PhoneFileKind.project;

  void _show({bool? playing, double? at}) => state = PhonePlaying(
    file: state.file,
    playing: playing ?? state.playing,
    at: at ?? state.at,
    length: state.length,
  );

  void _drop() {
    for (final s in _streams) {
      unawaited(s.cancel());
    }
    _streams.clear();
    unawaited(_audio?.close());
    _audio = null;
  }

  /// Starts [file], or goes on and pauses when it is the one that is open.
  Future<void> toggle(PhoneFile file) async {
    if (state.file?.file == file.file && state.error == null && !state.loading) {
      if (_isProject) {
        ref.read(transportProvider.notifier).togglePlay();
      } else {
        state.playing ? await _audio?.pause() : await _audio?.play();
      }
      return;
    }
    await stop();
    final turn = _turn;
    state = PhonePlaying(file: file, loading: true);
    try {
      file.kind == PhoneFileKind.project ? await _project(file, turn) : await _file(file, turn);
    } on Object catch (e) {
      if (ref.mounted && turn == _turn) state = PhonePlaying(file: file, error: '$e');
    }
  }

  Future<void> _file(PhoneFile file, int turn) async {
    final audio = _audio = ref.read(songPlayerProvider)();
    final length = await audio.open(file.file);
    if (!ref.mounted || turn != _turn) return;
    state = PhonePlaying(file: file, length: length == null ? null : length.inMilliseconds / 1000);
    _streams
      ..add(
        audio.state.listen((s) {
          if (turn != _turn) return;
          if (s.ended) {
            unawaited(audio.pause());
            unawaited(audio.seek(Duration.zero));
            _show(playing: false, at: 0);
          } else if (s.playing != state.playing) {
            _show(playing: s.playing);
          }
        }),
      )
      ..add(
        audio.position.listen((at) {
          final seconds = at.inMilliseconds / 1000;
          if (turn == _turn && (seconds - state.at).abs() >= 0.2) _show(at: seconds);
        }),
      );
    await audio.play();
  }

  Future<void> _project(PhoneFile file, int turn) async {
    final open = ref.read(documentProvider);
    if (open.path == null || !p.equals(open.path!, file.file)) {
      await ref.read(documentProvider.notifier).open(file.file);
      if (!ref.mounted || turn != _turn) return;
    }
    final song = ref.read(projectProvider).arrangement;
    final t = ref.read(transportProvider.notifier);
    final arranged = song.clips.isNotEmpty;
    t.setSongMode(arranged);
    if (arranged == ref.read(transportProvider).loop) t.toggleLoop();
    if (arranged) t.locateSong(0);
    final tempo = ref.read(transportProvider).tempo;
    state = PhonePlaying(file: file, playing: true, length: arranged ? song.end / ppq * 60 / tempo : null);
    if (!ref.read(transportProvider).playing) t.togglePlay();
  }

  Future<void> seek(double part) async {
    final length = state.length;
    if (length == null || state.file == null) return;
    final at = length * part.clamp(0, 1);
    if (_isProject) {
      ref.read(transportProvider.notifier).locateSong((at * ref.read(transportProvider).tempo / 60 * ppq).round());
    } else {
      await _audio?.seek(Duration(milliseconds: (at * 1000).round()));
    }
    _show(at: at);
  }

  Future<void> stop() async {
    _turn++;
    if (ref.read(transportProvider).playing) ref.read(transportProvider.notifier).stop();
    _drop();
    state = const PhonePlaying();
  }
}
