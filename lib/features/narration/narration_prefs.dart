import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../services/ai/ai_service.dart';
import '../../services/narration/voicestudio_client.dart';
import '../../services/secret_store.dart';

/// App-wide narration preferences (not saved in projects).
@immutable
class NarrationPrefs {
  const NarrationPrefs({this.enabled = false, this.cloud, this.address = '', this.apiKey = '', this.appPath = ''});

  /// Narration is part of the interface. Off: nothing about it shows.
  final bool enabled;

  /// The service on the internet that speaks; null = VoiceStudio.
  final AiService? cloud;

  /// VoiceStudio's address; '' = on this computer.
  final String address;

  /// Sent as a bearer token (VoiceStudio wants one from other computers).
  final String apiKey;

  /// The VoiceStudio program picked by hand ('' = found automatically).
  final String appPath;

  Uri get base => VoiceStudioClient.parseBase(address) ?? VoiceStudioClient.defaultBase;

  /// The name of the service that speaks (the same in every language).
  String get serviceName => cloud?.label ?? 'VoiceStudio';

  /// The service runs on this computer, so it can be found and started.
  bool get isLocal {
    if (cloud != null) return false;
    final h = base.host.toLowerCase();
    return h == '127.0.0.1' || h == 'localhost' || h == '::1' || h == '[::1]';
  }

  NarrationPrefs copyWith({
    bool? enabled,
    AiService? cloud,
    bool clearCloud = false,
    String? address,
    String? apiKey,
    String? appPath,
  }) => NarrationPrefs(
    enabled: enabled ?? this.enabled,
    cloud: clearCloud ? null : (cloud ?? this.cloud),
    address: address ?? this.address,
    apiKey: apiKey ?? this.apiKey,
    appPath: appPath ?? this.appPath,
  );

  @override
  bool operator ==(Object other) =>
      other is NarrationPrefs &&
      enabled == other.enabled &&
      cloud == other.cloud &&
      address == other.address &&
      apiKey == other.apiKey &&
      appPath == other.appPath;

  @override
  int get hashCode => Object.hash(enabled, cloud, address, apiKey, appPath);
}

final narrationPrefsProvider = NotifierProvider<NarrationPrefsNotifier, NarrationPrefs>(NarrationPrefsNotifier.new);

class NarrationPrefsNotifier extends Notifier<NarrationPrefs> {
  static const _kEnabled = 'narration.enabled';
  static const _kCloud = 'narration.service';
  static const _kAddress = 'narration.address';
  static const _kKey = 'narration.apiKey';
  static const _kApp = 'narration.appPath';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  NarrationPrefs build() {
    final p = ref.watch(sharedPreferencesProvider);
    return NarrationPrefs(
      // A web page cannot reach VoiceStudio or the voice services.
      enabled: !onWeb && (p.getBool(_kEnabled) ?? false),
      cloud: AiService.values.where((s) => s.speaks && s.name == p.getString(_kCloud)).firstOrNull,
      address: p.getString(_kAddress) ?? '',
      apiKey: _readKey(p),
      appPath: p.getString(_kApp) ?? '',
    );
  }

  void setEnabled(bool on) {
    if (onWeb) return;
    state = state.copyWith(enabled: on);
    _prefs.setBool(_kEnabled, on);
  }

  /// Lets [service] speak from now on (null = VoiceStudio).
  void setCloud(AiService? service) {
    state = state.copyWith(cloud: service, clearCloud: service == null);
    service == null ? _prefs.remove(_kCloud) : _prefs.setString(_kCloud, service.name);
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
