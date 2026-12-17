import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'package:gathermap/features/map/presentation/geojson_features.dart';

void main() {
  final cluster = {
    'type': 'Feature',
    'properties': {
      'cluster': true,
      // Numbers cross the channel as doubles on some platforms.
      'cluster_id': 12.0,
      'point_count': 3,
    },
    'geometry': {
      'type': 'Point',
      'coordinates': [1.44, 43.6],
    },
  };

  test('reads a group, whatever type its numbers come as', () {
    expect(featureClusterId(cluster), 12);
    expect(featurePointCount(cluster), 3);
    expect(featurePoint(cluster), const LatLng(43.6, 1.44));
    expect(featureEventId(cluster), isNull);
  });

  test('reads a pin\'s event id', () {
    expect(
      featureEventId({
        'properties': {'eventId': 'e-1'},
      }),
      'e-1',
    );
  });

  test('answers null for anything malformed', () {
    for (final feature in <Object?>[
      null,
      'feature',
      <String, Object>{},
      {'properties': 'none', 'geometry': 3},
      {
        'properties': {'cluster_id': 'abc'},
        'geometry': {
          'coordinates': [1.0],
        },
      },
      {
        'geometry': {
          'coordinates': ['1', '2'],
        },
      },
    ]) {
      expect(featureClusterId(feature), isNull, reason: '$feature');
      expect(featurePointCount(feature), isNull, reason: '$feature');
      expect(featureEventId(feature), isNull, reason: '$feature');
      expect(featurePoint(feature), isNull, reason: '$feature');
    }
  });
}
