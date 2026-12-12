import 'package:geolocator/geolocator.dart';

/// Central Dar es Salaam — the anchor when nothing better is available.
const darCentre = (lat: -6.7719, lng: 39.2652);

typedef Coords = ({double lat, double lng});

enum LocationSource { device, savedAddress, fallback }

class ResolvedLocation {
  const ResolvedLocation(this.coords, this.source);
  final Coords coords;
  final LocationSource source;

  bool get isDevice => source == LocationSource.device;
}

/// Reads the device position, asking for permission the first time.
///
/// The whole product is "who is near me right now", so the phone's own position
/// is the default; a saved address is the fallback, not the other way round.
/// Returns null when permission is refused or the fix times out, so the caller
/// can fall back without treating it as an error.
Future<Coords?> deviceLocation({
  Duration timeout = const Duration(seconds: 8),
}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }

    // A cached fix is good enough to rank workers and avoids a cold GPS wait.
    final last = await Geolocator.getLastKnownPosition();
    if (last != null &&
        DateTime.now().difference(last.timestamp) <
            const Duration(minutes: 5)) {
      return (lat: last.latitude, lng: last.longitude);
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: timeout,
      ),
    );
    return (lat: position.latitude, lng: position.longitude);
  } catch (_) {
    // Denied, disabled, or no fix — the caller falls back.
    return null;
  }
}

/// Why the phone could not say where it is.
enum FixProblem { servicesOff, denied, deniedForever, noFix }

/// A fresh, accurate fix with the reason it failed when it does.
///
/// Registration needs the evidence, not a guess: no cached position, no
/// fallback, and the accuracy goes to the reviewer with it.
Future<({Coords? coords, double? accuracy, FixProblem? problem})> preciseFix({
  Duration timeout = const Duration(seconds: 15),
}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return (coords: null, accuracy: null, problem: FixProblem.servicesOff);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      return (coords: null, accuracy: null, problem: FixProblem.deniedForever);
    }
    if (permission == LocationPermission.denied) {
      return (coords: null, accuracy: null, problem: FixProblem.denied);
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeout,
      ),
    );
    return (
      coords: (lat: p.latitude, lng: p.longitude),
      accuracy: p.accuracy,
      problem: null,
    );
  } catch (_) {
    return (coords: null, accuracy: null, problem: FixProblem.noFix);
  }
}
