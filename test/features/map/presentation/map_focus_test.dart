import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'package:gathermap/features/map/presentation/map_focus.dart';

void main() {
  group('focusCameraTarget', () {
    test('no offset keeps the camera on the point', () {
      const point = LatLng(43.6045, 1.4442);

      final target = focusCameraTarget(point, zoom: 15, offsetY: 0);

      expect(target.latitude, point.latitude);
      expect(target.longitude, point.longitude);
    });

    test('moves the centre south, never sideways', () {
      const point = LatLng(43.6045, 1.4442);

      final target = focusCameraTarget(point, zoom: 15, offsetY: 120);

      expect(target.latitude, lessThan(point.latitude));
      expect(target.longitude, point.longitude);
    });

    test('shifts by the offset in 512-pixel-tile world pixels', () {
      // At the equator Mercator is linear in latitude, so the world's full
      // height (512 * 2^zoom px) spans 360 degrees of it.
      const zoom = 10.0;
      const offset = 100.0;
      final worldSize = 512 * 1024;

      final target = focusCameraTarget(
        const LatLng(0, 0),
        zoom: zoom,
        offsetY: offset,
      );

      expect(target.latitude, closeTo(-offset / worldSize * 360, 1e-6));
    });

    test('a pixel spans less latitude further from the equator', () {
      final atEquator = focusCameraTarget(
        const LatLng(0, 0),
        zoom: 15,
        offsetY: 100,
      );
      final atSixty = focusCameraTarget(
        const LatLng(60, 0),
        zoom: 15,
        offsetY: 100,
      );

      // A Mercator pixel covers cos(latitude) as many degrees: half at 60°.
      expect(60 - atSixty.latitude, closeTo(-atEquator.latitude * 0.5, 1e-6));
    });

    test('a higher zoom shifts by fewer degrees', () {
      const point = LatLng(43.6, 1.44);

      final near = focusCameraTarget(point, zoom: 16, offsetY: 100);
      final far = focusCameraTarget(point, zoom: 15, offsetY: 100);

      expect(
        point.latitude - near.latitude,
        closeTo((point.latitude - far.latitude) / 2, 1e-6),
      );
    });
  });
}
