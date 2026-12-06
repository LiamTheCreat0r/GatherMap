import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';

import '../../events/domain/event.dart';

/// Asks the Map tab to open [event] as if its pin had been tapped, and to
/// move the camera onto it.
///
/// Compared by identity, never by value: every tap builds a new request, so
/// tapping the same event twice focuses it twice.
class MapFocusRequest {
  MapFocusRequest(this.event);

  final Event event;
}

/// Zoom the camera uses when it focuses an event — street level, matching the
/// "locate me" button.
const double focusZoom = 15;

/// Logical size of the whole world at zoom 0. MapLibre uses 512-pixel tiles,
/// so the world is `512 * 2^zoom` logical pixels wide at any zoom.
const double _worldSizeAtZoom0 = 512;

/// Camera centre that draws [point] [offsetY] logical pixels above the middle
/// of the map at [zoom].
///
/// The detail sheet covers the bottom of the map, so centring the camera on
/// the pin itself would hide it behind the sheet. Shifting the centre south by
/// half the covered height puts the pin in the middle of the part still
/// visible. Done in Web Mercator space, where a screen pixel is a fixed
/// distance at a given zoom.
LatLng focusCameraTarget(
  LatLng point, {
  required double zoom,
  required double offsetY,
}) {
  if (offsetY == 0) return point;
  final worldSize = _worldSizeAtZoom0 * math.pow(2, zoom);
  // Mercator y grows southward, like screen y.
  final y = _mercatorY(point.latitude) + offsetY / worldSize;
  return LatLng(_latitudeAt(y), point.longitude);
}

/// Normalised Web Mercator y (0 at the north edge, 1 at the south edge).
double _mercatorY(double latitude) {
  final sinLat = math.sin(latitude * math.pi / 180);
  return 0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi);
}

/// Inverse of [_mercatorY].
double _latitudeAt(double y) {
  final n = math.pi - 2 * math.pi * y;
  return 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
}
