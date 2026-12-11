import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/app/app.dart';
import 'package:gathermap/core/routing/app_routes.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/friends/presentation/friend_controller.dart';
import 'package:gathermap/features/profile/presentation/account_page.dart';
import 'package:gathermap/features/profile/presentation/edit_profile_page.dart';
import 'package:gathermap/features/profile/presentation/profile_controller.dart';
import 'package:gathermap/models/profile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../support/fake_friend_repository.dart';

final _camille = Profile(
  id: 'me',
  username: 'camille_d',
  name: 'Camille',
  surname: 'Durand',
  birthdate: DateTime(1995, 4, 12),
  city: 'Toulouse',
  profilePicture: null,
  onboardingCompleted: true,
  createdAt: DateTime(2026, 1, 1),
);

/// Records the edit instead of writing it to Supabase.
class _RecordingProfiles extends ProfileController {
  _RecordingProfiles() {
    setCurrent(_camille);
  }

  /// Usernames [isUsernameAvailable] reports as taken.
  final Set<String> taken = {};
  final List<String> checked = [];
  final List<Map<String, Object?>> updates = [];

  /// When set, [update] fails with this as its error.
  String? failWith;

  @override
  String? get error => failWith ?? super.error;

  @override
  Future<bool> isUsernameAvailable(String username) async {
    checked.add(username);
    return !taken.contains(username);
  }

  @override
  Future<Profile?> update(
    String id, {
    String? username,
    String? name,
    String? surname,
    DateTime? birthdate,
    String? city,
    String? profilePicture,
    bool? onboardingCompleted,
  }) async {
    updates.add({
      'id': id,
      'username': username,
      'name': name,
      'surname': surname,
      'birthdate': birthdate,
      'city': city,
    });
    if (failWith != null) return null;
    final updated = Profile(
      id: id,
      username: username ?? current!.username,
      name: name ?? current!.name,
      surname: surname ?? current!.surname,
      birthdate: birthdate ?? current!.birthdate,
      city: city ?? current!.city,
      profilePicture: current!.profilePicture,
      onboardingCompleted: current!.onboardingCompleted,
      createdAt: current!.createdAt,
    );
    setCurrent(updated);
    return updated;
  }
}

/// The account page signed in as Camille, with the app's routes.
Future<_RecordingProfiles> _pumpAccount(WidgetTester tester) async {
  final auth = AuthController()..setSessionForTest(null);
  final profiles = _RecordingProfiles();
  final friends = FriendController(FakeFriendRepository(people: [me]))
    ..syncSession('me');
  addTearDown(auth.dispose);
  addTearDown(profiles.dispose);
  addTearDown(friends.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<ProfileController>.value(value: profiles),
        ChangeNotifierProvider<FriendController>.value(value: friends),
      ],
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        navigatorObservers: [currentRouteObserver],
        onGenerateRoute: onGenerateAppRoute,
        home: const AccountPage(searchDebounce: Duration.zero),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return profiles;
}

Future<void> _openEditor(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('account-edit-profile')));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('edit-profile-save')));
  await tester.tap(find.byKey(const ValueKey('edit-profile-save')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => CurrentRoute.name.value = null);

  testWidgets('opens from the account page, prefilled, without the navbar', (
    tester,
  ) async {
    await _pumpAccount(tester);
    await _openEditor(tester);

    expect(find.byType(EditProfilePage), findsOneWidget);
    expect(AppRoutes.isNavHidden(CurrentRoute.name.value), isTrue);
    expect(find.text('Camille'), findsOneWidget);
    expect(find.text('Durand'), findsOneWidget);
    expect(find.text('camille_d'), findsOneWidget);
    expect(find.text('Toulouse'), findsOneWidget);
    expect(find.text('12/04/1995'), findsOneWidget);
  });

  testWidgets('saves the trimmed values and the header follows', (
    tester,
  ) async {
    final profiles = await _pumpAccount(tester);
    await _openEditor(tester);

    await tester.enterText(_field('Prénom'), '  Camila ');
    await tester.enterText(_field('Pseudo'), 'camila');
    await tester.enterText(_field('Ville'), 'Lyon');
    await _save(tester);

    expect(profiles.checked, ['camila']);
    expect(profiles.updates.single, {
      'id': 'me',
      'username': 'camila',
      'name': 'Camila',
      'surname': 'Durand',
      'birthdate': DateTime(1995, 4, 12),
      'city': 'Lyon',
    });
    expect(find.byType(EditProfilePage), findsNothing);
    expect(find.text('Camila Durand'), findsOneWidget);
    expect(find.text('@camila · Lyon'), findsOneWidget);
    expect(find.text('Profil mis à jour'), findsOneWidget);
  });

  testWidgets('keeping the username skips the availability check', (
    tester,
  ) async {
    final profiles = await _pumpAccount(tester);
    await _openEditor(tester);

    await tester.enterText(_field('Ville'), 'Lyon');
    await _save(tester);

    expect(profiles.checked, isEmpty);
    expect(profiles.updates, hasLength(1));
  });

  testWidgets('a taken username is refused before saving', (tester) async {
    final profiles = await _pumpAccount(tester);
    profiles.taken.add('hugo');
    await _openEditor(tester);

    await tester.enterText(_field('Pseudo'), 'hugo');
    await _save(tester);

    expect(find.text('Ce pseudo est déjà pris.'), findsOneWidget);
    expect(profiles.updates, isEmpty);
    expect(find.byType(EditProfilePage), findsOneWidget);
  });

  testWidgets('a username taken in the meantime is explained', (tester) async {
    final profiles = await _pumpAccount(tester);
    profiles.failWith = 'duplicate key value (23505)';
    await _openEditor(tester);

    await tester.enterText(_field('Pseudo'), 'camila');
    await _save(tester);

    expect(find.text('Ce pseudo vient d\'être pris.'), findsOneWidget);
    expect(find.byType(EditProfilePage), findsOneWidget);
  });

  testWidgets('empty fields are refused', (tester) async {
    final profiles = await _pumpAccount(tester);
    await _openEditor(tester);

    await tester.enterText(_field('Prénom'), ' ');
    await _save(tester);

    expect(profiles.updates, isEmpty);
    expect(find.byType(EditProfilePage), findsOneWidget);
  });
}
