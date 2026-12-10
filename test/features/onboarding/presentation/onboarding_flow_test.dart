import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/onboarding/presentation/onboarding_flow.dart';
import 'package:gathermap/features/profile/presentation/profile_controller.dart';
import 'package:gathermap/models/profile.dart';

/// Records the onboarding answers instead of writing them to Supabase.
class _RecordingProfiles extends ProfileController {
  Map<String, Object>? saved;

  @override
  Future<bool> isUsernameAvailable(String username) async => true;

  @override
  Future<Profile?> completeOnboarding({
    required String username,
    required String name,
    required String surname,
    required DateTime birthdate,
    required String city,
  }) async {
    saved = {
      'username': username,
      'name': name,
      'surname': surname,
      'birthdate': birthdate,
      'city': city,
    };
    return null;
  }
}

void main() {
  late _RecordingProfiles profiles;

  Future<void> pumpFlow(WidgetTester tester) async {
    final auth = AuthController()..setSessionForTest(null);
    profiles = _RecordingProfiles();
    addTearDown(auth.dispose);
    addTearDown(profiles.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<ProfileController>.value(value: profiles),
        ],
        child: MaterialApp(
          theme: AppThemes.lightTheme,
          home: const OnboardingFlow(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fillIdentity(WidgetTester tester) async {
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Prénom'),
      'Camille',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom'), 'Durand');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Pseudo'),
      'camille_d',
    );
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
  }

  testWidgets('the location step is the last one and saves the profile', (
    WidgetTester tester,
  ) async {
    await pumpFlow(tester);
    expect(find.text('Étape 2 sur 3'), findsOneWidget);

    await fillIdentity(tester);

    expect(find.text('Étape 3 sur 3'), findsOneWidget);
    expect(find.text('Où et quand ?'), findsOneWidget);
    expect(find.text('Terminer'), findsOneWidget);
    expect(find.text('Compte privé'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Ville'),
      'Toulouse',
    );
    await tester.tap(find.text('Choisir une date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();

    expect(profiles.saved, isNotNull);
    expect(profiles.saved!['username'], 'camille_d');
    expect(profiles.saved!['name'], 'Camille');
    expect(profiles.saved!['surname'], 'Durand');
    expect(profiles.saved!['city'], 'Toulouse');
    expect(profiles.saved!['birthdate'], isA<DateTime>());
  });

  testWidgets('finishing without a birth date asks for one', (
    WidgetTester tester,
  ) async {
    await pumpFlow(tester);
    await fillIdentity(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Ville'),
      'Toulouse',
    );
    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();

    expect(find.text('Indiquez votre date de naissance.'), findsOneWidget);
    expect(profiles.saved, isNull);
  });
}
