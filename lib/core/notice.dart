import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A short message for the hint bar. A [warning] (a take that could not be
/// saved, files that are missing) is marked with the record colour.
@immutable
class Notice {
  const Notice(this.text, {this.warning = false});

  final String text;
  final bool warning;

  @override
  String toString() => text;
}

/// The hint bar's message slot; a message clears itself after a while.
class AppNotice extends Notifier<Notice?> {
  static const showFor = Duration(seconds: 8);

  /// For small confirmations ("3 notes copied").
  static const brief = Duration(seconds: 3);
  Timer? _timer;

  @override
  Notice? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String text, {bool warning = false, Duration lasting = showFor}) {
    _timer?.cancel();
    _timer = Timer(lasting, clear);
    state = Notice(text, warning: warning);
  }

  void warn(String text) => show(text, warning: true);

  void clear() {
    _timer?.cancel();
    _timer = null;
    state = null;
  }
}

final appNoticeProvider = NotifierProvider<AppNotice, Notice?>(AppNotice.new);
