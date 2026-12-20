import 'package:flutter/material.dart' show SelectionArea;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/bidi.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/progress.dart';
import '../../design/typing.dart';
import '../../l10n/app_localizations.dart';
import '../narration/narration_status.dart' show EverySecond, NarrationLed, NarrationTone;
import '../settings/settings_dialog.dart' show SettingsPlace, showMm6SettingsDialog;
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart' show PanelId;
import 'ai_prefs.dart';
import 'assistant_chat.dart';

/// The AI assistant: a conversation with the service the user has a key
/// for, which makes music and narration in the open project. Text only, so
/// it follows the UI direction; what is said takes its own.
class AssistantPanel extends ConsumerWidget {
  const AssistantPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = L10n.of(context);
    final ready = ref.watch(aiPrefsProvider.select((p) => p.service != null));
    final empty = ref.watch(assistantChatProvider.select((x) => x.items.isEmpty && !x.busy));
    // A screen reader hears the answer when it is complete.
    ref.listen(assistantChatProvider, (before, now) {
      if (!(before?.busy ?? false) || now.busy) return;
      final last = now.items.lastOrNull;
      if (last != null && last.kind != ChatKind.user) announce(context, _plain(last.text));
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ready) ...[const _ServiceStrip(), Container(height: 1, color: c.hairline)],
        Expanded(child: empty ? _Welcome(ready: ready) : const _Conversation()),
        Container(height: 1, color: c.hairline),
        _Composer(enabled: ready, label: l.aiMessage),
      ],
    );
  }
}

void _openSettings(BuildContext context) => showMm6SettingsDialog(context, at: SettingsPlace.ai);

/// Which service and model answer, and a fresh start.
class _ServiceStrip extends ConsumerWidget {
  const _ServiceStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final prefs = ref.watch(aiPrefsProvider);
    final service = prefs.service!;
    final model = prefs.modelOf(service);
    final models = ref.watch(aiKeyChecksProvider.select((x) => x[service]?.models ?? const <AiModel>[]));
    final (busy, empty) = ref.watch(assistantChatProvider.select((x) => (x.busy, x.items.isEmpty)));
    final set = ref.read(aiPrefsProvider.notifier);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x1, top: Sp.x1, bottom: Sp.x1),
      child: Row(
        children: [
          Mm6Dropdown<AiService>(
            width: 104,
            height: 22,
            semanticLabel: l.aiService,
            hint: l.aiService,
            value: service,
            options: [
              for (final s in AiService.values)
                if (s.chats && prefs.hasKey(s)) (s, aiServiceName(l, s)),
            ],
            onChanged: busy ? null : set.choose,
          ),
          const SizedBox(width: Sp.x1),
          Expanded(
            // The built-in assistant is one thing, not a choice of models.
            child: service.keyless
                ? const SizedBox.shrink()
                : Mm6Dropdown<String>(
                    width: double.infinity,
                    height: 22,
                    semanticLabel: l.aiModel,
                    hint: l.aiModel,
                    value: model,
                    options: aiModelChoices(models, model),
                    onChanged: busy ? null : (id) => set.setModel(service, id),
                  ),
          ),
          const SizedBox(width: Sp.x1),
          Mm6Button(
            icon: Mm6Icons.newFile,
            iconSize: 14,
            height: 22,
            minWidth: 22,
            semanticLabel: l.aiNewChat,
            hint: '${l.aiNewChat} · ${l.aiNewChatHint}',
            onPressed: empty ? null : ref.read(assistantChatProvider.notifier).clear,
          ),
          const SizedBox(width: 2),
          Mm6Button(
            icon: Mm6Icons.settings,
            iconSize: 14,
            height: 22,
            minWidth: 22,
            semanticLabel: l.aiOpenSettings,
            hint: l.aiOpenSettings,
            onPressed: () => _openSettings(context),
          ),
        ],
      ),
    );
  }
}

/// The models to choose from; the chosen one is always among them, also
/// before the list is known.
/// What [s] is called in the UI language.
String aiServiceName(L10n l, AiService s) => switch (s) {
  AiService.builtin => l.aiBuiltin,
  AiService.local => l.aiLocal,
  _ => s.label,
};

List<(String, String)> aiModelChoices(List<AiModel> models, String chosen) => [
  if (!models.any((m) => m.id == chosen)) (chosen, chosen),
  for (final m in models) (m.id, m.name),
];

// ---- before the first message ---------------------------------------------------

class _Welcome extends ConsumerWidget {
  const _Welcome({required this.ready});
  final bool ready;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final builtin = ref.watch(aiPrefsProvider.select((p) => p.service == AiService.builtin));
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.aiIntro, style: t.body.copyWith(color: c.text2)),
          const SizedBox(height: Sp.x4),
          if (!ready) ...[
            Text(l.aiNoKeyYet, style: t.body.copyWith(color: c.text1)),
            const SizedBox(height: Sp.x3),
            Mm6Button(
              label: l.aiEnterKey,
              primary: true,
              tone: Mm6ButtonTone.accent,
              onPressed: () => _openSettings(context),
            ),
          ] else ...[
            if (builtin) ...[
              Text(l.aiBuiltinWelcome, style: t.body.copyWith(color: c.text1)),
              const SizedBox(height: Sp.x3),
              Mm6Button(label: l.aiAddModel, onPressed: () => _openSettings(context)),
              const SizedBox(height: Sp.x4),
            ],
            Text(t.isPersian ? l.aiExamples : l.aiExamples.toUpperCase(), style: t.label.copyWith(color: c.text3)),
            const SizedBox(height: Sp.x2),
            for (final text
                in builtin
                    ? [l.aiBuiltinExample1, l.aiBuiltinExample2, l.aiBuiltinExample3]
                    : [l.aiExampleBeat, l.aiExampleNarration, l.aiExampleMore])
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.x2),
                child: Mm6Link(
                  text: text,
                  style: t.body,
                  onTap: () {
                    ref.read(assistantDraftProvider.notifier).set(text);
                    ref.read(panelFocusProvider.notifier).nodeOf(PanelId.assistant).requestFocus();
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ---- the conversation -------------------------------------------------------------

class _Conversation extends ConsumerWidget {
  const _Conversation();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(assistantChatProvider);
    final l = L10n.of(context);
    final service = ref.watch(aiPrefsProvider.select((p) => p.service == null ? '' : aiServiceName(l, p.service!)));
    final items = chat.items;
    final foot = chat.busy || chat.canRetry ? 1 : 0;
    // Upside down, so it stays at its end while the answer comes in.
    return TypingKeys(
      child: SelectionArea(
        child: ListView.builder(
          reverse: true,
          padding: const EdgeInsets.symmetric(vertical: Sp.x2),
          itemCount: items.length + foot,
          itemBuilder: (context, i) {
            if (i < foot) return chat.busy ? _Working(since: chat.waitingSince!) : const _Retry();
            final at = items.length - 1 - (i - foot);
            final item = items[at];
            return _Entry(
              key: ValueKey(item.id),
              item: item,
              service: service,
              // Several pieces of one answer stand under one name.
              named: !items.take(at).toList().reversed.takeWhile((x) => x.kind != ChatKind.user).any(_speaks),
            );
          },
        ),
      ),
    );
  }

  static bool _speaks(ChatItem x) => x.kind == ChatKind.assistant;
}

class _Entry extends StatelessWidget {
  const _Entry({super.key, required this.item, required this.service, required this.named});

  final ChatItem item;
  final String service;
  final bool named;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    Widget name(String text, Color color) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(t.isPersian ? text : text.toUpperCase(), style: t.label.copyWith(color: color)),
    );
    switch (item.kind) {
      case ChatKind.user:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.x3, vertical: Sp.x2),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Sp.x3, vertical: Sp.x2),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: Radii.controlBr,
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                name(l.aiYou, c.text3),
                Text(
                  item.text,
                  textDirection: detectTextDirection(item.text),
                  style: t.body.copyWith(color: c.text1),
                ),
              ],
            ),
          ),
        );
      case ChatKind.assistant:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [if (named) name(service, c.accentText), _Said(item.text)],
          ),
        );
      case ChatKind.action:
        final row = Row(
          children: [
            NarrationLed(switch (item.action) {
              ActionState.running => NarrationTone.busy,
              ActionState.done => NarrationTone.good,
              ActionState.failed => NarrationTone.problem,
            }),
            const SizedBox(width: Sp.x2),
            Expanded(
              child: Text(item.text, style: t.sm.copyWith(color: c.text2)),
            ),
          ],
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: 3),
          child: item.detail.isEmpty ? row : Hint(message: item.detail, child: row),
        );
      case ChatKind.note || ChatKind.problem:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
          child: Text(item.text, style: t.sm.copyWith(color: item.kind == ChatKind.problem ? c.recordText : c.text3)),
        );
    }
  }
}

final _marks = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`');
final _heading = RegExp(r'^#{1,6}\s+');
final _bullet = RegExp(r'^\s*[-*•]\s+');

/// [text] without the marks models like to put around words.
String _plain(String text) =>
    text.split('\n').map((x) => x.replaceFirst(_heading, '').replaceAllMapped(_marks, (m) => m[1] ?? m[2]!)).join('\n');

/// What the assistant says. It is asked for plain sentences; the few marks
/// that come anyway (bold, lists, headings) are shown as what they mean.
class _Said extends StatelessWidget {
  const _Said(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final style = t.body.copyWith(color: context.colors.text1);
    final bold = style.copyWith(fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in text.trim().split('\n'))
          if (line.trim().isEmpty)
            const SizedBox(height: Sp.x2)
          else
            Text.rich(TextSpan(children: _spans(line, style, bold)), textDirection: detectTextDirection(line)),
      ],
    );
  }

  static List<InlineSpan> _spans(String line, TextStyle style, TextStyle bold) {
    final base = _heading.hasMatch(line) ? bold : style;
    final rest = line.replaceFirst(_heading, '').replaceFirst(_bullet, '–  ');
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _marks.allMatches(rest)) {
      if (m.start > at) spans.add(TextSpan(text: rest.substring(at, m.start), style: base));
      spans.add(TextSpan(text: m[1] ?? m[2], style: m[1] == null ? base : bold));
      at = m.end;
    }
    if (at < rest.length) spans.add(TextSpan(text: rest.substring(at), style: base));
    return spans;
  }
}

class _Working extends ConsumerWidget {
  const _Working({required this.since});
  final DateTime since;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
      child: EverySecond(
        builder: (context, now) {
          final secs = now.difference(since).inSeconds;
          final text = l.aiThinking(s.uiDigits('${secs < 0 ? 0 : secs}'));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Mm6LedProgress(semanticLabel: text),
              const SizedBox(height: Sp.x1),
              Text(text, style: t.xs.copyWith(color: c.text3)),
            ],
          );
        },
      ),
    );
  }
}

class _Retry extends ConsumerWidget {
  const _Retry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
      child: Row(
        children: [
          Mm6Button(label: l.aiRetry, dense: true, onPressed: ref.read(assistantChatProvider.notifier).retry),
          const SizedBox(width: Sp.x1),
          Mm6Button(label: l.aiOpenSettings, dense: true, onPressed: () => _openSettings(context)),
        ],
      ),
    );
  }
}

// ---- writing ----------------------------------------------------------------------

class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.enabled, required this.label});
  final bool enabled;
  final String label;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _text.text = ref.read(assistantDraftProvider);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    if (ref.read(assistantChatProvider.notifier).send(_text.text)) ref.read(assistantDraftProvider.notifier).set('');
  }

  /// Enter sends; with Shift it is a new line, and while an input method
  /// is composing it belongs to that.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || e is KeyUpEvent || isShiftHeld || _text.value.isComposingRangeValid) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _send();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final busy = ref.watch(assistantChatProvider.select((x) => x.busy));
    final draft = ref.watch(assistantDraftProvider);
    ref.listen(assistantDraftProvider, (_, now) {
      if (now != _text.text) {
        _text.value = TextEditingValue(
          text: now,
          selection: TextSelection.collapsed(offset: now.length),
        );
      }
    });
    return Padding(
      padding: const EdgeInsets.all(Sp.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Mm6TextField(
              controller: _text,
              focusNode: ref.read(panelFocusProvider.notifier).nodeOf(PanelId.assistant),
              enabled: widget.enabled,
              minLines: 2,
              maxLines: 8,
              hintText: l.aiPlaceholder,
              textDirection: detectTextDirection(draft),
              semanticLabel: widget.label,
              onKey: _key,
              onChanged: ref.read(assistantDraftProvider.notifier).set,
            ),
          ),
          const SizedBox(width: Sp.x2),
          if (busy)
            Mm6Button(
              icon: Mm6Icons.stop,
              iconSize: 13,
              label: l.aiStop,
              hint: l.aiStopHint,
              onPressed: ref.read(assistantChatProvider.notifier).stop,
            )
          else
            Mm6Button(
              label: l.aiSend,
              hint: l.aiSendHint,
              primary: true,
              tone: widget.enabled && draft.trim().isNotEmpty ? Mm6ButtonTone.accent : Mm6ButtonTone.normal,
              onPressed: widget.enabled && draft.trim().isNotEmpty ? _send : null,
            ),
        ],
      ),
    );
  }
}
