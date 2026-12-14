import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../model/project_notifier.dart';

/// View state of the Channel Rack (not part of the project, not undoable).
@immutable
class RackViewState {
  const RackViewState({this.selected = const {}, this.group = '', this.graphLane});

  /// Selected channel ids.
  final Set<int> selected;

  /// Group filter ('' = all channels).
  final String group;

  /// Open step-graph lane, null = graph hidden.
  final StepLane? graphLane;

  RackViewState copyWith({Set<int>? selected, String? group, StepLane? graphLane, bool closeGraph = false}) =>
      RackViewState(
        selected: selected ?? this.selected,
        group: group ?? this.group,
        graphLane: closeGraph ? null : (graphLane ?? this.graphLane),
      );
}

final rackViewProvider = NotifierProvider<RackViewNotifier, RackViewState>(RackViewNotifier.new);

class RackViewNotifier extends Notifier<RackViewState> {
  @override
  RackViewState build() => const RackViewState();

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

  void clearSelection() => state = state.copyWith(selected: const {});

  void setGroup(String group) => state = state.copyWith(group: group);

  void showGraph(StepLane? lane) => state = lane == null || lane == state.graphLane
      ? state.copyWith(closeGraph: true)
      : state.copyWith(graphLane: lane);
}
