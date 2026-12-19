import 'dart:async';
import 'dart:isolate';

import 'os.dart';

/// Runs [work] on an isolate of its own, so that the interface stays
/// fluent; it must not use the caller's state.
///
/// A browser has no isolates for this: there [work] runs on the page's own
/// thread, after the current event.
Future<R> inBackground<R>(FutureOr<R> Function() work) => onWeb ? Future(work) : Isolate.run(work);
