import 'package:flutter/widgets.dart';

import '../features/phone/phone_home.dart';
import '../features/sync/sync_agent.dart';
import '../services/phone_link.dart';
import 'shell.dart';

/// What the app starts with: the studio, or on a phone the library, from
/// where the studio can be opened.
class AppHome extends StatelessWidget {
  const AppHome({super.key});

  /// Phones are narrower than this in one direction, tablets are not.
  static const double _phone = 600;

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    final phone = onMobile && view.physicalSize.shortestSide / view.devicePixelRatio < _phone;
    return SyncAgent(child: phone ? const PhoneHome() : const Shell());
  }
}
