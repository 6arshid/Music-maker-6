import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Text shown in the hint bar at the bottom of the window.
final hintProvider = NotifierProvider<HintNotifier, String?>(HintNotifier.new);

class HintNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String text) => state = text;

  void clear(String text) {
    if (state == text) state = null;
  }
}

/// Publishes [message] to the hint bar while the pointer is over [child],
/// and exposes it to screen readers.
class Hint extends ConsumerWidget {
  const Hint({super.key, required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      hint: message,
      child: MouseRegion(
        onEnter: (_) => ref.read(hintProvider.notifier).show(message),
        onExit: (_) => ref.read(hintProvider.notifier).clear(message),
        child: child,
      ),
    );
  }
}
