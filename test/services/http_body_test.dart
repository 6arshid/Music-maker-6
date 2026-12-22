import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/services/narration/http_body.dart';
import 'package:edner_records_6/services/narration/narration_provider.dart';

void main() {
  late StreamController<List<int>> body;
  late bool closed;
  const long = Duration(seconds: 30);

  setUp(() {
    closed = false;
    body = StreamController(onCancel: () => closed = true);
  });

  test('the pieces in order, then the end', () async {
    final got = <int>[];
    final run = readBody(body.stream, got.addAll, idle: long);
    body
      ..add([1, 2])
      ..add([3]);
    await body.close();
    await run;
    expect(got, [1, 2, 3]);
  });

  test('silence for too long is a timeout, and the connection is let go', () async {
    final run = readBody(body.stream, (_) {}, idle: const Duration(milliseconds: 50));
    body.add([1]);
    await expectLater(run, throwsA(isA<TimeoutException>()));
    expect(closed, isTrue);
  });

  test('cancelling ends it while nothing comes in', () async {
    final cancel = NarrationCancel();
    final run = readBody(body.stream, (_) {}, idle: long, cancel: cancel);
    cancel.cancel();
    await expectLater(
      run,
      throwsA(isA<NarrationException>().having((e) => e.kind, 'kind', NarrationErrorKind.cancelled)),
    );
    expect(closed, isTrue);
  });

  test('a connection error, or a piece that cannot be used, ends it once', () async {
    final broken = readBody(body.stream, (_) {}, idle: long);
    body
      ..addError(StateError('connection lost'))
      ..add([1]);
    await expectLater(broken, throwsStateError);
    expect(closed, isTrue);

    final second = StreamController<List<int>>();
    var pieces = 0;
    final refused = readBody(second.stream, (_) => throw ArgumentError('${++pieces}'), idle: long);
    second
      ..add([1])
      ..add([2]);
    await expectLater(refused, throwsArgumentError);
    expect(pieces, 1);
  });
}
