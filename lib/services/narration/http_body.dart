import 'dart:async';

import 'narration_provider.dart';

/// Hands every piece of [body] (an HTTP answer) to [onChunk] and completes
/// at its end. [cancel] ends it at once and closes the connection, also
/// while nothing comes in: `HttpClientRequest.abort` does nothing once the
/// answer has begun. Nothing for as long as [idle] is a [TimeoutException].
Future<void> readBody(
  Stream<List<int>> body,
  void Function(List<int> chunk) onChunk, {
  required Duration idle,
  NarrationCancel? cancel,
}) {
  final done = Completer<void>();
  late final StreamSubscription<List<int>> reading;
  void fail(Object error, [StackTrace? stack]) {
    if (done.isCompleted) return;
    done.completeError(error, stack);
    unawaited(reading.cancel());
  }

  reading = body
      .timeout(idle)
      .listen(
        (chunk) {
          if (done.isCompleted) return;
          try {
            onChunk(chunk);
          } on Object catch (e, s) {
            fail(e, s);
          }
        },
        onError: fail,
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
  unawaited(cancel?.whenCancelled.then((_) => fail(const NarrationException(NarrationErrorKind.cancelled))));
  return done.future;
}
