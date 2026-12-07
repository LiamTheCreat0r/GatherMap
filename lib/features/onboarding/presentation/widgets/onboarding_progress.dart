import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';

/// Number of steps between "create an account" and the app: the account itself
/// (`SignUpPage`), then the three profile steps of `OnboardingFlow`.
const int onboardingStepCount = 4;

/// Step counter and progress bar shared by sign-up and onboarding, so the two
/// screens read as one flow.
///
/// The bar animates from the previous step on its first build too: when
/// sign-up hands over to onboarding, the new screen's bar moves on from where
/// the old one stopped instead of appearing already filled.
class OnboardingProgress extends StatelessWidget {
  const OnboardingProgress({
    super.key,
    required this.step,
    this.total = onboardingStepCount,
  }) : assert(step >= 1 && step <= total, 'step is 1-based, up to total');

  /// Current step, starting at 1.
  final int step;

  /// Number of steps in the whole flow.
  final int total;

  static const Duration _duration = Duration(milliseconds: 350);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Étape $step sur $total',
            style: context.textStyles.labelStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: (step - 1) / total, end: step / total),
            duration: _duration,
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 6,
                color: colors.accentColor,
                backgroundColor: colors.discreetBackgroundColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
