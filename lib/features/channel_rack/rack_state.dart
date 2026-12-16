import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/scrolling.dart';
import '../../core/theme/theme.dart' show Sp;
import '../../model/project.dart';
import '../../model/project_notifier.dart';

/// The ones of [channels] in [group] ('' = all).
List<Channel> channelsIn(List<Channel> channels, String group) => group.isEmpty
    ? channels
    : [
        for (final c in channels)
          if (c.group == group) c,
      ];

/// View state of the Channel Rack (not part of the project, not undoable).
@immutable
class RackViewState {
  const RackViewState({this.selected = const {}, this.group = '', this.graphLane, this.cursor});

  /// Selected channel ids.
  final Set<int> selected;

  /// Group filter ('' = all channels).
  final String group;

  /// Open step-graph lane, null = graph hidden.
  final StepLane? graphLane;

  /// The step that the keyboard is at, in the selected channels; null while
  /// the mouse is used.
  final int? cursor;

  /// The ones of [channels] that the rack shows.
  List<Channel> shownOf(List<Channel> channels) => channelsIn(channels, group);

  RackViewState copyWith({
    Set<int>? selected,
    String? group,
    StepLane? graphLane,
    bool closeGraph = false,
    int? cursor,
    bool hideCursor = false,
  }) => RackViewState(
    selected: selected ?? this.selected,
    group: group ?? this.group,
    graphLane: closeGraph ? null : (graphLane ?? this.graphLane),
    cursor: hideCursor ? null : (cursor ?? this.cursor),
  );
}

final rackViewProvider = NotifierProvider<RackViewNotifier, RackViewState>(RackViewNotifier.new);

class RackViewNotifier extends Notifier<RackViewState> {
  @override
  RackViewState build() => const RackViewState();

  /// Height of a channel's row.
  static const double rowHeight = 30;

  /// Scrolls the rows (kept by the widget).
  ScrollController? scroller;

  /// Click selects one channel; Ctrl-click toggles it in the selection.
  void select(int id, {bool additive = false}) {
    if (additive) {
      final s = {...state.selected};
      s.contains(id) ? s.remove(id) : s.add(id);
      state = state.copyWith(selected: s);
    } else {
      state = state.copyWith(selected: {id});
    }
  }

  void selectAll(Iterable<int> ids) => state = state.copyWith(selected: Set.unmodifiable(ids));

  void clearSelection() => state = state.copyWith(selected: const {});

  void setCursor(int? step) {
    if (step != state.cursor) state = state.copyWith(cursor: step, hideCursor: step == null);
  }

  /// Scrolls just far enough to show row [i], as soon as it is laid out.
  void reveal(int i) {
    if (scroller == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final s = scroller;
        if (s == null || !s.hasClients) return;
        final p = s.position;
        final top = Sp.x1 + i * rowHeight;
        final to = scrollInto(top, top + rowHeight, p.pixels, p.viewportDimension, air: Sp.x1);
        if (to != p.pixels) s.jumpTo(to.clamp(0.0, p.maxScrollExtent));
      })
      ..ensureVisualUpdate();
  }

  void setGroup(String group) => state = state.copyWith(group: group);

  void showGraph(StepLane? lane) => state = lane == null || lane == state.graphLane
      ? state.copyWith(closeGraph: true)
      : state.copyWith(graphLane: lane);
}
