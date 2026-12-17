import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/notifications/domain/push_messaging.dart';
import 'package:gathermap/features/notifications/presentation/push_controller.dart';
import 'package:gathermap/features/profile/presentation/settings_page.dart';
import 'package:gathermap/features/updates/presentation/update_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../support/auth_harness.dart';
import '../../../support/fake_push.dart';
import '../../../support/fake_update.dart';

/// [SettingsPage] pushed over a stand-in for the app; [updates] and [push]
/// are provided when given.
Future<void> _pumpSettings(
  WidgetTester tester,
  AuthController auth, {
  UpdateController? updates,
  PushController? push,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        if (updates != null)
          ChangeNotifierProvider<UpdateController>.value(value: updates),
        if (push != null)
          ChangeNotifierProvider<PushController>.value(value: push),
      ],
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

  group('« Rechercher une mise à jour »', () {
    const row = ValueKey('settings-check-update');

    UpdateController updates(
      FakeUpdateRepository repository, {
      int? installedBuild = 154,
    }) => UpdateController(
      repository,
      FakeUpdateInstaller(),
      installedBuild: installedBuild,
    );

    testWidgets('is hidden for builds that never check', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      await _pumpSettings(
        tester,
        auth,
        updates: updates(FakeUpdateRepository(), installedBuild: null),
      );

      expect(find.byKey(row), findsNothing);
    });

    testWidgets('is hidden without an update controller', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      await _pumpSettings(tester, auth);

      expect(find.byKey(row), findsNothing);
    });

    testWidgets('says when the app is up to date', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      final repository = FakeUpdateRepository()..publish(154);
      final controller = updates(repository);
      // Checked a minute ago: the row checks anyway.
      await controller.check();
      await _pumpSettings(tester, auth, updates: controller);

      expect(find.text('Rechercher une mise à jour'), findsOneWidget);
      await tester.tap(find.byKey(row));
      await tester.pump();
      await tester.pump();

      expect(repository.calls, 2);
      expect(find.text('Gathermap est à jour.'), findsOneWidget);
    });

    testWidgets('says when the check failed', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      final repository = FakeUpdateRepository()..error = Exception('offline');
      await _pumpSettings(tester, auth, updates: updates(repository));

      await tester.tap(find.byKey(row));
      await tester.pump();
      await tester.pump();

      expect(
        find.text(
          'Impossible de vérifier les mises à jour. Réessayez plus tard.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the check under way', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      final repository = FakeUpdateRepository()
        ..publish(154)
        ..gate = Completer<void>();
      await _pumpSettings(tester, auth, updates: updates(repository));

      await tester.tap(find.byKey(row));
      await tester.pump();
      expect(find.text('Recherche en cours…'), findsOneWidget);

      repository.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Rechercher une mise à jour'), findsOneWidget);
    });
  });

  testWidgets('an option not built yet says so', (tester) async {
    final auth = await authController((_) async => jsonResponse({}));
    await _pumpSettings(tester, auth);

    await tester.tap(find.text('Confidentialité'));
    await tester.pump();

    expect(find.text('Bientôt disponible'), findsOneWidget);
  });

  group('« Notifications »', () {
    const row = ValueKey('settings-notifications');

    /// Signed in as `me`, with the device answering [current] and the prompt
    /// [answer].
    Future<(PushController, FakePushMessaging)> push(
      WidgetTester tester, {
      PushPermission current = PushPermission.notDetermined,
      PushPermission answer = PushPermission.granted,
    }) async {
      final messaging = FakePushMessaging(current: current, answer: answer);
      final controller = PushController(
        messaging,
        FakeDeviceTokenRepository(),
        FakePushPromptStore(),
      )..syncSession('me');
      addTearDown(controller.dispose);
      await tester.runAsync(pumpEventQueue);
      return (controller, messaging);
    }

    Future<void> tapRow(WidgetTester tester) async {
      await tester.tap(find.byKey(row));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('says when this device has none', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      await _pumpSettings(tester, auth);

      expect(find.text('Activées'), findsNothing);
      expect(find.text('Désactivées'), findsNothing);
      await tapRow(tester);

      expect(
        find.text(
          'Les notifications ne sont pas disponibles sur cet appareil.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('turns them on from the prompt', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      final (controller, messaging) = await push(tester);
      await _pumpSettings(tester, auth, push: controller);

      expect(find.text('Désactivées'), findsOneWidget);
      await tapRow(tester);

      expect(messaging.requests, 1);
      expect(find.text('Notifications activées.'), findsOneWidget);
      expect(find.text('Activées'), findsOneWidget);
    });

    testWidgets('a refusal points to the Android settings', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      final (controller, _) = await push(tester, answer: PushPermission.denied);
      await _pumpSettings(tester, auth, push: controller);

      await tapRow(tester);

      expect(
        find.text(
          'Autorisez les notifications de Gathermap dans les réglages Android.',
        ),
        findsOneWidget,
      );
      expect(find.text('Désactivées'), findsOneWidget);
    });

    testWidgets('already on: says how to turn them off', (tester) async {
      final auth = await authController((_) async => jsonResponse({}));
      final (controller, messaging) = await push(
        tester,
        current: PushPermission.granted,
      );
      await _pumpSettings(tester, auth, push: controller);

      expect(find.text('Activées'), findsOneWidget);
      await tapRow(tester);

      expect(messaging.requests, 0);
      expect(
        find.text(
          'Les notifications sont activées. Vous pouvez les couper dans les '
          'réglages Android.',
        ),
        findsOneWidget,
      );
    });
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
