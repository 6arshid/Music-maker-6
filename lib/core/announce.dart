import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Has the screen reader say [text], if one is running: for what changed
/// somewhere else than at the control that has the keyboard (the step under
/// the cursor, the strip the arrow keys went to).
void announce(BuildContext context, String text) {
  if (!SemanticsBinding.instance.semanticsEnabled) return;
  SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
}
