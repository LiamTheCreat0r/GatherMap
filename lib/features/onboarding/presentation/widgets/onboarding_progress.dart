import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';

/// Number of steps between "create an account" and the app: the account itself
/// (`SignUpPage`), then the three profile steps of `OnboardingFlow`.
const int onboardingStepCount = 4;

/// Step counter and dotted progress track shared by sign-up and onboarding, so
/// the two screens read as one flow.
///
/// One dot per step, spread from edge to edge and joined by a line that fills
/// up to the current step; each dot lights up as the line reaches it, and the
/// current one wears a halo. The fill animates from the previous step on its
/// first build too: when sign-up hands over to onboarding, the new screen's
/// track moves on from where the old one stopped instead of appearing already
/// filled.
class OnboardingProgress extends StatelessWidget {
  const OnboardingProgress({
    super.key,
    required this.step,
    this.total = onboardingStepCount,
  }) : assert(total >= 2, 'a track needs at least two dots'),
       assert(step >= 1 && step <= total, 'step is 1-based, up to total');

  /// Current step, starting at 1.
  final int step;

  /// Number of steps in the whole flow.
  final int total;

  static const Duration _duration = Duration(milliseconds: 350);
  static const double _dotSize = 12;
  static const double _haloSize = 22;
  static const double _lineHeight = 4;

  /// Key of the dot for [step] (1-based), for tests.
  static Key dotKey(int step) => ValueKey('onboarding-progress-dot-$step');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final segments = total - 1;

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
          SizedBox(
            height: _haloSize,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Dot centres run from one half-halo in from each edge, so the
                // first and last halos stay inside the padding.
                final start = _haloSize / 2;
                final span = constraints.maxWidth - _haloSize;
                double centreOf(int index) => start + span * index / segments;

                return TweenAnimationBuilder<double>(
                  tween: Tween(
                    begin: (step - 2).clamp(0, segments) / segments,
                    end: (step - 1) / segments,
                  ),
                  duration: _duration,
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) {
                    return Stack(
                      children: [
                        // Track.
                        Positioned(
                          left: start,
                          width: span,
                          top: (_haloSize - _lineHeight) / 2,
                          height: _lineHeight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.discreetBackgroundColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        // Fill, up to the current dot.
                        Positioned(
                          left: start,
                          width: span * value,
                          top: (_haloSize - _lineHeight) / 2,
                          height: _lineHeight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.accentColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        for (var index = 0; index < total; index++)
                          Positioned(
                            left: centreOf(index) - _haloSize / 2,
                            top: 0,
                            width: _haloSize,
                            height: _haloSize,
                            child: _Dot(
                              key: dotKey(index + 1),
                              // Lit once the fill has reached its centre.
                              reached: value * segments >= index - 0.001,
                              current: index == step - 1,
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({super.key, required this.reached, required this.current});

  final bool reached;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const size = OnboardingProgress._dotSize;
    const halo = OnboardingProgress._haloSize;

    return Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: current && reached ? halo : size,
        height: current && reached ? halo : size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: current && reached
              ? colors.accentColor.withValues(alpha: 0.2)
              : Colors.transparent,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: reached ? colors.accentColor : colors.mainBackgroundColor,
            border: Border.all(
              color: reached ? colors.accentColor : colors.borderColor,
              width: 2,
            ),
          ),
        ),
      ),
    );
  }
}
