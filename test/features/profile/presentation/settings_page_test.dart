import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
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

  group('deleting the account', () {
    /// Signed in, with the deletion answered by [rpc]; records the requests.
    Future<(AuthController, List<String>)> signedIn(
      WidgetTester tester, {
      required http.Response Function() rpc,
    }) async {
      final paths = <String>[];
      final auth = await authController((request) async {
        paths.add(request.url.path);
        return switch (request.url.path) {
          '/auth/v1/token' => jsonResponse(sessionJson()),
          '/rest/v1/rpc/delete_own_account' => rpc(),
          _ => authErrorResponse(404, 'user_not_found', 'User not found'),
        };
      });
      await tester.runAsync(() async {
        await auth.signIn(email: 'camille@example.com', password: 'secret-123');
        await pumpEventQueue();
      });
      expect(auth.isSignedIn, isTrue);
      paths.clear();
      return (auth, paths);
    }

    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('settings-delete-account')));
      await tester.pumpAndSettle();
    }

    TextButton confirmButton(WidgetTester tester) => tester.widget<TextButton>(
      find.byKey(const ValueKey('delete-account-confirm')),
    );

    testWidgets('needs the word typed before anything is deleted', (
      tester,
    ) async {
      final (auth, paths) = await signedIn(
        tester,
        rpc: () => http.Response('', 204),
      );
      await _pumpSettings(tester, auth);
      await openDialog(tester);

      expect(find.byType(DeleteAccountDialog), findsOneWidget);
      expect(confirmButton(tester).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('delete-account-confirmation')),
        'supprim',
      );
      await tester.pump();
      expect(confirmButton(tester).onPressed, isNull);

      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();

      expect(find.byType(DeleteAccountDialog), findsNothing);
      expect(paths, isEmpty);
      expect(auth.isSignedIn, isTrue);
    });

    testWidgets('a confirmed deletion signs out and leaves the settings', (
      tester,
    ) async {
      final (auth, paths) = await signedIn(
        tester,
        rpc: () => http.Response('', 204),
      );
      await _pumpSettings(tester, auth);
      await openDialog(tester);

      await tester.enterText(
        find.byKey(const ValueKey('delete-account-confirmation')),
        ' supprimer ',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm')));
      await tester.pumpAndSettle();

      expect(paths.first, '/rest/v1/rpc/delete_own_account');
      expect(auth.isSignedIn, isFalse);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(find.text('Votre compte a été supprimé.'), findsOneWidget);
    });

    testWidgets('a refused deletion stays on the settings and says why', (
      tester,
    ) async {
      final (auth, _) = await signedIn(
        tester,
        rpc: () => jsonResponse({
          'code': '42501',
          'message': 'permission denied',
          'details': null,
          'hint': null,
        }, 403),
      );
      await _pumpSettings(tester, auth);
      await openDialog(tester);

      await tester.enterText(
        find.byKey(const ValueKey('delete-account-confirmation')),
        'SUPPRIMER',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm')));
      await tester.pumpAndSettle();

      expect(auth.isSignedIn, isTrue);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.textContaining('permission denied'), findsOneWidget);
    });
  });
}
