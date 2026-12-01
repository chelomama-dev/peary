import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/calendar_dates.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shift_paint_controller.dart';
import 'package:peary/features/calendar/data/shift_validation.dart';

const _debounce = Duration(milliseconds: 20);

class _Server {
  final List<List<ShiftDay>> batches = [];
  Object? failWith;
  Completer<void>? gate;

  Future<void> send(List<ShiftDay> days) async {
    batches.add(days);
    // Decided when the batch arrives, whatever the test changes afterwards.
    final error = failWith;
    if (gate != null) await gate!.future;
    if (error != null) throw error;
  }
}

Future<void> _wait([Duration d = const Duration(milliseconds: 60)]) =>
    Future<void>.delayed(d);

void main() {
  late _Server server;
  late ShiftPaintController controller;
  late List<Object> errors;

  setUp(() {
    server = _Server();
    errors = [];
    controller = ShiftPaintController(
      send: server.send,
      debounce: _debounce,
      onError: errors.add,
    );
    controller.load(
      const [ShiftDay(date: '2026-12-01', shiftTypeId: 'M')],
      from: '2026-11-30',
      to: '2027-01-10',
    );
  });

  tearDown(() => controller.dispose());

  test('paints optimistically before anything is sent', () {
    controller.paint('2026-12-02', 'N');
    expect(controller.typeOn('2026-12-02'), 'N');
    expect(controller.hasUnsavedChanges, isTrue);
    expect(server.batches, isEmpty);
  });

  test('keeps the error while an earlier failed day is unsaved', () async {
    server.failWith = const ApiException(message: 'Sin conexión.');
    controller.paint('2026-12-02', 'N');
    await _wait();
    server.failWith = null;
    controller.paint('2026-12-03', 'N');
    await _wait();
    expect(controller.lastError, isNotNull);

    expect(await controller.retry(), isNull);
    expect(controller.lastError, isNull);
    expect(controller.typeOn('2026-12-02'), 'N');
  });

  test('batches taps and sends once after the debounce', () async {
    controller.paint('2026-12-02', 'N');
    controller.paint('2026-12-03', 'N');
    controller.paint('2026-12-04', 'L');
    await _wait();
    expect(server.batches, hasLength(1));
    expect(server.batches.single, const [
      ShiftDay(date: '2026-12-02', shiftTypeId: 'N'),
      ShiftDay(date: '2026-12-03', shiftTypeId: 'N'),
      ShiftDay(date: '2026-12-04', shiftTypeId: 'L'),
    ]);
    expect(controller.hasUnsavedChanges, isFalse);
    expect(controller.typeOn('2026-12-03'), 'N');
  });

  test('abandoned halfway, the next batch is not sent', () async {
    server.gate = Completer<void>();
    for (var day = 0; day < kMaxPaintDays + 1; day++) {
      controller.paint(
        formatApiDate(addDays(DateTime(2026, 12, 2), day)),
        'N',
      );
    }
    final flush = controller.flush();
    await _wait();
    controller.abandon();
    server.gate!.complete();

    expect(await flush, isNull);
    expect(server.batches, hasLength(1));
    expect(controller.hasUnsavedChanges, isFalse);

    controller.paint('2026-12-02', 'L');
    await _wait();
    expect(server.batches, hasLength(1));
    expect(errors, isEmpty);
  });

  test('each tap restarts the debounce', () async {
    controller.paint('2026-12-02', 'N');
    await _wait(const Duration(milliseconds: 10));
    controller.paint('2026-12-03', 'N');
    await _wait(const Duration(milliseconds: 10));
    expect(server.batches, isEmpty);
    await _wait();
    expect(server.batches, hasLength(1));
    expect(server.batches.single, hasLength(2));
  });

  test('erasing sends an explicit null', () async {
    controller.paint('2026-12-01', null);
    expect(controller.typeOn('2026-12-01'), isNull);
    await _wait();
    expect(server.batches.single,
        const [ShiftDay(date: '2026-12-01', shiftTypeId: null)]);
    expect(
      server.batches.single.single.toJson(),
      {'date': '2026-12-01', 'shiftTypeId': null},
    );
  });

  test('painting a day back to what the server has sends nothing', () async {
    controller.paint('2026-12-01', 'N');
    controller.paint('2026-12-01', 'M');
    await _wait();
    expect(server.batches, isEmpty);
    expect(controller.hasUnsavedChanges, isFalse);
  });

  test('flush sends right away, without waiting for the debounce', () async {
    final slow = ShiftPaintController(
      send: server.send,
      debounce: const Duration(minutes: 1),
    );
    addTearDown(slow.dispose);
    slow.paint('2026-12-05', 'T');
    final error = await slow.flush();
    expect(error, isNull);
    expect(server.batches.single,
        const [ShiftDay(date: '2026-12-05', shiftTypeId: 'T')]);
  });

  test('reverts the batch and reports the error when saving fails', () async {
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-01', 'N');
    controller.paint('2026-12-02', 'N');
    await _wait();
    expect(controller.typeOn('2026-12-01'), 'M');
    expect(controller.typeOn('2026-12-02'), isNull);
    expect(controller.lastError, isA<ApiException>());
    expect(errors, hasLength(1));
    expect(controller.hasUnsavedChanges, isFalse);
  });

  test('retry sends the failed days again', () async {
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'N');
    await _wait();
    server.failWith = null;
    final error = await controller.retry();
    expect(error, isNull);
    expect(server.batches, hasLength(2));
    expect(server.batches.last,
        const [ShiftDay(date: '2026-12-02', shiftTypeId: 'N')]);
    expect(controller.typeOn('2026-12-02'), 'N');
    expect(controller.lastError, isNull);
  });

  test('a day painted while a batch is in flight keeps the newest value',
      () async {
    server.gate = Completer<void>();
    controller.paint('2026-12-02', 'N');
    final first = controller.flush();
    await _wait(const Duration(milliseconds: 5));
    expect(controller.isSaving, isTrue);
    controller.paint('2026-12-02', 'L');
    expect(controller.typeOn('2026-12-02'), 'L');
    server.gate!.complete();
    server.gate = null;
    await first;
    await _wait();
    expect(server.batches.map((b) => b.single.shiftTypeId), ['N', 'L']);
    expect(controller.typeOn('2026-12-02'), 'L');
  });

  test('reloading the month keeps what is not saved yet', () {
    controller.paint('2026-12-02', 'N');
    controller.load(const [], from: '2026-11-30', to: '2027-01-10');
    expect(controller.typeOn('2026-12-01'), isNull);
    expect(controller.typeOn('2026-12-02'), 'N');
  });

  test('flush reports a batch that fails while it waits', () async {
    server.gate = Completer<void>();
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'N');
    unawaited(controller.flush());
    await _wait(const Duration(milliseconds: 5));
    final leaving = controller.flush();
    server.gate!.complete();
    expect(await leaving, isA<ApiException>());
    expect(controller.lastError, isA<ApiException>());
    expect(server.batches, hasLength(1));
  });

  test('flush reports the failed batch even if the next one is saved',
      () async {
    final gate = server.gate = Completer<void>();
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'N');
    unawaited(controller.flush());
    await _wait(const Duration(milliseconds: 5));
    controller.paint('2026-12-03', 'L');
    final leaving = controller.flush();
    server.failWith = null;
    server.gate = null;
    gate.complete();
    expect(await leaving, isA<ApiException>());
    expect(server.batches, hasLength(2));
    expect(controller.typeOn('2026-12-03'), 'L');
    expect(controller.typeOn('2026-12-02'), isNull);
    await controller.retry();
    expect(controller.typeOn('2026-12-02'), 'N');
  });

  test('a failure reported before does not stop leaving later', () async {
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'N');
    await _wait();
    expect(errors, hasLength(1));
    expect(await controller.flush(), isNull);
  });

  test('a stale retry never overwrites a newer paint', () async {
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'M');
    await _wait();
    server.failWith = null;
    controller.paint('2026-12-02', 'N');
    await _wait();
    await controller.retry();
    expect(server.batches.map((b) => b.single.shiftTypeId), ['M', 'N']);
    expect(controller.typeOn('2026-12-02'), 'N');
  });

  test('a day painted again while its batch fails is not a failure',
      () async {
    server.gate = Completer<void>();
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'M');
    unawaited(controller.flush());
    await _wait(const Duration(milliseconds: 5));
    controller.paint('2026-12-02', 'N');
    server.failWith = null;
    final gate = server.gate!;
    server.gate = null;
    gate.complete();
    await _wait();
    await controller.retry();
    expect(errors, isEmpty);
    expect(controller.lastError, isNull);
    expect(server.batches.map((b) => b.single.shiftTypeId), ['M', 'N']);
  });

  test('painting a failed day back to what is saved clears the failure',
      () async {
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-01', 'N');
    await _wait();
    server.failWith = null;
    controller.paint('2026-12-01', 'M');
    expect(controller.lastError, isNull);
    await controller.retry();
    expect(server.batches, hasLength(1));
    expect(controller.typeOn('2026-12-01'), 'M');
  });

  test('forgetting deleted types clears their days', () {
    controller.paint('2026-12-02', 'N');
    controller.paint('2026-12-03', 'L');
    controller.forgetTypesNotIn({'L'});
    expect(controller.typeOn('2026-12-01'), isNull);
    expect(controller.typeOn('2026-12-02'), isNull);
    expect(controller.typeOn('2026-12-03'), 'L');
  });

  test('forgetting a deleted type clears it in flight and once saved',
      () async {
    server.gate = Completer<void>();
    controller.paint('2026-12-02', 'N');
    final saving = controller.flush();
    await _wait(const Duration(milliseconds: 5));
    controller.forgetTypesNotIn({'M'});
    expect(controller.typeOn('2026-12-02'), isNull);
    server.gate!.complete();
    await saving;
    expect(controller.typeOn('2026-12-02'), isNull);
  });

  test('forgetting a deleted type clears it from the failed days', () async {
    server.failWith = const ApiException(statusCode: 500, message: 'Fallo');
    controller.paint('2026-12-02', 'N');
    await _wait();
    server.failWith = null;
    controller.forgetTypesNotIn({'M'});
    await controller.retry();
    expect(server.batches, hasLength(1));
    expect(controller.lastError, isNull);
  });
}
