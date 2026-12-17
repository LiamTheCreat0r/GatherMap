import 'package:maplibre_gl/maplibre_gl.dart';

/// Readers for the GeoJSON features MapLibre hands back (rendered features,
/// cluster leaves). They come untyped from the platform channel, with numbers
/// as `int` or `double` depending on the platform, so every reader tolerates
/// a missing or malformed field and answers `null`.
///
/// Kept out of `map_widget.dart`, whose widget is named `Map` and shadows the
/// collection type there.

/// The properties of a GeoJSON [feature], if it has any.
Map<Object?, Object?>? featureProperties(Object? feature) {
  if (feature is! Map) return null;
  final properties = feature['properties'];
  return properties is Map ? properties.cast<Object?, Object?>() : null;
}

/// The `eventId` property of an event pin [feature].
String? featureEventId(Object? feature) =>
    featureProperties(feature)?['eventId']?.toString();

/// The `cluster_id` of a group [feature].
int? featureClusterId(Object? feature) =>
    _asInt(featureProperties(feature)?['cluster_id']);

/// The `point_count` (number of events) of a group [feature].
int? featurePointCount(Object? feature) =>
    _asInt(featureProperties(feature)?['point_count']);

/// The coordinates of a GeoJSON point [feature].
LatLng? featurePoint(Object? feature) {
  if (feature is! Map) return null;
  final geometry = feature['geometry'];
  if (geometry is! Map) return null;
  final coordinates = geometry['coordinates'];
  if (coordinates is! List || coordinates.length < 2) return null;
  final [longitude, latitude, ...] = coordinates;
  if (longitude is! num || latitude is! num) return null;
  return LatLng(latitude.toDouble(), longitude.toDouble());
}

int? _asInt(Object? value) => switch (value) {
  num() => value.toInt(),
  String() => num.tryParse(value)?.toInt(),
  _ => null,
};
