import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ai_http.dart';
import 'ai_service.dart';
import 'chat_completions.dart';
import 'claude_messages.dart';
import 'elevenlabs.dart';
import 'gemini_interactions.dart';
import 'openai_responses.dart';

export 'ai_service.dart';

/// Something the model can have done in the app.
@immutable
class AiTool {
  const AiTool({required this.name, required this.description, required this.parameters});

  final String name;

  /// What it does and when to use it, for the model.
  final String description;

  /// JSON Schema of its arguments (an object).
  final Map<String, Object?> parameters;
}

/// The model asks for a tool.
@immutable
class AiToolCall {
  const AiToolCall({required this.id, required this.name, this.arguments = const {}, this.problem});

  final String id;
  final String name;
  final Map<String, Object?> arguments;

  /// What is wrong with the arguments, when they cannot be used at all.
  final String? problem;
}

/// What a tool answered.
@immutable
class AiToolResult {
  const AiToolResult({required this.call, required this.text, this.isError = false});

  final AiToolCall call;
  final String text;
  final bool isError;
}

enum AiStop {
  /// The answer is complete.
  done,

  /// It waits for the results of [AiTurn.calls].
  tools,

  /// It ran into the length limit.
  cutOff,

  /// The service declined to answer.
  refused,

  /// The service wants to be asked to go on.
  paused,
}

/// One answer of the model.
@immutable
class AiTurn {
  const AiTurn({this.text = '', this.calls = const [], this.stop = AiStop.done, this.note = ''});

  final String text;
  final List<AiToolCall> calls;
  final AiStop stop;

  /// Why it stopped, in the service's words (may be empty).
  final String note;
}

@immutable
class AiModel {
  const AiModel(this.id, [String name = '']) : name = name == '' ? id : name;

  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is AiModel && id == other.id && name == other.name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Something said earlier, to start a conversation from.
typedef AiSaid = ({bool byUser, String text});

enum AiErrorKind {
  /// The service cannot be reached.
  offline,

  /// The key is missing, wrong or not allowed to do this.
  unauthorized,

  /// The account has no credit left.
  noCredit,

  /// Too many requests for now.
  busy,

  /// The service refused the request (a model it does not have…).
  rejected,

  /// No answer in time.
  timeout,

  /// An error on the service's side.
  server,

  /// Stopped by the user.
  cancelled,
}

class AiException implements Exception {
  const AiException(this.kind, [this.message = '', this.status = 0]);

  final AiErrorKind kind;

  /// What the service said (may be empty). Never contains the key.
  final String message;
  final int status;

  @override
  String toString() => 'AiException(${kind.name}${status > 0 ? ' $status' : ''}: $message)';
}

/// Stops a request wherever it is.
class AiCancel {
  final _done = Completer<void>();

  bool get cancelled => _done.isCompleted;
  Future<void> get whenCancelled => _done.future;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// A conversation with a model. It keeps everything the service sent the way
/// it was sent (reasoning included), because the services want it back
/// unchanged; after an error it must not be used any more.
abstract interface class AiSession {
  void addUser(String text);

  /// The answers to every call of the last turn, in their order.
  void addResults(List<AiToolResult> results);

  /// Asks the model to go on. Throws [AiException].
  Future<AiTurn> send({void Function(String piece)? onText, AiCancel? cancel});
}

/// One AI service with the user's key for it.
abstract interface class AiClient {
  /// The models to choose from, newest first. It costs nothing, so it is
  /// also how a key is checked. Throws [AiException].
  Future<List<AiModel>> models();

  AiSession start({
    required String model,
    required String system,
    List<AiTool> tools = const [],
    List<AiSaid> earlier = const [],
  });

  void close();
}

/// The headers that carry [key] to [service].
Map<String, String> aiHeaders(AiService service, String key) => switch (service) {
  AiService.claude => {'x-api-key': key, 'anthropic-version': ClaudeClient.version},
  AiService.gemini => {'x-goog-api-key': key},
  AiService.elevenlabs => {'xi-api-key': key},
  AiService.local || AiService.builtin => {},
  _ => {'authorization': 'Bearer $key'},
};

/// The client for [service]; [base], [httpClient] and [retryWait] are for
/// tests.
AiClient createAiClient(
  AiService service,
  String key, {
  Uri? base,
  HttpClient? httpClient,
  Duration retryWait = const Duration(seconds: 2),
}) {
  final http = AiHttp(
    base: base ?? Uri.parse(service.address && key.isNotEmpty ? key : service.api),
    // A server on this computer wants no key; the address is not one.
    key: service.address ? 'local' : key,
    headers: aiHeaders(service, key),
    httpClient: httpClient,
    firstWait: retryWait,
  );
  return switch (service) {
    AiService.claude => ClaudeClient(http),
    AiService.chatgpt => ResponsesClient(http, isChatModel: ResponsesClient.openAiChatModel),
    AiService.grok => ResponsesClient(http, isChatModel: ResponsesClient.grokChatModel),
    AiService.deepseek || AiService.local => ChatCompletionsClient(http),
    AiService.gemini => GeminiClient(http),
    AiService.elevenlabs => ElevenLabsClient(http),
    AiService.builtin => throw UnsupportedError('The built-in assistant is made by aiClientFactoryProvider.'),
  };
}
