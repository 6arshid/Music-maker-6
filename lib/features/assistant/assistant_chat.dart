import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/digits.dart';
import '../../core/error_log.dart';
import '../../core/settings/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';
import '../../services/ai/ai_client.dart';
import '../narration/narration_status.dart' show ltrPart;
import 'ai_error_text.dart';
import 'ai_prefs.dart';
import 'assistant_tools.dart';

enum ChatKind {
  /// What the user wrote.
  user,

  /// What the assistant answers.
  assistant,

  /// Something it does in the project.
  action,

  /// Something the app has to say (stopped, cut off).
  note,

  /// What went wrong.
  problem,
}

enum ActionState { running, done, failed }

/// One entry of the conversation, as it is shown.
@immutable
class ChatItem {
  const ChatItem(this.id, this.kind, this.text, {this.action = ActionState.done, this.detail = ''});

  final int id;
  final ChatKind kind;
  final String text;

  /// For [ChatKind.action].
  final ActionState action;

  /// Why an action failed, as the assistant was told.
  final String detail;

  ChatItem copyWith({String? text, ActionState? action, String? detail}) =>
      ChatItem(id, kind, text ?? this.text, action: action ?? this.action, detail: detail ?? this.detail);
}

@immutable
class AssistantChat {
  const AssistantChat({this.items = const [], this.waitingSince, this.canRetry = false});

  final List<ChatItem> items;

  /// Since when it has been thinking or working; null = it is not.
  final DateTime? waitingSince;

  /// The last message did not get (all of) its answer.
  final bool canRetry;

  bool get busy => waitingSince != null;
}

final assistantChatProvider = NotifierProvider<AssistantChatNotifier, AssistantChat>(AssistantChatNotifier.new);

/// The conversation with the chosen service, kept until the app closes. It
/// goes on while its panel is closed, and stops when another project opens.
class AssistantChatNotifier extends Notifier<AssistantChat> {
  /// A song takes a dozen rounds or two; this ends a model that goes round
  /// in circles.
  static const maxRounds = 40;

  int _nextId = 1;
  AiCancel? _cancel;

  AiClient? _client;
  AiSession? _session;

  /// What [_session] was started with; with anything else it is no use.
  (AiService, String, String)? _sessionOf;

  /// The project and its state when the model last had a look.
  int _project = -1;
  int _revision = -1;

  /// What was done since the model was last told, for a conversation that
  /// starts anew from what is on the screen.
  final _untold = <String>[];

  @override
  AssistantChat build() {
    ref.listen(projectProvider, (_, _) {
      if (state.busy && _pn.generation != _project) _cancel?.cancel();
    });
    ref.onDispose(() {
      _cancel?.cancel();
      _client?.close();
    });
    return const AssistantChat();
  }

  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  AssistantTools get _tools => ref.read(assistantToolsProvider);
  L10n get _l => lookupL10n(Locale(ref.read(settingsProvider).languageCode));
  static final L10n _en = lookupL10n(const Locale('en'));

  void _set(List<ChatItem> items, {bool? canRetry}) => state = AssistantChat(
    items: List.unmodifiable(items),
    waitingSince: state.waitingSince,
    canRetry: canRetry ?? state.canRetry,
  );

  int _add(ChatKind kind, String text, {ActionState action = ActionState.done}) {
    final id = _nextId++;
    _set([...state.items, ChatItem(id, kind, text, action: action)]);
    return id;
  }

  void _change(int id, ChatItem Function(ChatItem) f) => _set([for (final x in state.items) x.id == id ? f(x) : x]);

  void _drop() {
    _client?.close();
    _client = null;
    _session = null;
    _sessionOf = null;
  }

  /// Forgets the conversation (stops it first).
  void clear() {
    _cancel?.cancel();
    _drop();
    _untold.clear();
    state = AssistantChat(waitingSince: state.waitingSince);
  }

  /// Stops what is going on; what was done so far stays.
  void stop() => _cancel?.cancel();

  /// Sends [text]. False when there is nothing to send, no service to send
  /// it to, or the last answer is still coming.
  bool send(String text) {
    final message = text.trim();
    if (message.isEmpty || state.busy || ref.read(aiPrefsProvider).service == null) return false;
    final earlier = _said();
    _add(ChatKind.user, message);
    unawaited(_run(message, earlier));
    return true;
  }

  /// Goes on after something went wrong.
  void retry() {
    if (state.busy || !state.canRetry || ref.read(aiPrefsProvider).service == null) return;
    final said = _said();
    _drop();
    if (said.isEmpty) return;
    // Nothing came back yet: the same message once more. Otherwise it goes
    // on from where it was.
    const goOn = 'The connection broke off. Go on with my last request from where you stopped.';
    if (!said.last.byUser) {
      unawaited(_run(goOn, said));
    } else {
      final last = said.removeLast().text;
      unawaited(_run(_untold.isEmpty ? last : '$last\n\n($goOn)', said));
    }
  }

  /// The conversation as it can be told to a model that was not there;
  /// what one side said in several pieces is one message.
  List<AiSaid> _said() {
    final all = <AiSaid>[];
    for (final x in state.items) {
      if (x.kind != ChatKind.user && x.kind != ChatKind.assistant || x.text.trim().isEmpty) continue;
      final byUser = x.kind == ChatKind.user;
      if (all.isNotEmpty && all.last.byUser == byUser) {
        all.last = (byUser: byUser, text: '${all.last.text}\n\n${x.text}');
      } else {
        all.add((byUser: byUser, text: x.text));
      }
    }
    return all;
  }

  /// What the model has to know before it reads the next message.
  String _news({required bool fresh, required bool begun}) {
    final pn = _pn;
    final news = [
      if (fresh && _untold.isNotEmpty) 'You already did this in the project: ${_untold.join(', ')}.',
      if (_project >= 0 && pn.generation != _project)
        'Another project is open now; what you knew about the old one does not count.'
      else if (begun && pn.revision != _revision)
        'The project changed since you last looked.',
    ];
    if (news.isEmpty) return '';
    return '(From the app: ${news.join(' ')} Call get_project before you change anything.)\n\n';
  }

  AiSession _sessionFor(AiService service, String model, String key, List<AiSaid> earlier) {
    final of = (service, model, key);
    if (_session case final s? when _sessionOf == of) return s;
    _drop();
    final client = _client = ref.read(aiClientFactoryProvider)(service, key);
    _sessionOf = of;
    return _session = client.start(model: model, system: assistantSystem, tools: _tools.specs, earlier: earlier);
  }

  Future<void> _run(String message, List<AiSaid> earlier) async {
    final prefs = ref.read(aiPrefsProvider);
    final service = prefs.service!;
    final cancel = _cancel = AiCancel();
    state = AssistantChat(items: state.items, waitingSince: DateTime.now());
    var failed = false;
    try {
      final had = _session;
      final session = _sessionFor(service, prefs.modelOf(service), prefs.keyOf(service), earlier);
      final news = _news(fresh: !identical(had, session), begun: earlier.isNotEmpty);
      session.addUser('$news$message');
      _untold.clear();
      _project = _pn.generation;
      _revision = _pn.revision;
      await _answer(session, service, cancel);
    } on AiException catch (e) {
      if (!ref.mounted) return;
      _drop();
      failed = true;
      if (_pn.generation != _project) {
        failed = false;
        _add(ChatKind.note, _l.aiOtherProject);
      } else if (e.kind == AiErrorKind.cancelled) {
        // Nothing to say in a conversation that was cleared.
        if (state.items.isNotEmpty) _add(ChatKind.note, _l.aiStopped);
      } else {
        _add(ChatKind.problem, aiErrorText(_l, e, service: ltrPart(service.label)));
      }
    } on Object catch (e, trace) {
      if (!ref.mounted) return;
      // Nothing known ends here; the panel must not think for ever.
      ref.read(errorLogProvider).write(e, trace, doing: 'the assistant');
      _drop();
      failed = true;
      _add(ChatKind.problem, aiErrorText(_l, const AiException(AiErrorKind.server), service: ltrPart(service.label)));
    } finally {
      if (ref.mounted) {
        // An answer that never began leaves no empty line.
        state = AssistantChat(
          items: List.unmodifiable([
            for (final x in state.items)
              if (x.kind != ChatKind.assistant || x.text.trim().isNotEmpty)
                x.action == ActionState.running ? x.copyWith(action: ActionState.failed) : x,
          ]),
          canRetry: failed && state.items.any((x) => x.kind == ChatKind.user),
        );
      }
      if (identical(_cancel, cancel)) _cancel = null;
    }
  }

  static const _stopped = AiException(AiErrorKind.cancelled);

  /// The model answers, uses tools and answers again until it is done.
  Future<void> _answer(AiSession session, AiService service, AiCancel cancel) async {
    for (var round = 0; round < maxRounds; round++) {
      int? said;
      void hear(String piece) {
        if (!ref.mounted || cancel.cancelled) return;
        final id = said ??= _add(ChatKind.assistant, '');
        _change(id, (x) => x.copyWith(text: x.text + piece));
      }

      final turn = await session.send(onText: hear, cancel: cancel);
      if (!ref.mounted) return;
      if (cancel.cancelled) throw _stopped;
      if (said == null && turn.text.trim().isNotEmpty) _add(ChatKind.assistant, turn.text);

      switch (turn.stop) {
        case AiStop.paused:
          continue;
        case AiStop.refused:
          _drop();
          _add(ChatKind.problem, _l.aiRefused(ltrPart(service.label)));
          return;
        case AiStop.cutOff:
          // A call without its answer would be in the way of what follows.
          if (turn.calls.isNotEmpty) _drop();
          _add(ChatKind.note, _l.aiCutOff);
          return;
        case AiStop.done || AiStop.tools:
          if (turn.calls.isEmpty) return;
      }
      session.addResults(await _do(turn.calls, cancel));
    }
    _drop();
    _add(ChatKind.note, _l.aiTooMany(Digits.localize('$maxRounds', ref.read(settingsProvider).languageCode)));
  }

  Future<List<AiToolResult>> _do(List<AiToolCall> calls, AiCancel cancel) async {
    final results = <AiToolResult>[];
    for (final call in calls) {
      if (cancel.cancelled || _pn.generation != _project) throw _stopped;
      final id = _add(ChatKind.action, _tools.titleOf(call.name, _l), action: ActionState.running);
      final answer = call.problem == null
          ? await _tools.call(call.name, call.arguments, cancel: cancel)
          : (text: 'The arguments are not usable: ${call.problem}', isError: true);
      if (!ref.mounted) throw _stopped;
      _change(
        id,
        (x) => x.copyWith(
          action: answer.isError ? ActionState.failed : ActionState.done,
          detail: answer.isError ? answer.text : '',
        ),
      );
      final changes = !call.name.startsWith('get_') && !call.name.startsWith('list_');
      if (!answer.isError && changes) _untold.add(_tools.titleOf(call.name, _en).toLowerCase());
      if (_pn.generation == _project) _revision = _pn.revision;
      results.add(AiToolResult(call: call, text: answer.text, isError: answer.isError));
    }
    if (cancel.cancelled || _pn.generation != _project) throw _stopped;
    return results;
  }
}

/// What is typed and not sent yet (kept while the panel is closed).
final assistantDraftProvider = NotifierProvider<AssistantDraft, String>(AssistantDraft.new);

class AssistantDraft extends Notifier<String> {
  @override
  String build() => '';

  void set(String text) => state = text;
}
