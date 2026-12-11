import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/app/app.dart';
import 'package:gathermap/core/routing/app_routes.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/theme/theme_mode_store.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/friends/domain/friendship.dart';
import 'package:gathermap/features/friends/presentation/friend_controller.dart';
import 'package:gathermap/features/profile/presentation/account_page.dart';
import 'package:gathermap/features/profile/presentation/profile_controller.dart';
import 'package:gathermap/features/profile/presentation/settings_page.dart';
import 'package:gathermap/models/profile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../support/fake_friend_repository.dart';

Session _session() => Session(
  accessToken: 'access-token',
  tokenType: 'bearer',
  refreshToken: 'refresh-token',
  expiresIn: 3600,
  user: User(
    id: 'me',
    audience: 'authenticated',
    createdAt: DateTime(2026, 1, 1),
    email: 'camille@example.com',
  ),
);

final _profile = Profile(
  id: 'me',
  username: 'camille_d',
  name: 'Camille',
  surname: 'Durand',
  birthdate: null,
  city: 'Toulouse',
  profilePicture: null,
  onboardingCompleted: true,
  createdAt: DateTime(2026, 1, 1),
);

class _MemoryStore implements ThemeModeStore {
  ThemeMode? saved;

  @override
  Future<ThemeMode?> read() async => saved;

  @override
  Future<void> write(ThemeMode mode) async => saved = mode;
}

/// The account page signed in as Camille, on the app's own theme switching
/// and routes, with the friend tables in memory.
Future<FakeFriendRepository> _pumpAccount(
  WidgetTester tester, {
  List<Friendship> friendships = const [],
  List<(String, String)> blocks = const [],
}) async {
  final repository = FakeFriendRepository(
    people: [me, lea, hugo, marc],
    friendships: friendships,
    blocks: blocks,
  );
  final auth = AuthController()..setSessionForTest(_session());
  final profiles = ProfileController()..setCurrent(_profile);
  final friends = FriendController(repository)..syncSession('me');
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
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: AppThemes.themeModeValue,
        builder: (context, mode, _) => MaterialApp(
          theme: AppThemes.lightTheme,
          darkTheme: AppThemes.darkTheme,
          themeMode: mode,
          navigatorObservers: [currentRouteObserver],
          onGenerateRoute: onGenerateAppRoute,
          home: const AccountPage(searchDebounce: Duration.zero),
        ),
      ),
    ),
  );
  // The friend graph loads from a microtask after syncSession.
  await tester.pumpAndSettle();
  return repository;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  // Zero debounce still goes through a timer.
  await tester.pump();
  await tester.pumpAndSettle();
}

Finder _rowOf(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(Row));

void main() {
  late _MemoryStore store;

  setUp(() async {
    CurrentRoute.name.value = null;
    store = _MemoryStore();
    await AppThemes.restoreThemeMode(store);
    await AppThemes.setThemeMode(ThemeMode.light);
  });

  tearDown(AppThemes.resetThemeModeForTest);

  testWidgets('shows who is signed in, without the old stat cards', (
    tester,
  ) async {
    await _pumpAccount(tester);

    expect(find.text('Camille Durand'), findsOneWidget);
    expect(find.text('@camille_d · Toulouse'), findsOneWidget);
    expect(find.text('camille@example.com'), findsOneWidget);
    expect(find.text('CD'), findsOneWidget);
    expect(find.text('Événements'), findsNothing);
    expect(find.text('Se déconnecter'), findsNothing);
    expect(find.byIcon(Icons.more_horiz), findsNothing);
  });

  testWidgets('the gear opens the settings, which hide the navbar', (
    tester,
  ) async {
    await _pumpAccount(tester);

    await tester.tap(find.byTooltip('Paramètres'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('Se déconnecter'), findsOneWidget);
    expect(CurrentRoute.name.value, AppRoutes.settings);
    expect(AppRoutes.isNavHidden(CurrentRoute.name.value), isTrue);

    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsNothing);
    expect(find.byType(AccountPage), findsOneWidget);
  });

  testWidgets('the switch turns the whole app dark and remembers it', (
    tester,
  ) async {
    await _pumpAccount(tester);
    final context = tester.element(find.byType(AccountPage));
    expect(Theme.of(context).brightness, Brightness.light);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(AppThemes.themeMode, ThemeMode.dark);
    expect(store.saved, ThemeMode.dark);
    expect(
      Theme.of(tester.element(find.byType(AccountPage))).brightness,
      Brightness.dark,
    );
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(AppThemes.themeMode, ThemeMode.light);
    expect(store.saved, ThemeMode.light);
  });

  testWidgets('each result offers the action that fits', (tester) async {
    await _pumpAccount(
      tester,
      friendships: const [
        Friendship(
          id: 'f-1',
          requesterId: 'me',
          addresseeId: 'lea',
          status: FriendshipStatus.pending,
        ),
      ],
    );

    await _type(tester, 'ma');

    expect(find.text('Léa Martin'), findsOneWidget);
    expect(find.text('Marc Lefèvre'), findsOneWidget);
    expect(
      find.descendant(of: _rowOf('Léa Martin'), matching: find.text('Demandé')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _rowOf('Marc Lefèvre'),
        matching: find.text('Ajouter'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('"Ajouter" sends a request, "Demandé" takes it back', (
    tester,
  ) async {
    final repository = await _pumpAccount(tester);
    await _type(tester, 'marc');

    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();

    expect(find.text('Demandé'), findsOneWidget);
    expect(repository.friendships.single.addresseeId, 'marc');

    await tester.tap(find.text('Demandé'));
    await tester.pumpAndSettle();

    expect(find.text('Ajouter'), findsOneWidget);
    expect(repository.friendships, isEmpty);
  });

  testWidgets('no match says so', (tester) async {
    await _pumpAccount(tester);

    await _type(tester, 'zzz');

    expect(find.text('Aucun résultat pour « zzz »'), findsOneWidget);
  });

  testWidgets('received requests can be accepted from the page', (
    tester,
  ) async {
    final repository = await _pumpAccount(
      tester,
      friendships: const [
        Friendship(
          id: 'f-1',
          requesterId: 'hugo',
          addresseeId: 'me',
          status: FriendshipStatus.pending,
        ),
      ],
    );

    expect(find.text('DEMANDES D’AMIS (1)'), findsOneWidget);
    expect(find.text('Hugo Bernard'), findsOneWidget);

    await tester.tap(find.text('Accepter'));
    await tester.pumpAndSettle();

    expect(find.text('DEMANDES D’AMIS (1)'), findsNothing);
    expect(repository.friendships.single.status, FriendshipStatus.accepted);

    // Now a friend: search shows it instead of an action.
    await _type(tester, 'hugo');
    expect(
      find.descendant(of: _rowOf('Hugo Bernard'), matching: find.text('Amis')),
      findsOneWidget,
    );
  });

  testWidgets('a request can be declined', (tester) async {
    final repository = await _pumpAccount(
      tester,
      friendships: const [
        Friendship(
          id: 'f-1',
          requesterId: 'hugo',
          addresseeId: 'me',
          status: FriendshipStatus.pending,
        ),
      ],
    );

    await tester.tap(find.byTooltip('Refuser'));
    await tester.pumpAndSettle();

    expect(find.text('Hugo Bernard'), findsNothing);
    expect(repository.friendships, isEmpty);
  });

  testWidgets('typing a query replaces the requests with results', (
    tester,
  ) async {
    await _pumpAccount(
      tester,
      friendships: const [
        Friendship(
          id: 'f-1',
          requesterId: 'hugo',
          addresseeId: 'me',
          status: FriendshipStatus.pending,
        ),
      ],
    );

    await _type(tester, 'lea');
    expect(find.text('DEMANDES D’AMIS (1)'), findsNothing);
    expect(find.text('Léa Martin'), findsOneWidget);

    await tester.tap(find.byTooltip('Effacer'));
    await tester.pumpAndSettle();
    expect(find.text('DEMANDES D’AMIS (1)'), findsOneWidget);
  });

  group('friends and blocks', () {
    const leaFriend = Friendship(
      id: 'f-1',
      requesterId: 'lea',
      addresseeId: 'me',
      status: FriendshipStatus.accepted,
    );

    Future<void> chooseFromMenu(
      WidgetTester tester,
      String personId,
      String item,
    ) async {
      await tester.ensureVisible(find.byKey(ValueKey('person-menu-$personId')));
      await tester.tap(find.byKey(ValueKey('person-menu-$personId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    Future<void> confirm(WidgetTester tester, String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, label),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists the friends under the requests', (tester) async {
      await _pumpAccount(tester, friendships: const [leaFriend]);

      expect(find.text('MES AMIS (1)'), findsOneWidget);
      expect(find.text('Léa Martin'), findsOneWidget);
      expect(find.text('BLOQUÉS (1)'), findsNothing);
    });

    testWidgets('a friend is removed only once confirmed', (tester) async {
      final repository = await _pumpAccount(
        tester,
        friendships: const [leaFriend],
      );

      await chooseFromMenu(tester, 'lea', 'Retirer des amis');
      expect(find.text('Retirer Léa Martin de vos amis ?'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(repository.friendships, hasLength(1));

      await chooseFromMenu(tester, 'lea', 'Retirer des amis');
      await confirm(tester, 'Retirer');

      expect(repository.friendships, isEmpty);
      expect(find.text('MES AMIS (1)'), findsNothing);
    });

    testWidgets('blocking a friend moves them to the blocked list', (
      tester,
    ) async {
      final repository = await _pumpAccount(
        tester,
        friendships: const [leaFriend],
      );

      await chooseFromMenu(tester, 'lea', 'Bloquer');
      expect(find.text('Bloquer Léa Martin ?'), findsOneWidget);
      await confirm(tester, 'Bloquer');

      expect(repository.blocks, [('me', 'lea')]);
      expect(repository.friendships, isEmpty);
      expect(find.text('MES AMIS (1)'), findsNothing);
      expect(find.text('BLOQUÉS (1)'), findsOneWidget);
      expect(
        find.descendant(
          of: _rowOf('Léa Martin'),
          matching: find.text('Débloquer'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('« Débloquer » empties the blocked list', (tester) async {
      final repository = await _pumpAccount(
        tester,
        blocks: const [('me', 'hugo')],
      );
      expect(find.text('BLOQUÉS (1)'), findsOneWidget);

      await tester.ensureVisible(find.text('Débloquer'));
      await tester.tap(find.text('Débloquer'));
      await tester.pumpAndSettle();

      expect(repository.blocks, isEmpty);
      expect(find.text('BLOQUÉS (1)'), findsNothing);
    });

    testWidgets('a blocked person in the search offers « Débloquer »', (
      tester,
    ) async {
      await _pumpAccount(tester, blocks: const [('me', 'hugo')]);

      await _type(tester, 'hugo');

      expect(
        find.descendant(
          of: _rowOf('Hugo Bernard'),
          matching: find.text('Débloquer'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('person-menu-hugo')), findsNothing);
    });

    testWidgets('anyone in the search can be blocked from the menu', (
      tester,
    ) async {
      final repository = await _pumpAccount(tester);
      await _type(tester, 'marc');

      await chooseFromMenu(tester, 'marc', 'Bloquer');
      await confirm(tester, 'Bloquer');

      expect(repository.blocks, [('me', 'marc')]);
      expect(
        find.descendant(
          of: _rowOf('Marc Lefèvre'),
          matching: find.text('Débloquer'),
        ),
        findsOneWidget,
      );
    });
  });
}
