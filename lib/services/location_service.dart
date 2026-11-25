import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';

/// A GPS fix plus the human-readable address resolved for it.
class LocationFix {
  final double latitude;
  final double longitude;

  /// Estimated horizontal accuracy in metres (smaller is better).
  final double accuracyMeters;
  final String? address;

  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    this.address,
  });

  String get coordinatesText =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';

  String get mapsUrl => LocationService.googleMapsUrl(latitude, longitude);
}

class LocationException implements Exception {
  final String message;
  const LocationException(this.message);
  @override
  String toString() => message;
}

class LocationService {
  /// Readings at or below this accuracy are accepted immediately.
  static const double targetAccuracyMeters = 15;

  /// Official Google Maps URL that opens a pin at exact coordinates in the
  /// Google Maps app (or browser) on any device.
  static String googleMapsUrl(double latitude, double longitude) {
    final lat = latitude.toStringAsFixed(6);
    final lng = longitude.toStringAsFixed(6);
    return 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
  }

  /// Makes sure location services are on and permission is granted.
  /// Throws [LocationException] with a user-facing message otherwise.
  static Future<void> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(
          'Location services are turned off. Please enable GPS.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationException('Location permission was denied.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
          'Location permission is permanently denied. Enable it in Settings.');
    }
  }

  static LocationSettings _settings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.best);
  }

  /// Gets the most accurate fix available.
  ///
  /// The first GPS reading is often coarse (cell / Wi-Fi based), so this
  /// listens to the GPS stream for up to [maxWait] and keeps the reading with
  /// the smallest accuracy radius, stopping early once it is within
  /// [targetAccuracyMeters].
  static Future<Position> getAccuratePosition({
    Duration maxWait = const Duration(seconds: 12),
  }) async {
    await ensurePermission();

    Position? best;
    final completer = Completer<Position>();
    late StreamSubscription<Position> sub;
    Timer? timer;

    void finish() {
      if (completer.isCompleted) return;
      timer?.cancel();
      sub.cancel();
      if (best != null) {
        completer.complete(best);
      } else {
        completer.completeError(const LocationException(
            'Could not get a GPS fix. Move near a window or outdoors and retry.'));
      }
    }

    sub = Geolocator.getPositionStream(locationSettings: _settings()).listen(
      (pos) {
        if (best == null || pos.accuracy < best!.accuracy) best = pos;
        if (pos.accuracy <= targetAccuracyMeters) finish();
      },
      onError: (Object e) {
        debugPrint('Location stream error: $e');
        finish();
      },
    );
    timer = Timer(maxWait, finish);

    try {
      return await completer.future;
    } catch (_) {
      // Last resort: the last position the OS knows about.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return last;
      rethrow;
    }
  }

  /// Converts coordinates to a readable street address, or null if the
  /// device geocoder is unavailable (e.g. offline).
  static Future<String?> addressFor(double latitude, double longitude) async {
    try {
      final placemarks = await geo.Geocoding()
          .placemarkFromCoordinates(latitude, longitude)
          .timeout(const Duration(seconds: 8));
      if (placemarks.isEmpty) return null;
      final p = placemarks.first;
      final parts = <String?>[
        p.name,
        p.street,
        p.subLocality,
        p.locality,
        p.administrativeArea,
        p.postalCode,
        p.country,
      ]
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      // Remove consecutive duplicates such as name == street.
      final unique = <String>[];
      for (final part in parts) {
        if (!unique.contains(part)) unique.add(part);
      }
      return unique.isEmpty ? null : unique.join(', ');
    } catch (e) {
      debugPrint('Reverse geocoding failed: $e');
      return null;
    }
  }

  /// Accurate GPS fix with its address.
  static Future<LocationFix> getCurrentLocation({
    Duration maxWait = const Duration(seconds: 12),
  }) async {
    final pos = await getAccuratePosition(maxWait: maxWait);
    final address = await addressFor(pos.latitude, pos.longitude);
    return LocationFix(
      latitude: pos.latitude,
      longitude: pos.longitude,
      accuracyMeters: pos.accuracy,
      address: address,
    );
  }
}
