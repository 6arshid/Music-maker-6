import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../channel_rack/channel_rack.dart' show openPianoRoll;
import '../channel_rack/channel_settings.dart';
import '../channel_rack/rack_state.dart';
import '../plugins/plugin_state.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../workspace/window_frame.dart';
import '../workspace/windows_state.dart';
import 'instrument_editor.dart';

/// The width the editor of an instrument is made for: a narrower window
/// scrolls it.
double channelEditorWidth(InstrumentKind k) => switch (k) {
  InstrumentKind.sampler => 620,
  InstrumentKind.plugin => pluginChannelWindow.width - windowChrome.width,
  _ => 860,
};

/// The window of an instrument when it opens: as high as its editor (in
/// Persian, whose lines are the taller ones).
Size channelWindowSize(InstrumentKind k) => Size(channelEditorWidth(k) + windowChrome.width, switch (k) {
  InstrumentKind.sampler => 612,
  InstrumentKind.trio => 936,
  InstrumentKind.orbit => 708,
  InstrumentKind.kit => 456,
  InstrumentKind.soundFont => 564,
  InstrumentKind.plugin => pluginChannelWindow.height,
});

/// Opens the window of a channel's sound: of a plugin, its own one if it
/// has one. The channel is selected, so the
/// typing keyboard and a MIDI keyboard play what is being edited.
void openChannelWindow(WidgetRef ref, int channelId) {
  final ch = ref.read(projectProvider).channelById(channelId);
  if (ch == null) return;
  _playThis(ref, channelId);
  if (ch.instrument.plugin != null) {
    unawaited(ref.read(pluginLinkProvider).show(channelPluginKey(channelId)));
    return;
  }
  ref
      .read(windowsProvider.notifier)
      .open(WindowKind.channel, channelId, size: channelWindowSize(ch.instrument.kind), min: ChannelWindow.minSize);
}

void _playThis(WidgetRef ref, int channelId) {
  final selected = ref.read(rackViewProvider).selected;
  if (selected.length != 1 || !selected.contains(channelId)) ref.read(rackViewProvider.notifier).select(channelId);
}

/// The window of a channel: the editor of its instrument. It stays open
/// while the song plays, so a sound can be shaped in its place.
class ChannelWindow extends ConsumerWidget {
  const ChannelWindow({super.key, required this.place});

  static const minSize = pluginChannelWindowMin;

  final WindowPlace place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = place.window.id;
    final ch = ref.watch(
      projectProvider.select((p) {
        final ch = p.channelById(id);
        return ch == null ? null : (name: ch.name, color: ch.color, kind: ch.instrument.kind);
      }),
    );
    if (ch == null) return const SizedBox.shrink();
    final l = L10n.of(context);
    final keys = ref.watch(shortcutsProvider);
    final kind = instrumentKindName(l, ch.kind);
    return WindowFrame(
      place: place,
      min: minSize,
      label: '${ch.name} · $kind',
      onUsed: () => _playThis(ref, id),
      header: [
        Container(
          width: 4,
          height: 14,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          color: context.colors.paletteAt(ch.color),
        ),
        const SizedBox(width: Sp.x1),
        WindowTitle(ch.name, detail: kind),
        const SizedBox(width: Sp.x2),
        Mm6Button(
          icon: Mm6Icons.pianoRoll,
          iconSize: 13,
          height: 22,
          minWidth: 24,
          semanticLabel: l.chPianoRoll,
          hint: keys.hint(l, l.chPianoRollHint, const [AppCommand.panelPianoRoll]),
          onPressed: () => openPianoRoll(ref, id),
        ),
      ],
      child: ch.kind == InstrumentKind.plugin
          ? PluginChannelEditor(channelId: id)
          : WindowScroll(
              width: channelEditorWidth(ch.kind),
              padding: const EdgeInsets.fromLTRB(Sp.x4, Sp.x3, Sp.x4, Sp.x4),
              child: ch.kind == InstrumentKind.sampler ? SamplerEditor(channelId: id) : InstrumentEditor(channelId: id),
            ),
    );
  }
}
