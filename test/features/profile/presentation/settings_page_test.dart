import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/profile/presentation/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../support/auth_harness.dart';

/// [SettingsPage] pushed over a stand-in for the app.
Future<void> _pumpSettings(WidgetTester tester, AuthController auth) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<AuthController>.value(
      value: auth,
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      SettingsPage(loadVersion: () async => '1.0.0 (1)'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('holds the options that left the account page', (tester) async {
    final auth = await authController((_) async => jsonResponse({}));
    await _pumpSettings(tester, auth);

    for (final label in [
      'Paramètres',
      'Notifications',
      'Confidentialité',
      'Aide',
      'Se déconnecter',
      'Version 1.0.0 (1)',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('an option not built yet says so', (tester) async {
    final auth = await authController((_) async => jsonResponse({}));
    await _pumpSettings(tester, auth);

    await tester.tap(find.text('Notifications'));
    await tester.pump();

    expect(find.text('Bientôt disponible'), findsOneWidget);
  });

  testWidgets('signing out leaves the settings for the app underneath', (
    tester,
  ) async {
    final auth = await authController(
      (request) async => request.url.path.endsWith('/token')
          ? jsonResponse(sessionJson())
          : jsonResponse({}, 204),
    );
    // The session lands through the auth stream, which needs real async.
    await tester.runAsync(() async {
      await auth.signIn(email: 'camille@example.com', password: 'secret-123');
      await pumpEventQueue();
    });
    expect(auth.isSignedIn, isTrue);
    await _pumpSettings(tester, auth);

    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();

    expect(auth.isSignedIn, isFalse);
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
