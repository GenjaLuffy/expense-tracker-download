import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../database/database_helper.dart';

/// The path of one ride. Filters out GPS noise while adding up the distance.
class RideTrack {
  final List<List<double>> points = [];
  double distance = 0; // metres
  double maxSpeed = 0; // km/h
  double speed = 0; // km/h
  DateTime? _lastTime;

  /// Returns true if the position was added to the path.
  bool add({required double lat, required double lng, required double accuracy, required double speedMps, required DateTime time}) {
    if (accuracy > 30) return false;
    // Above this, it is a GPS glitch and not a motorcycle.
    const limit = 60.0; // m/s, 216 km/h
    speed = speedMps >= 0 && speedMps < limit ? speedMps * 3.6 : 0;
    if (points.isNotEmpty) {
      final moved = Geolocator.distanceBetween(points.last[0], points.last[1], lat, lng);
      final seconds = time.difference(_lastTime!).inMilliseconds / 1000;
      // Standing still makes the position wander by a few metres.
      if (moved < 8 || seconds <= 0 || moved / seconds > limit) return false;
      distance += moved;
    }
    points.add([lat, lng]);
    _lastTime = time;
    if (speed > maxSpeed) maxSpeed = speed;
    return true;
  }
}

/// Records the current ride. It keeps running while other screens are open.
class RideRecorder extends ChangeNotifier {
  RideRecorder._();
  static final instance = RideRecorder._();

  RideTrack? track;
  DateTime? startedAt;
  String? problem;
  int? _rideId;
  int _unsaved = 0;
  bool _starting = false;
  StreamSubscription<Position>? _positions;

  bool get recording => _rideId != null;

  /// Returns a message if recording could not start.
  Future<String?> start() async {
    if (recording || _starting) return null;
    _starting = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return 'Turn on location (GPS) and try again.';
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return 'Allow location for this app in the phone settings.';
      }
      final now = DateTime.now();
      _rideId = await DatabaseHelper.instance.insertRide({'started_at': now.toIso8601String(), 'ended_at': now.toIso8601String(), 'distance_m': 0.0, 'max_speed': 0.0, 'points': '[]'});
      startedAt = now;
      track = RideTrack();
      problem = null;
      _unsaved = 0;
      _positions = Geolocator.getPositionStream(locationSettings: _settings()).listen(
        _onPosition,
        onError: (Object e) {
          problem = 'GPS signal lost. Check that location is on.';
          notifyListeners();
        },
      );
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not start the ride: $e';
    } finally {
      _starting = false;
    }
  }

  // The notification keeps Android recording while the screen is off.
  LocationSettings _settings() => switch (defaultTargetPlatform) {
    TargetPlatform.android => AndroidSettings(
      accuracy: LocationAccuracy.high,
      intervalDuration: const Duration(seconds: 2),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'Recording your ride',
        notificationText: 'Open Expenses Tracker to stop.',
        enableWakeLock: true,
        setOngoing: true,
      ),
    ),
    TargetPlatform.iOS => AppleSettings(
      accuracy: LocationAccuracy.high,
      activityType: ActivityType.automotiveNavigation,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
      pauseLocationUpdatesAutomatically: false,
    ),
    _ => const LocationSettings(accuracy: LocationAccuracy.high),
  };

  void _onPosition(Position p) {
    final current = track;
    if (current == null) return;
    problem = null;
    if (current.add(lat: p.latitude, lng: p.longitude, accuracy: p.accuracy, speedMps: p.speed, time: p.timestamp)) {
      // Save as we go, so a ride survives the app being closed.
      if (++_unsaved >= 5) _save();
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final id = _rideId, current = track;
    if (id == null || current == null) return;
    _unsaved = 0;
    await DatabaseHelper.instance.updateRide(id, {
      'ended_at': DateTime.now().toIso8601String(),
      'distance_m': current.distance,
      'max_speed': current.maxSpeed,
      'points': jsonEncode(current.points),
    });
  }

  /// Ends the ride. Returns false if there was no movement worth keeping.
  Future<bool> stop() async {
    final id = _rideId;
    if (id == null) return false;
    await _positions?.cancel();
    _positions = null;
    final moved = track!.points.length > 1;
    if (moved) {
      await _save();
    } else {
      await DatabaseHelper.instance.deleteRide(id);
    }
    _rideId = null;
    track = null;
    startedAt = null;
    notifyListeners();
    return moved;
  }
}
