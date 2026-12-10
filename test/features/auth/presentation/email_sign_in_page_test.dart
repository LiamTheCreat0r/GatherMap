import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/auth/presentation/email_sign_in_page.dart';
import 'package:gathermap/features/auth/presentation/forgot_password_page.dart';
import 'package:gathermap/features/auth/presentation/sign_up_page.dart';

import '../../../support/auth_harness.dart';

Widget _app(AuthController auth) =>
    ChangeNotifierProvider<AuthController>.value(
      value: auth,
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        home: const EmailSignInPage(),
      ),
    );

/// Answers the lookup with [providers]; anything else goes to [otherwise].
Future<http.Response> Function(http.Request) _account(
  List<String> providers, {
  Future<http.Response> Function(http.Request)? otherwise,
}) {
  return (request) async {
    if (request.url.path == '/rest/v1/rpc/email_account_status') {
      return jsonResponse(providers);
    }
    if (otherwise == null) fail('unexpected request to ${request.url}');
    return otherwise(request);
  };
}

Future<void> _submitEmail(WidgetTester tester, [String? email]) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Adresse e-mail'),
    email ?? 'camille@example.com',
  );
  await tester.tap(find.text('Continuer'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts on the address alone', (WidgetTester tester) async {
    final auth = await authController(_account(const []));

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(TextFormField, 'Adresse e-mail'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextFormField, 'Mot de passe'), findsNothing);
    expect(find.text('Continuer'), findsOneWidget);
  });

  testWidgets('an invalid address is refused before any request', (
    WidgetTester tester,
  ) async {
    var requests = 0;
    final auth = await authController((_) async {
      requests++;
      return jsonResponse(const <String>[]);
    });

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester, 'not-an-email');

    expect(requests, 0);
    expect(find.byType(SignUpPage), findsNothing);
  });

  testWidgets('a new address opens sign-up with it', (
    WidgetTester tester,
  ) async {
    final auth = await authController(_account(const []));

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester, '  camille@example.com ');

    expect(find.byType(SignUpPage), findsOneWidget);
    expect(
      tester.widget<SignUpPage>(find.byType(SignUpPage)).email,
      'camille@example.com',
    );
  });

  testWidgets('an account with a password asks for it and signs in', (
    WidgetTester tester,
  ) async {
    late Map<String, dynamic> body;
    final auth = await authController(
      _account(
        const ['email'],
        otherwise: (request) async {
          expect(request.url.path, '/auth/v1/token');
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return jsonResponse(sessionJson());
        },
      ),
    );

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);

    expect(find.byType(SignUpPage), findsNothing);
    expect(find.text('Bon retour !'), findsOneWidget);
    expect(find.text('camille@example.com'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Adresse e-mail'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe'),
      'secret123',
    );
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();

    expect(body['email'], 'camille@example.com');
    expect(body['password'], 'secret123');
    expect(auth.isSignedIn, isTrue);
  });

  testWidgets('a wrong password is reported in French', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      _account(
        const ['email'],
        otherwise: (_) async => authErrorResponse(
          400,
          'invalid_credentials',
          'Invalid login credentials',
        ),
      ),
    );

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe'),
      'wrong-password',
    );
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();

    expect(
      find.text('Adresse e-mail ou mot de passe incorrect.'),
      findsOneWidget,
    );
    expect(auth.isSignedIn, isFalse);
  });

  testWidgets('« Modifier » goes back to the address without the error', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      _account(
        const ['email'],
        otherwise: (_) async => authErrorResponse(
          400,
          'invalid_credentials',
          'Invalid login credentials',
        ),
      ),
    );

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe'),
      'wrong-password',
    );
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'Mot de passe'), findsNothing);
    expect(
      find.widgetWithText(TextFormField, 'camille@example.com'),
      findsOneWidget,
    );
    expect(
      find.text('Adresse e-mail ou mot de passe incorrect.'),
      findsNothing,
    );
  });

  testWidgets('« Mot de passe oublié ? » carries the address over', (
    WidgetTester tester,
  ) async {
    final auth = await authController(_account(const ['email']));

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);
    await tester.tap(find.text('Mot de passe oublié ?'));
    await tester.pumpAndSettle();

    expect(find.byType(ForgotPasswordPage), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'camille@example.com'),
      findsOneWidget,
    );
  });

  testWidgets('a Google-only account is pointed to Google', (
    WidgetTester tester,
  ) async {
    final auth = await authController(_account(const ['google']));

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);

    expect(find.textContaining('liée à un compte Google'), findsOneWidget);
    expect(find.text('Continuer avec Google'), findsOneWidget);
    expect(find.text('Continuer avec Apple'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Mot de passe'), findsNothing);
    expect(find.text('Se connecter'), findsNothing);
  });

  testWidgets('an Apple-only account is pointed to Apple', (
    WidgetTester tester,
  ) async {
    final auth = await authController(_account(const ['apple']));

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);

    expect(find.textContaining('liée à un compte Apple'), findsOneWidget);
    expect(find.text('Continuer avec Apple'), findsOneWidget);
    expect(find.text('Continuer avec Google'), findsNothing);
  });

  testWidgets('a failed lookup stays on the address with the reason', (
    WidgetTester tester,
  ) async {
    final auth = await authController(
      (_) async => jsonResponse({
        'code': 'PGRST202',
        'message':
            'Could not find the function '
            'public.email_account_status(target_email) in the schema cache',
        'details': null,
        'hint': null,
      }, 404),
    );

    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await _submitEmail(tester);

    expect(find.byType(SignUpPage), findsNothing);
    expect(
      find.widgetWithText(TextFormField, 'Adresse e-mail'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Impossible de vérifier cette adresse'),
      findsOneWidget,
    );
  });
}
