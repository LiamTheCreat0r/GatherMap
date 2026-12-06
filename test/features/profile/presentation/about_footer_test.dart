import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/widgets/app_logo.dart';
import 'package:gathermap/features/profile/presentation/widgets/about_footer.dart';

Future<void> _pump(WidgetTester tester, VersionLoader loadVersion) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppThemes.lightTheme,
      home: Scaffold(body: AboutFooter(loadVersion: loadVersion)),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('shows the logo, the app name and its version', (tester) async {
    await _pump(tester, () async => '1.0.0 (1)');

    expect(find.byType(AppLogo), findsOneWidget);
    expect(find.text('Gathermap'), findsOneWidget);
    expect(find.text('Version 1.0.0 (1)'), findsOneWidget);
  });

  testWidgets('leaves the version out when it cannot be read', (tester) async {
    await _pump(tester, () async => throw StateError('no platform channel'));

    expect(find.byType(AppLogo), findsOneWidget);
    expect(find.textContaining('Version'), findsNothing);
  });
}
