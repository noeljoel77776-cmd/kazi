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
Future<Coords?> deviceLocation({Duration timeout = const Duration(seconds: 8)}) async {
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
        DateTime.now().difference(last.timestamp) < const Duration(minutes: 5)) {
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
