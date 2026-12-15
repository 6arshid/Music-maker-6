import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings/app_settings.dart';
import '../model/project_notifier.dart';
import 'audio_device.dart';
import 'engine_api.dart';

/// The recordings folder used until the user picks one:
/// `<home>/Music/Music Maker 6/Recordings`.
String defaultRecordingsFolder() {
  final env = Platform.environment;
  final home = env['USERPROFILE'] ?? env['HOME'];
  final sep = Platform.pathSeparator;
  final base = home ?? Directory.systemTemp.path;
  return [base, 'Music', 'Music Maker 6', 'Recordings'].join(sep);
}

/// Manual latency offset range (milliseconds).
const double maxLatencyOffsetMs = 250;

@immutable
class AudioInputState {
  const AudioInputState({
    this.status,
    this.devices = const [],
    this.busy = false,
    this.deviceId,
    this.disabled = false,
    this.folder,
    this.offsetMs = 0,
  });

  final AudioInputStatus? status;
  final List<AudioDevice> devices;
  final bool busy;

  /// Saved device (null = the system default input).
  final String? deviceId;

  /// Input switched off in settings ("None").
  final bool disabled;

  /// Recordings folder (null = [defaultRecordingsFolder]).
  final String? folder;

  /// Added to the measured round trip when takes are placed.
  final double offsetMs;

  bool get open => status?.open ?? false;
  int get channels => open ? status!.channels : 0;
  String get folderPath => folder ?? defaultRecordingsFolder();

  AudioInputState copyWith({
    AudioInputStatus? status,
    List<AudioDevice>? devices,
    bool? busy,
    String? deviceId,
    bool clearDevice = false,
    bool? disabled,
    String? folder,
    bool clearFolder = false,
    double? offsetMs,
  }) => AudioInputState(
    status: status ?? this.status,
    devices: devices ?? this.devices,
    busy: busy ?? this.busy,
    deviceId: clearDevice ? null : (deviceId ?? this.deviceId),
    disabled: disabled ?? this.disabled,
    folder: clearFolder ? null : (folder ?? this.folder),
    offsetMs: offsetMs ?? this.offsetMs,
  );
}

final audioInputProvider = NotifierProvider<AudioInputNotifier, AudioInputState>(AudioInputNotifier.new);

/// The input device: opened while some mixer insert has an input (and the
/// user has not switched input off), closed otherwise, so the microphone
/// is not held for nothing.
class AudioInputNotifier extends Notifier<AudioInputState> {
  static const _kDevice = 'input.deviceId';
  static const _kDisabled = 'input.disabled';
  static const _kFolder = 'input.folder';
  static const _kOffset = 'input.offsetMs';

  EngineApi get _engine => ref.read(engineApiProvider);

  /// What the engine was last asked for: null = closed, '' = default.
  String? _applied;
  bool _appliedOnce = false;

  @override
  AudioInputState build() {
    final p = ref.read(sharedPreferencesProvider);
    ref.listen(
      projectProvider.select((p) => p.mixer.inserts.any((x) => x.hasInput)),
      (_, _) => _apply(),
      fireImmediately: false,
    );
    // The engine reopens the input with the output; read the new state.
    ref.listen(audioDeviceProvider.select((a) => a.status), (_, _) => refreshStatus());
    Future.microtask(_apply);
    return AudioInputState(
      deviceId: p.getString(_kDevice),
      disabled: p.getBool(_kDisabled) ?? false,
      folder: p.getString(_kFolder),
      offsetMs: (p.getDouble(_kOffset) ?? 0).clamp(-maxLatencyOffsetMs, maxLatencyOffsetMs),
      status: _safeStatus(),
    );
  }

  AudioInputStatus? _safeStatus() {
    if (_engine.info == null) return null;
    try {
      return _engine.audioInputStatus();
    } catch (_) {
      return null;
    }
  }

  bool get _needed => !state.disabled && ref.read(projectProvider).mixer.inserts.any((x) => x.hasInput);

  Future<void> _apply({bool force = false}) async {
    if (_engine.info == null) return;
    final want = _needed ? (state.deviceId ?? '') : null;
    if (!force && _appliedOnce && want == _applied) return;
    _applied = want;
    _appliedOnce = true;
    state = state.copyWith(busy: true);
    try {
      final s = want == null
          ? await _engine.audioInputClose()
          : await _engine.audioInputOpen(want.isEmpty ? null : want);
      state = state.copyWith(status: s, busy: false);
    } catch (_) {
      state = state.copyWith(busy: false);
    }
  }

  void refreshStatus() {
    final s = _safeStatus();
    if (s != null) state = state.copyWith(status: s);
  }

  Future<void> refreshDevices() async {
    if (_engine.info == null) return;
    final list = await _engine.audioInputDevices();
    state = state.copyWith(devices: list);
  }

  /// [id] null = the system default.
  Future<void> selectDevice(String? id) async {
    final p = ref.read(sharedPreferencesProvider);
    await p.setBool(_kDisabled, false);
    if (id == null) {
      await p.remove(_kDevice);
      state = state.copyWith(clearDevice: true, disabled: false);
    } else {
      await p.setString(_kDevice, id);
      state = state.copyWith(deviceId: id, disabled: false);
    }
    await _apply(force: true);
  }

  /// Switches the input off ("None").
  Future<void> disable() async {
    await ref.read(sharedPreferencesProvider).setBool(_kDisabled, true);
    state = state.copyWith(disabled: true);
    await _apply();
  }

  /// [path] null = back to the default folder.
  Future<void> setFolder(String? path) async {
    final p = ref.read(sharedPreferencesProvider);
    if (path == null || path.trim().isEmpty) {
      await p.remove(_kFolder);
      state = state.copyWith(clearFolder: true);
    } else {
      await p.setString(_kFolder, path);
      state = state.copyWith(folder: path);
    }
  }

  Future<void> setOffsetMs(double ms) async {
    final v = (ms.clamp(-maxLatencyOffsetMs, maxLatencyOffsetMs) * 10).round() / 10;
    await ref.read(sharedPreferencesProvider).setDouble(_kOffset, v);
    state = state.copyWith(offsetMs: v);
  }
}
