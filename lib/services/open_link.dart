import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens [link] outside the app (browser, mail, a store app). False when
/// nothing on the system can.
typedef OpenLink = Future<bool> Function(Uri link);

Future<bool> openLink(Uri link) async {
  try {
    return await launchUrl(link, mode: LaunchMode.externalApplication);
  } on PlatformException {
    return false;
  }
}

/// Overridden in tests.
final openLinkProvider = Provider<OpenLink>((ref) => openLink);
