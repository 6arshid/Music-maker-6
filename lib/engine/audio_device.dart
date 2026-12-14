import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings/app_settings.dart';
import 'engine_api.dart';

/// Buffer sizes offered in settings (frames). null = device default.
const List<int?> bufferSizeOptions = [null, 64, 128, 256, 512, 1024, 2048];

@immutable
class AudioDeviceState {
  const AudioDeviceState({this.status, this.devices = const [], this.busy = false, this.deviceId, this.bufferSize});

  final AudioStatus? status;
  final List<AudioDevice> devices;
  final bool busy;

  /// Saved choice (null = system default device / default buffer).
  final String? deviceId;
  final int? bufferSize;

  bool get running => status?.running ?? false;

  /// Output latency of one buffer in milliseconds, if known.
  double? get bufferLatencyMs {
    final s = status;
    if (s == null || !s.running || s.sampleRate == 0 || s.bufferSize == null) return null;
    return s.bufferSize! / s.sampleRate * 1000;
  }

  AudioDeviceState copyWith({
    AudioStatus? status,
    List<AudioDevice>? devices,
    bool? busy,
    String? deviceId,
    bool clearDevice = false,
    int? bufferSize,
    bool clearBuffer = false,
  }) => AudioDeviceState(
    status: status ?? this.status,
    devices: devices ?? this.devices,
    busy: busy ?? this.busy,
    deviceId: clearDevice ? null : (deviceId ?? this.deviceId),
    bufferSize: clearBuffer ? null : (bufferSize ?? this.bufferSize),
  );
}

final audioDeviceProvider = NotifierProvider<AudioDeviceNotifier, AudioDeviceState>(AudioDeviceNotifier.new);

class AudioDeviceNotifier extends Notifier<AudioDeviceState> {
  static const _kDevice = 'audio.deviceId';
  static const _kBuffer = 'audio.bufferSize';

  EngineApi get _engine => ref.read(engineApiProvider);

  @override
  AudioDeviceState build() {
    final p = ref.read(sharedPreferencesProvider);
    final buf = p.getInt(_kBuffer);
    return AudioDeviceState(
      deviceId: p.getString(_kDevice),
      bufferSize: bufferSizeOptions.contains(buf) ? buf : null,
      status: _safeStatus(),
    );
  }

  AudioStatus? _safeStatus() {
    try {
      return _engine.audioStatus();
    } catch (_) {
      return null;
    }
  }

  /// Opens the saved device; falls back to the system default if the
  /// saved device is gone.
  Future<void> startSaved() async {
    if (_engine.info == null) return;
    await _restart();
    if (!state.running && state.deviceId != null) {
      state = state.copyWith(clearDevice: true);
      await _restart();
    }
  }

  Future<void> refreshDevices() async {
    if (_engine.info == null) return;
    final list = await _engine.audioDevices();
    state = state.copyWith(devices: list);
  }

  Future<void> selectDevice(String? id) async {
    final p = ref.read(sharedPreferencesProvider);
    if (id == null) {
      await p.remove(_kDevice);
      state = state.copyWith(clearDevice: true);
    } else {
      await p.setString(_kDevice, id);
      state = state.copyWith(deviceId: id);
    }
    await _restart();
  }

  Future<void> selectBufferSize(int? frames) async {
    final p = ref.read(sharedPreferencesProvider);
    if (frames == null) {
      await p.remove(_kBuffer);
      state = state.copyWith(clearBuffer: true);
    } else {
      await p.setInt(_kBuffer, frames);
      state = state.copyWith(bufferSize: frames);
    }
    await _restart();
  }

  Future<void> restart() => _restart();

  Future<void> stop() async {
    state = state.copyWith(busy: true);
    final s = await _engine.audioStop();
    state = state.copyWith(status: s, busy: false);
  }

  Future<void> _restart() async {
    state = state.copyWith(busy: true);
    try {
      final s = await _engine.audioStart(deviceId: state.deviceId, bufferSize: state.bufferSize);
      state = state.copyWith(status: s, busy: false);
    } catch (e) {
      state = state.copyWith(busy: false);
    }
  }
}
