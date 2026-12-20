import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/settings/app_settings.dart';
import '../../services/ai/ai_client.dart';
import '../../services/ai/elevenlabs.dart';
import '../../services/secret_store.dart';
import '../../model/part_maker.dart' show pictureOf;
import '../../model/project_notifier.dart';
import '../transport/transport_state.dart';
import 'offline_assistant.dart';

export '../../services/ai/ai_client.dart' show AiService, AiModel, AiErrorKind, AiException;

/// The AI services of the user and the MCP server (not saved in projects).
@immutable
class AiPrefs {
  const AiPrefs({
    this.keys = const {},
    this.models = const {},
    this.chosen,
    this.mcpOn = false,
    this.mcpPort = defaultMcpPort,
    this.mcpToken = '',
  });

  static const defaultMcpPort = 6406;

  /// The API key of each service that has one.
  final Map<AiService, String> keys;

  /// The models chosen instead of [AiService.defaultModel].
  final Map<AiService, String> models;

  /// The service picked for the assistant.
  final AiService? chosen;

  final bool mcpOn;
  final int mcpPort;

  /// What other programs must show to get in; made with the first start.
  final String mcpToken;

  String keyOf(AiService s) => keys[s] ?? '';
  bool hasKey(AiService s) => s.keyless || keyOf(s).isNotEmpty;
  String modelOf(AiService s) => models[s] ?? s.defaultModel;

  /// The service the assistant works with: the chosen one, else the first
  /// that has a key. Null when none has.
  AiService? get service {
    final c = chosen;
    if (c != null && c.chats && hasKey(c)) return c;
    return AiService.values.where((s) => s.chats && hasKey(s)).firstOrNull;
  }

  AiPrefs copyWith({
    Map<AiService, String>? keys,
    Map<AiService, String>? models,
    AiService? chosen,
    bool? mcpOn,
    int? mcpPort,
    String? mcpToken,
  }) => AiPrefs(
    keys: keys ?? this.keys,
    models: models ?? this.models,
    chosen: chosen ?? this.chosen,
    mcpOn: mcpOn ?? this.mcpOn,
    mcpPort: mcpPort ?? this.mcpPort,
    mcpToken: mcpToken ?? this.mcpToken,
  );

  @override
  bool operator ==(Object other) =>
      other is AiPrefs &&
      mapEquals(keys, other.keys) &&
      mapEquals(models, other.models) &&
      chosen == other.chosen &&
      mcpOn == other.mcpOn &&
      mcpPort == other.mcpPort &&
      mcpToken == other.mcpToken;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(keys.values),
    Object.hashAllUnordered(models.values),
    chosen,
    mcpOn,
    mcpPort,
    mcpToken,
  );
}

final aiPrefsProvider = NotifierProvider<AiPrefsNotifier, AiPrefs>(AiPrefsNotifier.new);

class AiPrefsNotifier extends Notifier<AiPrefs> {
  static const _kChosen = 'ai.service';
  static const _kMcpOn = 'ai.mcp.enabled';
  static const _kMcpPort = 'ai.mcp.port';
  static const _kMcpToken = 'ai.mcp.token';
  static String _kKey(AiService s) => 'ai.${s.name}.apiKey';
  static String _kModel(AiService s) => 'ai.${s.name}.model';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AiPrefs build() {
    final p = ref.watch(sharedPreferencesProvider);
    final secrets = ref.watch(secretStoreProvider);
    String secret(String key) => secrets.open(p.getString(key) ?? '') ?? '';
    return AiPrefs(
      keys: {
        for (final s in AiService.values)
          if (secret(_kKey(s)) case final key when key.isNotEmpty) s: key,
      },
      models: {for (final s in AiService.values) s: ?p.getString(_kModel(s))},
      chosen: AiService.values.asNameMap()[p.getString(_kChosen)],
      mcpOn: p.getBool(_kMcpOn) ?? false,
      mcpPort: p.getInt(_kMcpPort) ?? AiPrefs.defaultMcpPort,
      mcpToken: secret(_kMcpToken),
    );
  }

  /// Keeps [key] for [s], encrypted; '' forgets it.
  void setKey(AiService s, String key) {
    final k = key.trim();
    final keys = {...state.keys};
    k.isEmpty ? keys.remove(s) : keys[s] = k;
    state = state.copyWith(keys: Map.unmodifiable(keys));
    _seal(_kKey(s), k);
  }

  void setModel(AiService s, String model) {
    state = state.copyWith(models: Map.unmodifiable({...state.models, s: model}));
    _prefs.setString(_kModel(s), model);
  }

  void choose(AiService s) {
    state = state.copyWith(chosen: s);
    _prefs.setString(_kChosen, s.name);
  }

  void setMcp(bool on) {
    if (on && state.mcpToken.isEmpty) newMcpToken();
    state = state.copyWith(mcpOn: on);
    _prefs.setBool(_kMcpOn, on);
  }

  /// False (nothing changes) when [port] is not one a program may use.
  bool setMcpPort(int? port) {
    if (port == null || port < 1024 || port > 65535) return false;
    state = state.copyWith(mcpPort: port);
    _prefs.setInt(_kMcpPort, port);
    return true;
  }

  /// Another secret: programs that were set up with the old one are out.
  void newMcpToken() {
    final r = math.Random.secure();
    final token = base64Url.encode([for (var i = 0; i < 24; i++) r.nextInt(256)]);
    state = state.copyWith(mcpToken: token);
    _seal(_kMcpToken, token);
  }

  void _seal(String at, String secret) {
    final sealed = ref.read(secretStoreProvider).seal(secret);
    secret.isEmpty || sealed == null ? _prefs.remove(at) : _prefs.setString(at, sealed);
  }
}

/// Makes the client for a service and a key; replaced in tests.
final aiClientFactoryProvider = Provider<AiClient Function(AiService service, String key)>(
  (ref) =>
      (service, key) => service == AiService.builtin
      ? BuiltinAssistant(
          look: () {
            final p = ref.read(projectProvider);
            return (
              roles: pictureOf(p, barTicks: ref.read(transportProvider).ticksPerBar).roles,
              hasAudio: p.arrangement.clips.any((c) => c.isAudio),
            );
          },
        )
      : createAiClient(service, key),
);

/// Makes music and sound effects with a key of ElevenLabs; replaced in
/// tests.
final soundMakerFactoryProvider = Provider<SoundMaker Function(String key)>((ref) => ElevenLabsSounds.new);

/// What is known about a key.
@immutable
class AiKeyCheck {
  const AiKeyCheck({this.checking = false, this.models = const [], this.error});

  final bool checking;

  /// The models it opens; empty until it was checked.
  final List<AiModel> models;
  final AiException? error;

  bool get good => models.isNotEmpty && error == null;
}

final aiKeyChecksProvider = NotifierProvider<AiKeyChecks, Map<AiService, AiKeyCheck>>(AiKeyChecks.new);

/// Checks keys by asking for the list of models, which costs nothing.
class AiKeyChecks extends Notifier<Map<AiService, AiKeyCheck>> {
  @override
  Map<AiService, AiKeyCheck> build() {
    ref.listen(aiPrefsProvider.select((p) => p.keys), (before, now) {
      for (final s in AiService.values) {
        if (before?[s] != now[s]) _set(s, null);
      }
    });
    return const {};
  }

  void _set(AiService s, AiKeyCheck? check) {
    final next = {...state};
    check == null ? next.remove(s) : next[s] = check;
    state = Map.unmodifiable(next);
  }

  /// Checks the services that have a key and were not checked yet.
  void checkNew() {
    for (final s in AiService.values) {
      if (ref.read(aiPrefsProvider).hasKey(s) && state[s] == null) check(s);
    }
  }

  Future<void> check(AiService s) async {
    final key = ref.read(aiPrefsProvider).keyOf(s);
    if (key.isEmpty) return _set(s, null);
    _set(s, AiKeyCheck(checking: true, models: state[s]?.models ?? const []));
    final client = ref.read(aiClientFactoryProvider)(s, key);
    AiKeyCheck result;
    try {
      final models = await client.models();
      result = models.isEmpty
          ? const AiKeyCheck(error: AiException(AiErrorKind.unauthorized))
          : AiKeyCheck(models: List.unmodifiable(models));
    } on AiException catch (e) {
      result = AiKeyCheck(error: e);
    } finally {
      client.close();
    }
    if (!ref.mounted || ref.read(aiPrefsProvider).keyOf(s) != key) return;
    _set(s, result);
    final prefs = ref.read(aiPrefsProvider);
    // The usual model may be closed to this key, or gone one day.
    if (result.good && prefs.models[s] == null && !result.models.any((m) => m.id == s.defaultModel)) {
      ref.read(aiPrefsProvider.notifier).setModel(s, result.models.first.id);
    }
  }
}
