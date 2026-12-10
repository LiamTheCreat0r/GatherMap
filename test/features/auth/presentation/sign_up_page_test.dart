import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/auth/presentation/auth_gate.dart';
import 'package:gathermap/features/auth/presentation/email_sign_in_page.dart';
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

/// GoTrue and PostgREST for an address no account uses: the lookup finds
/// nothing, and [onSignUp] answers the sign-up itself.
Future<http.Response> Function(http.Request) _newAddress(
  Future<http.Response> Function(http.Request) onSignUp,
) {
  return (request) async {
    if (request.url.path == '/rest/v1/rpc/email_account_status') {
      return jsonResponse(const <String>[]);
    }
    expect(request.url.path, '/auth/v1/signup');
    return onSignUp(request);
  };
}

/// From the login screen to sign-up: « Continuer avec l'e-mail », then the
/// address.
Future<void> _openSignUp(WidgetTester tester) async {
  await tester.tap(find.text('Continuer avec l\'e-mail'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Adresse e-mail'),
    'camille@example.com',
  );
  await tester.tap(find.text('Continuer'));
  await tester.pumpAndSettle();
}

Future<void> _fillAndSubmit(WidgetTester tester) async {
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
  testWidgets('a new address opens sign-up as step 1 of 4', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      _newAddress((_) async => jsonResponse(sessionJson())),
    );
    final profiles = ProfileController();
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();
    await _openSignUp(tester);

    expect(find.byType(SignUpPage), findsOneWidget);
    expect(find.text('Étape 1 sur 4'), findsOneWidget);
    // The address is settled: shown, not asked again.
    expect(find.text('camille@example.com'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Adresse e-mail'), findsNothing);
    // Credentials only: the names are asked by onboarding.
    expect(find.widgetWithText(TextFormField, 'Prénom'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Nom'), findsNothing);
  });

  testWidgets('« Modifier » goes back to the address, still typed', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      _newAddress((_) async => jsonResponse(sessionJson())),
    );
    final profiles = ProfileController();
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();
    await _openSignUp(tester);

    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();

    expect(find.byType(SignUpPage), findsNothing);
    expect(find.byType(EmailSignInPage), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'camille@example.com'),
      findsOneWidget,
    );
  });

  testWidgets('a created account is signed in and carries on to step 2', (
    WidgetTester tester,
  ) async {
    late Map<String, dynamic> body;
    final auth = await authController(
      _newAddress((request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse(sessionJson());
      }),
    );
    // Stands in for `ProfileController.syncSession`, which the app's proxy
    // provider runs on the new session.
    final profiles = ProfileController()..setCurrent(_freshProfile());
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();
    await _openSignUp(tester);
    await _fillAndSubmit(tester);

    expect(auth.isSignedIn, isTrue);
    expect(body['email'], 'camille@example.com');
    expect(find.byType(SignUpPage), findsNothing);
    expect(find.byType(EmailSignInPage), findsNothing);
    expect(find.byType(LoginPage), findsNothing);
    expect(find.byType(OnboardingFlow), findsOneWidget);
    expect(find.text('Étape 2 sur 4'), findsOneWidget);
    expect(find.text('Faisons connaissance'), findsOneWidget);
    // No names in the metadata any more.
    expect((body['data'] as Map?) ?? const {}, isEmpty);
  });

  testWidgets('a taken address stays on sign-up with the reason', (
    WidgetTester tester,
  ) async {
    // The lookup said free, but someone took the address in between.
    final auth = await authController(
      _newAddress((_) async => jsonResponse(userJson(withIdentity: false))),
    );
    final profiles = ProfileController();
    addTearDown(profiles.dispose);

    await tester.pumpWidget(_app(auth: auth, profiles: profiles));
    await tester.pumpAndSettle();
    await _openSignUp(tester);
    await _fillAndSubmit(tester);

    expect(auth.isSignedIn, isFalse);
    expect(find.byType(SignUpPage), findsOneWidget);
    expect(
      find.text('Un compte existe déjà avec cette adresse e-mail.'),
      findsOneWidget,
    );
  });
}
