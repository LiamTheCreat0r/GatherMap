import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gathermap/features/map/presentation/widgets/cluster_bubble.dart';

void main() {
  group('ClusterTier.of', () {
    test('2–9 events are small, 10–49 medium, 50 and more large', () {
      expect(ClusterTier.of(2), ClusterTier.small);
      expect(ClusterTier.of(9), ClusterTier.small);
      expect(ClusterTier.of(10), ClusterTier.medium);
      expect(ClusterTier.of(49), ClusterTier.medium);
      expect(ClusterTier.of(50), ClusterTier.large);
      expect(ClusterTier.of(500), ClusterTier.large);
    });

    test('a busier tier is a bigger disc', () {
      expect(ClusterTier.small.diameter, lessThan(ClusterTier.medium.diameter));
      expect(ClusterTier.medium.diameter, lessThan(ClusterTier.large.diameter));
    });
  });

  group('clusterLabel', () {
    test('spells the count out up to 99', () {
      expect(clusterLabel(2), '2');
      expect(clusterLabel(99), '99');
    });

    test('caps bigger groups at « 99+ »', () {
      expect(clusterLabel(100), '99+');
      expect(clusterLabel(1234), '99+');
    });
  });

  test('the bubble is square, so its centre is the bitmap centre', () {
    for (final count in [2, 10, 50]) {
      final size = measureClusterBubble(count);
      expect(size.width, size.height);
      expect(size.width, greaterThan(ClusterTier.of(count).diameter));
    }
  });

  testWidgets('renders a PNG at the device pixel ratio', (tester) async {
    final bytes = (await tester.runAsync(
      () => renderClusterBubblePng(
        count: 12,
        accent: const Color(0xFFFF8000),
        labelStyle: const TextStyle(fontSize: 12),
        devicePixelRatio: 2,
      ),
    ))!;
    final codec = (await tester.runAsync(
      () => ui.instantiateImageCodec(bytes),
    ))!;
    final frame = (await tester.runAsync(codec.getNextFrame))!;
    final logical = measureClusterBubble(12);
    expect(frame.image.width, (logical.width * 2).ceil());
    expect(frame.image.height, (logical.height * 2).ceil());
    frame.image.dispose();
    codec.dispose();
  });
}
