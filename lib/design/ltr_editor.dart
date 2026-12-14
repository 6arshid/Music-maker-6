import 'package:flutter/widgets.dart';

/// RTL rule: time runs left-to-right in every language. Wrap every
/// time-based editor (playlist, piano roll, step sequencer, automation,
/// waveform) in this widget.
class LtrEditor extends StatelessWidget {
  const LtrEditor({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.ltr, child: child);
}
