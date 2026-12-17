import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether this runs on a phone or tablet.
bool get onMobile => Platform.isAndroid || Platform.isIOS;

/// What a phone does for the app beyond Flutter (`MainActivity`). On other
/// systems nothing of it is needed, and nothing happens.
class PhoneLink {
  PhoneLink() {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'link' && call.arguments is String) _links.add(call.arguments as String);
    });
  }

  static const _channel = MethodChannel('mm6/device');
  final _links = StreamController<String>.broadcast();

  Future<T?> _ask<T>(String what, [Object? arguments]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<T>(what, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// What the user calls this device.
  Future<String> deviceName() async {
    final name = await _ask<String>('name') ?? (Platform.isIOS ? 'iPhone' : Platform.localHostname);
    return name.trim().isEmpty ? 'Music Maker 6' : name;
  }

  /// Lets messages to everybody on the Wi-Fi through, which costs power.
  Future<void> hear(bool on) => _ask<void>('hear', on);

  /// Keeps the screen on, so that copying does not stop with it.
  Future<void> stayAwake(bool on) => _ask<void>('awake', on);

  /// The pairing link the app was opened with, once.
  Future<String?> firstLink() => _ask<String>('link');

  /// Those it is opened with later.
  Stream<String> get links => _links.stream;

  /// Hands a file to another app. False when there is none to take it.
  Future<bool> share(String path) async => await _ask<bool>('share', path) ?? false;
}

final phoneLinkProvider = Provider<PhoneLink>((ref) => PhoneLink());
