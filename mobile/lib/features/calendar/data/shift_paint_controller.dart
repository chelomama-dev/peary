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

  /// The batch being sent; completes with its error if it left days unsaved.
  Future<Object?>? _sending;

  /// Days of failed batches not painted again since, by date.
  final Map<String, String?> _failed = {};
  Object? _lastError;
  bool _abandoned = false;
  bool _disposed = false;

  /// The shift type on [date] as the user sees it now.
  String? typeOn(String date) {
    if (_pending.containsKey(date)) return _pending[date];
    if (_inFlight.containsKey(date)) return _inFlight[date];
    return _saved[date];
  }

  bool get hasUnsavedChanges => _pending.isNotEmpty || _inFlight.isNotEmpty;

  bool get isSaving => _sending != null;

  /// The error of the last batch, until the next one succeeds, [retry], or
  /// its days are painted again.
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
    // A newer paint wins over a failed one: retry must not bring it back.
    if (_failed.containsKey(date)) {
      _failed.remove(date);
      _clearErrorIfNothingFailed();
      _notify();
    }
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

  /// Forgets every day of the shift types that no longer exist (deleted in
  /// Mis turnos: the server already deleted their shifts).
  void forgetTypesNotIn(Set<String> existingTypeIds) {
    bool gone(String? typeId) =>
        typeId != null && !existingTypeIds.contains(typeId);
    _saved.removeWhere((_, typeId) => gone(typeId));
    _pending.removeWhere((_, typeId) => gone(typeId));
    _inFlight.removeWhere((_, typeId) => gone(typeId));
    _failed.removeWhere((_, typeId) => gone(typeId));
    _clearErrorIfNothingFailed();
    _notify();
  }

  /// Sends what is pending now. Completes when everything painted so far is
  /// saved, with the error if a batch failed (`null` on success), be it the
  /// one sent now or one it had to wait for.
  Future<Object?> flush() async {
    _timer?.cancel();
    _timer = null;
    // A batch that fails while we wait leaves days unsaved: say so, or leaving
    // the mode would drop them.
    Object? waitedError;
    while (_sending != null) {
      final error = await _sending;
      waitedError ??= error;
    }
    if (_disposed || _pending.isEmpty) return waitedError;

    final batch = Map<String, String?>.of(_pending);
    _pending.clear();
    _inFlight.addAll(batch);
    final days = [
      for (final entry in batch.entries)
        ShiftDay(date: entry.key, shiftTypeId: entry.value),
    ]..sort((a, b) => a.date.compareTo(b.date));
    final done = Completer<Object?>();
    _sending = done.future;
    _notify();

    Object? error;
    try {
      for (var i = 0; i < days.length && !_abandoned; i += kMaxPaintDays) {
        final chunk = days.sublist(
          i,
          i + kMaxPaintDays > days.length ? days.length : i + kMaxPaintDays,
        );
        await send(chunk);
        for (final day in chunk) {
          // Forgotten meanwhile: its type was deleted, and its shifts with it.
          if (!_inFlight.containsKey(day.date)) continue;
          final typeId = day.shiftTypeId;
          if (typeId == null) {
            _saved.remove(day.date);
          } else {
            _saved[day.date] = typeId;
          }
          _inFlight.remove(day.date);
          _failed.remove(day.date);
        }
      }
    } catch (e) {
      for (final day in days) {
        // Not the days painted again meanwhile (a newer batch carries them)
        // nor the ones forgotten with their type: nothing is lost there.
        if (_inFlight.containsKey(day.date) &&
            !_pending.containsKey(day.date)) {
          _failed[day.date] = day.shiftTypeId;
          error = e;
        }
      }
    } finally {
      // Whatever didn't make it goes back to what the server has.
      _inFlight.clear();
      _sending = null;
      done.complete(error);
    }

    if (_disposed) return error ?? waitedError;
    // Days of an earlier batch may still be unsaved: keep saying so.
    if (error != null || _failed.isEmpty) _lastError = error;
    _notify();
    if (error != null) {
      onError?.call(error);
      return error;
    }
    onSaved?.call();
    if (_pending.isNotEmpty) return await flush() ?? waitedError;
    return waitedError;
  }

  /// Paints the days that failed again and sends them, keeping anything
  /// painted on them since.
  Future<Object?> retry() {
    if (_disposed) return Future.value();
    for (final entry in _failed.entries) {
      if (!_pending.containsKey(entry.key)) {
        _pending[entry.key] = entry.value;
      }
    }
    _failed.clear();
    _lastError = null;
    _notify();
    return flush();
  }

  /// Whoever painted has signed out: nothing more is sent.
  void abandon() {
    _abandoned = true;
    _timer?.cancel();
    _pending.clear();
    _inFlight.clear();
    _failed.clear();
    _lastError = null;
    _notify();
  }

  void _clearErrorIfNothingFailed() {
    if (_failed.isEmpty) _lastError = null;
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
