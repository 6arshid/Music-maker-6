import 'dart:async';
import 'dart:js_interop';
import 'dart:math';

import 'package:web/web.dart' as web;

import '../../core/fs.dart';
import 'session_lock.dart';

/// Tells this tab's sessions from those of another one.
final String sessionTag = 'tab${Random().nextInt(1 << 30)}';

String _name(String id) => 'mm6-autosave-$id';

/// Holds session [id] with a Web Lock for as long as the tab is open, and
/// writes its lock file at [path] so the session can be found; null when
/// the browser refuses.
Future<SessionLock?> holdSession(String id, String path) async {
  final granted = Completer<bool>();
  final released = Completer<void>();
  try {
    web.window.navigator.locks.request(
      _name(id),
      ((web.Lock? lock) {
        granted.complete(lock != null);
        return released.future.toJS;
      }).toJS,
    );
    if (!await granted.future) return null;
    fs.file(path).writeAsStringSync(sessionTag);
  } catch (_) {
    if (!released.isCompleted) released.complete();
    return null;
  }
  return _WebLock(released);
}

/// Of the sessions in [lockFiles] (id → lock file), those another open tab
/// holds.
Future<Set<String>> sessionsHeld(Map<String, String> lockFiles) async {
  try {
    final state = await web.window.navigator.locks.query().toDart;
    final held = {for (final l in state.held.toDart) l.name};
    return {
      for (final id in lockFiles.keys)
        if (held.contains(_name(id))) id,
    };
  } catch (_) {
    // Nothing known: no session counts as left behind.
    return lockFiles.keys.toSet();
  }
}

class _WebLock implements SessionLock {
  _WebLock(this._released);

  final Completer<void> _released;

  @override
  void release() {
    if (!_released.isCompleted) _released.complete();
  }
}
