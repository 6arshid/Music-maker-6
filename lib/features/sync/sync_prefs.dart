import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/settings/app_settings.dart';
import '../../services/secret_store.dart';
import '../../services/sync/sync_files.dart';
import '../../services/sync/sync_identity.dart';
import '../../services/sync/sync_node.dart';

/// How this device takes part, and the devices it knows.
@immutable
class SyncPrefs {
  const SyncPrefs({
    this.on = false,
    this.name = '',
    this.folders = SyncFolder.defaults,
    this.removes = false,
    this.peers = const [],
  });

  /// Off until the user switches it on: until then nothing listens and
  /// nothing is said on the network.
  final bool on;

  /// What the others call this device; '' = its own name.
  final String name;
  final Set<SyncFolder> folders;

  /// What was deleted on another device goes here too.
  final bool removes;
  final List<SyncPeer> peers;

  SyncPrefs copyWith({bool? on, String? name, Set<SyncFolder>? folders, bool? removes, List<SyncPeer>? peers}) =>
      SyncPrefs(
        on: on ?? this.on,
        name: name ?? this.name,
        folders: folders ?? this.folders,
        removes: removes ?? this.removes,
        peers: peers ?? this.peers,
      );
}

final syncPrefsProvider = NotifierProvider<SyncPrefsNotifier, SyncPrefs>(SyncPrefsNotifier.new);

class SyncPrefsNotifier extends Notifier<SyncPrefs> {
  static const _kOn = 'sync.on';
  static const _kName = 'sync.name';
  static const _kFolders = 'sync.folders';
  static const _kRemoves = 'sync.removes';

  /// Both hold secrets, see [SecretStore].
  static const _kPeers = 'sync.peers';
  static const _kIdentity = 'sync.identity';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  SecretStore get _secrets => ref.read(secretStoreProvider);

  @override
  SyncPrefs build() {
    final p = ref.read(sharedPreferencesProvider);
    final folders = p.getStringList(_kFolders);
    return SyncPrefs(
      on: p.getBool(_kOn) ?? false,
      name: p.getString(_kName) ?? '',
      folders: folders == null ? SyncFolder.defaults : SyncFolder.parse(folders),
      removes: p.getBool(_kRemoves) ?? false,
      peers: [
        if (_read(_kPeers) case final List<Object?> list)
          for (final j in list) ?SyncPeer.fromJson(j),
      ],
    );
  }

  Object? _read(String key) {
    final stored = _prefs.getString(key);
    final text = stored == null ? null : _secrets.open(stored);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  Future<void> _write(String key, Object value) async {
    final sealed = _secrets.seal(jsonEncode(value));
    // What cannot be protected is not written: it is good until the end.
    sealed == null ? await _prefs.remove(key) : await _prefs.setString(key, sealed);
  }

  /// Who this device is. Null before it was switched on for the first time.
  SyncIdentity? get identity => SyncIdentity.fromJson(_read(_kIdentity));
  Future<void> setIdentity(SyncIdentity identity) => _write(_kIdentity, identity.toJson());

  void setOn(bool on) {
    state = state.copyWith(on: on);
    _prefs.setBool(_kOn, on);
  }

  void setName(String name) {
    state = state.copyWith(name: name.trim());
    _prefs.setString(_kName, state.name);
  }

  void setFolder(SyncFolder folder, bool on) {
    state = state.copyWith(folders: {...state.folders.where((f) => f != folder), if (on) folder});
    _prefs.setStringList(_kFolders, [for (final f in state.folders) f.wire]);
  }

  void setRemoves(bool on) {
    state = state.copyWith(removes: on);
    _prefs.setBool(_kRemoves, on);
  }

  void setPeers(Iterable<SyncPeer> peers) {
    state = state.copyWith(peers: List.unmodifiable(peers));
    _write(_kPeers, [for (final p in state.peers) p.toJson()]);
  }
}
