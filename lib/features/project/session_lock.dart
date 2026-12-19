/// Which autosave sessions belong to an app that is still running.
///
/// On a computer a session holds a lock on its file for as long as the app
/// runs; the system lets go of it when the app ends in any way. A browser
/// has no file locks: there the tab holds a Web Lock of the same name,
/// which the browser lets go of when the tab closes.
library;

export 'session_lock_io.dart' if (dart.library.js_interop) 'session_lock_web.dart';

/// A session held by this app.
abstract interface class SessionLock {
  void release();
}
