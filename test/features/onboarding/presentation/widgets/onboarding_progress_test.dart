import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/theme/custom_colors.dart';
import 'package:gathermap/features/onboarding/presentation/widgets/onboarding_progress.dart';

Widget _host(int step) => MaterialApp(
  theme: AppThemes.lightTheme,
  home: Scaffold(body: OnboardingProgress(step: step)),
);

/// Fill colour of the dot for [step]: the inner circle of its `_Dot`.
Color? _dotFill(WidgetTester tester, int step) {
  final containers = tester.widgetList<AnimatedContainer>(
    find.descendant(
      of: find.byKey(OnboardingProgress.dotKey(step)),
      matching: find.byType(AnimatedContainer),
    ),
  );
  return (containers.last.decoration as BoxDecoration?)?.color;
}

void main() {
  testWidgets('one dot per step, lit up to the current one', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(3));
    await tester.pumpAndSettle();

    final accent = AppThemes.lightTheme.extension<CustomColors>()!.accentColor;

    expect(find.text('Étape 3 sur 4'), findsOneWidget);
    for (var step = 1; step <= onboardingStepCount; step++) {
      expect(find.byKey(OnboardingProgress.dotKey(step)), findsOneWidget);
    }
    expect(_dotFill(tester, 1), accent);
    expect(_dotFill(tester, 2), accent);
    expect(_dotFill(tester, 3), accent);
    expect(_dotFill(tester, 4), isNot(accent));
  });

  testWidgets('the next dot lights up only once the line reaches it', (
    WidgetTester tester,
  ) async {
    final accent = AppThemes.lightTheme.extension<CustomColors>()!.accentColor;

    // First build of step 2: the line starts from step 1.
    await tester.pumpWidget(_host(2));
    expect(_dotFill(tester, 2), isNot(accent));

    await tester.pumpAndSettle();
    expect(_dotFill(tester, 2), accent);
  });
}
