import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Largest count a group bubble spells out; bigger groups read « 99+ ».
const int clusterMaxShownCount = 99;

/// Size tier of a group bubble: busier groups get a bigger disc.
enum ClusterTier {
  /// 2–9 events.
  small(diameter: 36, fontSize: 14),

  /// 10–49 events.
  medium(diameter: 44, fontSize: 15),

  /// 50 events and more.
  large(diameter: 52, fontSize: 16);

  const ClusterTier({required this.diameter, required this.fontSize});

  /// Disc diameter in logical pixels, ring included.
  final double diameter;

  /// Count label size in logical pixels.
  final double fontSize;

  /// Tier of a group of [count] events.
  static ClusterTier of(int count) {
    if (count >= 50) return ClusterTier.large;
    if (count >= 10) return ClusterTier.medium;
    return ClusterTier.small;
  }
}

/// Text inside a group bubble: the count, capped at « 99+ ».
String clusterLabel(int count) =>
    count > clusterMaxShownCount ? '$clusterMaxShownCount+' : '$count';

// Ring width and the transparent margin that keeps the shadow unclipped. The
// margin is the same on every side so the disc's centre is the bitmap's
// centre — the point MapLibre puts on the group with `iconAnchor: 'center'`.
const double _ring = 2.5;
const double _bleed = 4;

/// Logical size of the rendered bubble for [count], shadow margin included.
Size measureClusterBubble(int count) {
  final side = ClusterTier.of(count).diameter + _bleed * 2;
  return Size(side, side);
}

/// Paints a group bubble with its top-left at the canvas origin: an [accent]
/// disc ringed in white, with the count in white.
///
/// ```text
///    ╭─────╮
///   │  12   │  accent disc, white ring, white count
///    ╰─────╯
/// ```
void paintClusterBubble(
  Canvas canvas, {
  required int count,
  required Color accent,
  required TextStyle labelStyle,
}) {
  final tier = ClusterTier.of(count);
  final radius = tier.diameter / 2;
  final center = Offset(_bleed + radius, _bleed + radius);

  canvas.drawCircle(
    center + const Offset(0, 1),
    radius,
    Paint()
      ..color = Colors.black26
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
  );
  canvas.drawCircle(center, radius, Paint()..color = accent);
  canvas.drawCircle(
    center,
    radius - _ring / 2,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = _ring,
  );

  final label = TextPainter(
    text: TextSpan(
      text: clusterLabel(count),
      style: labelStyle.copyWith(
        color: Colors.white,
        fontSize: tier.fontSize,
        fontWeight: FontWeight.w800,
        height: 1,
      ),
    ),
    maxLines: 1,
    textAlign: TextAlign.center,
    // No ambient Directionality on the bitmap path.
    textDirection: TextDirection.ltr,
  )..layout();
  label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
  label.dispose();
}

/// Renders the bubble for [count] to a PNG sized for [devicePixelRatio], for
/// the same reason as `renderEventPinPng`: MapLibre registers images at the
/// device pixel ratio.
Future<Uint8List> renderClusterBubblePng({
  required int count,
  required Color accent,
  required TextStyle labelStyle,
  required double devicePixelRatio,
}) async {
  final logical = measureClusterBubble(count);
  final width = (logical.width * devicePixelRatio).ceil();
  final height = (logical.height * devicePixelRatio).ceil();

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(devicePixelRatio);
  paintClusterBubble(
    canvas,
    count: count,
    accent: accent,
    labelStyle: labelStyle,
  );

  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return byteData!.buffer.asUint8List();
}
