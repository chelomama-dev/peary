import 'dart:async';

import 'package:flutter/foundation.dart';

import 'shift_dtos.dart';
import 'shift_validation.dart';

/// The paint mode's state: my shifts as the server has them, plus what I just
/// painted and hasn't been saved yet.
///
/// Painting is optimistic: [typeOn] shows a painted day at once. Changes are
/// batched and sent with `PUT /api/me/shifts` [debounce] after the last tap,
/// or right away with [flush] (leaving the mode). Erasing sends an explicit
/// `null`. If a batch fails, its days go back to what the server has and
/// [onError] is told; [retry] sends them again.
class ShiftPaintController extends ChangeNotifier {
  ShiftPaintController({
    required this.send,
    this.debounce = const Duration(milliseconds: 600),
    this.onError,
    this.onSaved,
  });

  /// Sends one batch with `PUT /api/me/shifts`.
  final Future<void> Function(List<ShiftDay> days) send;
  final Duration debounce;

  /// Called when a batch fails, with the error.
  void Function(Object error)? onError;

  /// Called after a batch is saved.
  VoidCallback? onSaved;

  /// What the server has, by date. A missing date has no shift.
  final Map<String, String> _saved = {};

  /// Painted and waiting for the debounce, by date (`null` = erase).
  final Map<String, String?> _pending = {};

  /// Sent and waiting for the answer, by date.
  final Map<String, String?> _inFlight = {};

  Timer? _timer;
  Future<void>? _sending;
  List<ShiftDay> _failed = const [];
  Object? _lastError;
  bool _disposed = false;

  /// The shift type on [date] as the user sees it now.
  String? typeOn(String date) {
    if (_pending.containsKey(date)) return _pending[date];
    if (_inFlight.containsKey(date)) return _inFlight[date];
    return _saved[date];
  }

  bool get hasUnsavedChanges => _pending.isNotEmpty || _inFlight.isNotEmpty;

  bool get isSaving => _sending != null;

  /// The error of the last batch, until the next one succeeds or [retry].
  Object? get lastError => _lastError;

  /// Puts the server's shifts for [from]..[to] in place, keeping what the
  /// user painted on top.
  void load(
    Iterable<ShiftDay> days, {
    required String from,
    required String to,
  }) {
    _saved.removeWhere(
      (date, _) => date.compareTo(from) >= 0 && date.compareTo(to) <= 0,
    );
    for (final day in days) {
      final typeId = day.shiftTypeId;
      if (typeId != null) _saved[day.date] = typeId;
    }
    _notify();
  }

  /// Paints [date] with [shiftTypeId], or erases it when `null`.
  void paint(String date, String? shiftTypeId) {
    if (typeOn(date) == shiftTypeId) return;
    if (!_inFlight.containsKey(date) && _saved[date] == shiftTypeId) {
      // Back to what the server has: nothing to send.
      _pending.remove(date);
    } else {
      _pending[date] = shiftTypeId;
    }
    _notify();
    _timer?.cancel();
    _timer = Timer(debounce, () {
      _timer = null;
      unawaited(flush());
    });
  }

  /// Forgets every change of a shift type that was deleted.
  void forgetType(String shiftTypeId) {
    _saved.removeWhere((_, typeId) => typeId == shiftTypeId);
    _pending.removeWhere((_, typeId) => typeId == shiftTypeId);
    _notify();
  }

  /// Sends what is pending now. Completes when everything painted so far is
  /// saved, with the error if a batch failed (`null` on success).
  Future<Object?> flush() async {
    _timer?.cancel();
    _timer = null;
    while (_sending != null) {
      await _sending;
    }
    if (_disposed) return null;
    if (_pending.isEmpty) return null;

    final batch = Map<String, String?>.of(_pending);
    _pending.clear();
    _inFlight.addAll(batch);
    final days = [
      for (final entry in batch.entries)
        ShiftDay(date: entry.key, shiftTypeId: entry.value),
    ]..sort((a, b) => a.date.compareTo(b.date));
    final done = Completer<void>();
    _sending = done.future;
    _notify();

    Object? error;
    try {
      for (var i = 0; i < days.length; i += kMaxPaintDays) {
        final chunk = days.sublist(
          i,
          i + kMaxPaintDays > days.length ? days.length : i + kMaxPaintDays,
        );
        await send(chunk);
        for (final day in chunk) {
          final typeId = day.shiftTypeId;
          if (typeId == null) {
            _saved.remove(day.date);
          } else {
            _saved[day.date] = typeId;
          }
          _inFlight.remove(day.date);
        }
      }
    } catch (e) {
      error = e;
      _failed = [
        for (final day in days)
          if (_inFlight.containsKey(day.date)) day,
      ];
    } finally {
      // Whatever didn't make it goes back to what the server has.
      _inFlight.clear();
      _sending = null;
      done.complete();
    }

    if (_disposed) return error;
    _lastError = error;
    _notify();
    if (error != null) {
      onError?.call(error);
      return error;
    }
    onSaved?.call();
    if (_pending.isNotEmpty) return flush();
    return null;
  }

  /// Paints the days of the failed batch again and sends them, keeping
  /// anything painted on them since.
  Future<Object?> retry() {
    for (final day in _failed) {
      if (!_pending.containsKey(day.date)) {
        _pending[day.date] = day.shiftTypeId;
      }
    }
    _failed = const [];
    _lastError = null;
    _notify();
    return flush();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
