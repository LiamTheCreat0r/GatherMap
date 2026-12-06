import 'package:material_ui/material_ui.dart';

/// The Gathermap mascot: the orange pin with eyes standing in its ring.
///
/// Drawn from a transparent, square image (`assets/branding/`), so it sits on
/// any background. Pass [color] to recolour the whole mascot, e.g. white on the
/// orange `PageHeader`; the eye holes stay transparent either way.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96, this.color, this.semanticLabel});

  /// Path of the transparent mascot image.
  static const String mascotAsset = 'assets/branding/gathermap_mascot.png';

  /// Width and height of the (square) logo.
  final double size;

  /// Solid colour to paint the mascot in; `null` keeps the brand orange.
  final Color? color;

  /// Read by screen readers; `null` hides the logo from them, which suits it
  /// sitting next to the "Gathermap" wordmark or a page title.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      mascotAsset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      // srcIn keeps the image's alpha and swaps its colour for [color].
      color: color,
      colorBlendMode: color == null ? null : BlendMode.srcIn,
      semanticLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
      filterQuality: FilterQuality.medium,
    );
  }
}
