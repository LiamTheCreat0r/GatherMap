import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/auth/presentation/auth_gate.dart';
import 'package:gathermap/features/auth/presentation/login_page.dart';
import 'package:gathermap/features/auth/presentation/sign_up_page.dart';
import 'package:gathermap/features/onboarding/presentation/onboarding_flow.dart';
import 'package:gathermap/features/profile/presentation/profile_controller.dart';
import 'package:gathermap/models/profile.dart';

import '../../../support/auth_harness.dart';

/// The row the `on_auth_user_created` trigger leaves for an email sign-up: no
/// names, no username, onboarding still owed.
Profile _freshProfile() => Profile(
  id: 'user-1',
  username: null,
  name: '',
  surname: '',
  birthdate: null,
  city: null,
  profilePicture: null,
  privateAccount: false,
  onboardingCompleted: false,
  createdAt: DateTime(2026, 1, 1),
);

Widget _app({
  required AuthController auth,
  required ProfileController profiles,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<ProfileController>.value(value: profiles),
    ],
    child: MaterialApp(
      theme: AppThemes.lightTheme,
      home: const AuthGate(child: Text('app-ready')),
    ),
  );
}

Future<void> _fillAndSubmit(WidgetTester tester) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Adresse e-mail'),
    'camille@example.com',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Mot de passe'),
    'secret123',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Confirmer le mot de passe'),
    'secret123',
  );
  await tester.tap(find.text('Créer mon compte'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the login screen opens sign-up as step 1 of 4', (
    WidgetTester tester,
  ) async {
    final auth = AuthController()..setSessionForTest(null);
    final profiles = ProfileController();
    addTearDown(auth.dispose);
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();

    // A full-width button, not a link tucked under the OAuth providers.
    final button = find.widgetWithText(OutlinedButton, 'Créer un compte');
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byType(SignUpPage), findsOneWidget);
    expect(find.text('Étape 1 sur 4'), findsOneWidget);
    // Credentials only: the names are asked by onboarding.
    expect(find.widgetWithText(TextFormField, 'Prénom'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Nom'), findsNothing);
  });

  testWidgets('a created account is signed in and carries on to step 2', (
    WidgetTester tester,
  ) async {
    late Map<String, dynamic> body;
    final auth = await authController((request) async {
      expect(request.url.path, '/auth/v1/signup');
      body = jsonDecode(request.body) as Map<String, dynamic>;
      return jsonResponse(sessionJson());
    });
    // Stands in for `ProfileController.syncSession`, which the app's proxy
    // provider runs on the new session.
    final profiles = ProfileController()..setCurrent(_freshProfile());
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(OutlinedButton, 'Créer un compte'));
    await tester.pumpAndSettle();
    await _fillAndSubmit(tester);

    expect(auth.isSignedIn, isTrue);
    expect(find.byType(SignUpPage), findsNothing);
    expect(find.byType(LoginPage), findsNothing);
    expect(find.byType(OnboardingFlow), findsOneWidget);
    expect(find.text('Étape 2 sur 4'), findsOneWidget);
    expect(find.text('Faisons connaissance'), findsOneWidget);
    // No names in the metadata any more.
    expect((body['data'] as Map?) ?? const {}, isEmpty);
  });

  testWidgets('a stale sign-in failure does not follow the user to sign-up', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      (request) async => authErrorResponse(
        400,
        'invalid_credentials',
        'Invalid login credentials',
      ),
    );
    final profiles = ProfileController();
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Adresse e-mail'),
      'camille@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe'),
      'wrong-password',
    );
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    const message = 'Adresse e-mail ou mot de passe incorrect.';
    expect(find.text(message), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Créer un compte'));
    await tester.pumpAndSettle();

    expect(find.byType(SignUpPage), findsOneWidget);
    expect(find.text(message), findsNothing);
  });

  testWidgets('a taken address stays on sign-up with the reason', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      (request) async => jsonResponse(userJson(withIdentity: false)),
    );
    final profiles = ProfileController();
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Créer un compte'));
    await tester.pumpAndSettle();
    await _fillAndSubmit(tester);

    expect(auth.isSignedIn, isFalse);
    expect(find.byType(SignUpPage), findsOneWidget);
    expect(
      find.text('Un compte existe déjà avec cette adresse e-mail.'),
      findsOneWidget,
    );
  });
}
