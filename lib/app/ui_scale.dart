import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Scales the entire interface (80–150 %) by laying the app out in a
/// smaller/larger logical space and transforming it to fill the window.
/// Pointer input is mapped through the same transform.
///
/// The app is never laid out in less than [room]: in a window too small
/// for the chosen scale everything is drawn smaller, not cut off.
class UiScale extends StatelessWidget {
  const UiScale({super.key, required this.scale, this.room = minRoom, required this.child});

  final double scale;

  /// The least room [child] works in.
  final Size room;
  final Widget child;

  /// The least room the main window's layout works in.
  static const minRoom = Size(880, 480);

  /// The scale really used in a window of [window] size.
  static double effective(double scale, Size window, [Size room = minRoom]) {
    if (window.isEmpty || !window.isFinite) return scale;
    final fits = math.min(window.width / room.width, window.height / room.height);
    return math.max(0.4, math.min(scale, fits));
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // The same widgets at every scale, so nothing below loses its state
    // when the window or the scale changes.
    return LayoutBuilder(
      builder: (context, box) {
        final scale = effective(this.scale, box.biggest, room);
        final size = Size(box.maxWidth / scale, box.maxHeight / scale);
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: size.width,
            maxWidth: size.width,
            minHeight: size.height,
            maxHeight: size.height,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: mq.copyWith(
                  size: size,
                  devicePixelRatio: mq.devicePixelRatio * scale,
                  padding: mq.padding / scale,
                  viewPadding: mq.viewPadding / scale,
                  viewInsets: mq.viewInsets / scale,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
