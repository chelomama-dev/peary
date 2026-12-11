import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/api/api_exception.dart';
import 'device_location.dart';
import 'location_dtos.dart';
import 'location_repository.dart';
import 'location_task_scheduler.dart';

/// What one attempt to send my position ended in.
enum ReportOutcome {
  /// Sent, and I still share with some group.
  sent,

  /// The API says I share with no group: nothing was stored and the
  /// background task was cancelled.
  stoppedSharing,

  /// The permission doesn't allow reading the location from here.
  noPermission,

  /// The phone's location is turned off.
  locationOff,

  /// The phone had no position to give.
  noFix,

  /// No session, or the API refused it.
  notSignedIn,

  /// The network or the API failed; the next run tries again.
  failed,
}

/// The `data` of a push that asks for a fresh position (docs/api.md, "Push
/// notifications"). It is answered without showing anything.
bool isLocationRequest(Map<String, dynamic> data) =>
    data['type'] == 'locationRequest';

/// From the background only "Permitir todo el tiempo" lets Android give a
/// position; with the app open, "Mientras se usa la app" is enough.
bool canReadLocation(LocationAccess access, {required bool inBackground}) =>
    inBackground ? access == LocationAccess.always : access.allowsForeground;

/// The phone's clock may run ahead: the API refuses a `capturedAt` more than
/// 5 minutes in the future, so it never goes past now.
DateTime clampCapturedAt(DateTime capturedAt, DateTime now) {
  final utc = capturedAt.toUtc();
  final nowUtc = now.toUtc();
  return utc.isAfter(nowUtc) ? nowUtc : utc;
}

/// Whether the background task should be running: `GET /api/me` says I
/// share with some group, and Android lets it read the location with the
/// app closed. With "while in use" it would only wake up to do nothing.
bool shouldRunBackgroundTask({
  required bool sharesWithAnyGroup,
  required LocationAccess access,
}) =>
    sharesWithAnyGroup && canReadLocation(access, inBackground: true);

/// Sends my position once: one fix, one `PUT /api/me/location` (ADR 0011).
///
/// The same code runs in the periodic background task, for a
/// `locationRequest` push, and from the app (opening it, the map, turning
/// sharing on). Never throws.
class LocationReporter {
  LocationReporter({
    required this._device,
    required this._repository,
    required this._scheduler,
    required this.inBackground,
    this.fixTimeLimit = const Duration(seconds: 20),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DeviceLocation _device;
  final LocationRepository _repository;
  final LocationTaskScheduler _scheduler;
  final DateTime Function() _now;

  /// Running without the app on screen.
  final bool inBackground;

  /// How long to wait for a fix before using the last known position.
  final Duration fixTimeLimit;

  Future<ReportOutcome>? _inFlight;

  /// One at a time: a second call while one runs gets the same answer.
  Future<ReportOutcome> report() =>
      _inFlight ??= _report().whenComplete(() => _inFlight = null);

  Future<ReportOutcome> _report() async {
    try {
      final access = await _device.access();
      if (!canReadLocation(access, inBackground: inBackground)) {
        return _log(ReportOutcome.noPermission);
      }
      if (!await _device.isServiceEnabled()) {
        return _log(ReportOutcome.locationOff);
      }
      final fix = await _fix();
      if (fix == null) return _log(ReportOutcome.noFix);

      final bool sharing;
      try {
        sharing = await _repository.sendMyLocation(
          MyLocationRequest(
            latitude: fix.latitude,
            longitude: fix.longitude,
            accuracy: fix.accuracy,
            capturedAt: clampCapturedAt(fix.capturedAt, _now()),
          ),
        );
      } on ApiException catch (error) {
        return _log(
          error.statusCode == 401
              ? ReportOutcome.notSignedIn
              : ReportOutcome.failed,
        );
      }
      if (!sharing) {
        await _scheduler.stop();
        return _log(ReportOutcome.stoppedSharing);
      }
      return ReportOutcome.sent;
    } on Object catch (error) {
      debugPrint('Location not sent: ${error.runtimeType}');
      return ReportOutcome.failed;
    }
  }

  Future<PositionFix?> _fix() async {
    try {
      return await _device.currentFix(timeLimit: fixTimeLimit);
    } on Object catch (error) {
      debugPrint('No location fix: ${error.runtimeType}');
      return null;
    }
  }

  ReportOutcome _log(ReportOutcome outcome) {
    // Never the position itself: it is personal data.
    debugPrint('Location report: ${outcome.name}');
    return outcome;
  }
}
