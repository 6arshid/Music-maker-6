import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Parts of the window the tour points at, besides the panels.
enum TourPlace { menu, transport, hints }

/// Where the parts of the window are; the tour asks for it.
final tourSpotsProvider = Provider<TourSpots>((ref) => TourSpots());

class TourSpots {
  final _places = <Object, State>{};

  /// The box of [spot], or null while it is not on the screen.
  RenderBox? boxOf(Object spot) {
    final place = _places[spot];
    if (place == null || !place.mounted) return null;
    final box = place.context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }
}

/// Marks [child] as a part of the window the tour can point at: a
/// [TourPlace], or a panel by its `PanelId`.
class TourSpot extends ConsumerStatefulWidget {
  const TourSpot({super.key, required this.spot, required this.child});

  final Object spot;
  final Widget child;

  @override
  ConsumerState<TourSpot> createState() => _TourSpotState();
}

class _TourSpotState extends ConsumerState<TourSpot> {
  late final _places = ref.read(tourSpotsProvider)._places;

  @override
  void initState() {
    super.initState();
    _places[widget.spot] = this;
  }

  @override
  void didUpdateWidget(TourSpot old) {
    super.didUpdateWidget(old);
    if (old.spot == widget.spot) return;
    if (_places[old.spot] == this) _places.remove(old.spot);
    _places[widget.spot] = this;
  }

  @override
  void dispose() {
    // A panel that moved has its new place by now.
    if (_places[widget.spot] == this) _places.remove(widget.spot);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
