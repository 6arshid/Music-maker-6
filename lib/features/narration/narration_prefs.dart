import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/settings/app_settings.dart';
import '../../services/narration/voicestudio_client.dart';
import '../../services/secret_store.dart';

/// App-wide narration preferences (not saved in projects).
@immutable
class NarrationPrefs {
  const NarrationPrefs({this.enabled = false, this.address = '', this.apiKey = '', this.appPath = ''});

  /// Narration is part of the interface. Off: nothing about it shows.
  final bool enabled;

  /// The speech service's address; '' = VoiceStudio on this computer.
  final String address;

  /// Sent as a bearer token (VoiceStudio wants one from other computers).
  final String apiKey;

  /// The VoiceStudio program picked by hand ('' = found automatically).
  final String appPath;

  Uri get base => VoiceStudioClient.parseBase(address) ?? VoiceStudioClient.defaultBase;

  /// The service runs on this computer, so it can be found and started.
  bool get isLocal {
    final h = base.host.toLowerCase();
    return h == '127.0.0.1' || h == 'localhost' || h == '::1' || h == '[::1]';
  }

  NarrationPrefs copyWith({bool? enabled, String? address, String? apiKey, String? appPath}) => NarrationPrefs(
    enabled: enabled ?? this.enabled,
    address: address ?? this.address,
    apiKey: apiKey ?? this.apiKey,
    appPath: appPath ?? this.appPath,
  );

  @override
  bool operator ==(Object other) =>
      other is NarrationPrefs &&
      enabled == other.enabled &&
      address == other.address &&
      apiKey == other.apiKey &&
      appPath == other.appPath;

  @override
  int get hashCode => Object.hash(enabled, address, apiKey, appPath);
}

final narrationPrefsProvider = NotifierProvider<NarrationPrefsNotifier, NarrationPrefs>(NarrationPrefsNotifier.new);

class NarrationPrefsNotifier extends Notifier<NarrationPrefs> {
  static const _kEnabled = 'narration.enabled';
  static const _kAddress = 'narration.address';
  static const _kKey = 'narration.apiKey';
  static const _kApp = 'narration.appPath';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  NarrationPrefs build() {
    final p = ref.watch(sharedPreferencesProvider);
    return NarrationPrefs(
      enabled: p.getBool(_kEnabled) ?? false,
      address: p.getString(_kAddress) ?? '',
      apiKey: _readKey(p),
      appPath: p.getString(_kApp) ?? '',
    );
  }

  void setEnabled(bool on) {
    state = state.copyWith(enabled: on);
    _prefs.setBool(_kEnabled, on);
  }

  /// False (nothing changes) when [address] is not an http(s) address; ''
  /// means this computer.
  bool setAddress(String address) {
    final t = address.trim();
    if (t.isNotEmpty && VoiceStudioClient.parseBase(t) == null) return false;
    final norm = t.isEmpty ? '' : VoiceStudioClient.parseBase(t).toString();
    final value = norm == VoiceStudioClient.defaultBase.toString() ? '' : norm;
    state = state.copyWith(address: value);
    _prefs.setString(_kAddress, value);
    return true;
  }

  void setApiKey(String key) {
    state = state.copyWith(apiKey: key.trim());
    _writeKey(_prefs, key.trim());
  }

  String _readKey(SharedPreferences p) {
    final secrets = ref.read(secretStoreProvider);
    final stored = p.getString(_kKey) ?? '';
    final key = secrets.open(stored) ?? '';
    // Earlier versions wrote it as it is.
    if (key.isNotEmpty && !secrets.isSealed(stored)) _writeKey(p, key);
    return key;
  }

  void _writeKey(SharedPreferences p, String key) {
    final sealed = ref.read(secretStoreProvider).seal(key);
    sealed == null ? p.remove(_kKey) : p.setString(_kKey, sealed);
  }

  void setAppPath(String path) {
    state = state.copyWith(appPath: path);
    _prefs.setString(_kApp, path);
  }
}
