import 'package:material_ui/material_ui.dart';

import '../theme/app_themes.dart';
import 'app_logo.dart';
import 'loading_dots.dart';

/// Blank branded screen shown while the session is restored and the signed-in
/// user's profile is fetched.
///
/// It exists so the first frame after launch is never a login form for a user
/// who is in fact signed in, nor the tab bar of a user who is not.
///
/// It continues the native launch screen (`flutter_native_splash.yaml`): same
/// background, and the logo at the same size and dead centre, so the hand-off
/// from the OS splash does not jump. The wordmark and dots hang below it.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  /// Matches the 160 dp image of the native launch screen.
  static const double logoSize = 160;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.mainBackgroundColor,
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            const Center(child: AppLogo(size: logoSize)),
            Positioned(
              left: 0,
              right: 0,
              top: constraints.maxHeight / 2 + logoSize / 2 + 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'GatherMap',
                    style: context.textStyles.pageTitleStyle.copyWith(
                      color: context.colors.accentColor,
                    ),
                  ),
                  const SizedBox(height: 28),
                  LoadingDots(color: context.colors.accentColor),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
