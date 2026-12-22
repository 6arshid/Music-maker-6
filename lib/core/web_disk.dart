import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'disk_mirror.dart';
import 'fs.dart';

/// The browser's lasting storage for the app's files: an IndexedDB store
/// with one record per file, kept in step every few seconds and when the
/// page is hidden or closed.
abstract final class WebDisk {
  static DiskMirror? _mirror;

  /// The last failure to store files (the browser's storage is full, say).
  static String? lastError;

  static Future<void> start(FileSystem fs) async {
    if (_mirror != null) return;
    final FileStore store;
    try {
      store = await _IndexedDbStore.open();
    } catch (e) {
      // Private windows may refuse storage: the app works, nothing lasts.
      lastError = '$e';
      web.console.warn('Edner records 6: no lasting storage: $e'.toJS);
      return;
    }
    final mirror = _mirror = DiskMirror(fs, store);
    await mirror.restore();
    // Ask the browser not to clear the files when space runs short.
    unawaited(web.window.navigator.storage.persist().toDart.then((_) {}, onError: (_) {}));
    Timer.periodic(const Duration(seconds: 2), (_) => _sync());
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'hidden') _sync();
      }).toJS,
    );
    web.window.addEventListener(
      'pagehide',
      ((web.Event _) {
        _sync();
      }).toJS,
    );
  }

  static Future<void> _sync() async {
    try {
      await _mirror?.sync();
      lastError = null;
    } catch (e) {
      lastError = '$e';
      web.console.error('Edner records 6: storing files failed: $e'.toJS);
    }
  }
}

class _IndexedDbStore implements FileStore {
  _IndexedDbStore(this._db);

  final web.IDBDatabase _db;
  static const _name = 'mm6-files';
  static const _files = 'files';

  static Future<_IndexedDbStore> open() async {
    final request = web.window.indexedDB.open(_name, 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result! as web.IDBDatabase).createObjectStore(_files);
    }).toJS;
    return _IndexedDbStore((await _result(request))! as web.IDBDatabase);
  }

  static Future<JSAny?> _result(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) => done.complete(request.result)).toJS;
    request.onerror = ((web.Event _) => done.completeError(request.error?.message ?? 'IndexedDB failed')).toJS;
    return done.future;
  }

  static Future<void> _finished(web.IDBTransaction t) {
    final done = Completer<void>();
    t.oncomplete = ((web.Event _) => done.complete()).toJS;
    t.onerror = ((web.Event _) => done.completeError(t.error?.message ?? 'IndexedDB failed')).toJS;
    t.onabort = ((web.Event _) => done.completeError(t.error?.message ?? 'IndexedDB aborted')).toJS;
    return done.future;
  }

  @override
  Future<Map<String, Uint8List>> loadAll() async {
    final store = _db.transaction(_files.toJS, 'readonly').objectStore(_files);
    final keys = (await _result(store.getAllKeys()))! as JSArray<JSString>;
    final values = (await _result(store.getAll()))! as JSArray<JSUint8Array>;
    final k = keys.toDart;
    final v = values.toDart;
    return {for (var i = 0; i < k.length && i < v.length; i++) k[i].toDart: v[i].toDart};
  }

  @override
  Future<void> put(String path, Uint8List bytes) {
    final t = _db.transaction(_files.toJS, 'readwrite');
    t.objectStore(_files).put(bytes.toJS, path.toJS);
    return _finished(t);
  }

  @override
  Future<void> delete(String path) {
    final t = _db.transaction(_files.toJS, 'readwrite');
    t.objectStore(_files).delete(path.toJS);
    return _finished(t);
  }
}
