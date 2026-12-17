// Push notifications in the signed-in shell: the one-time permission prompt,
// and where a tapped or foreground notification leads. The shell runs on the
// app's own provider scope with in-memory repositories and a fake push
// channel, like `test/widget_test.dart`.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:gathermap/app/shell/nav_bar_shell.dart';
import 'package:gathermap/app/shell/navbar.dart';
import 'package:gathermap/core/di/providers.dart';
import 'package:gathermap/core/routing/app_routes.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';
import 'package:gathermap/features/notifications/domain/push_messaging.dart';

import '../support/fake_chat_repository.dart';
import '../support/fake_event_photo_repository.dart';
import '../support/fake_friend_repository.dart';
import '../support/fake_push.dart';

const _me = 'user-1';

class _FakeMapLibrePlatform extends MapLibreMethodChannel {
  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) => const SizedBox.shrink();

  @override
  // ignore: must_call_super
  void dispose() {}
}

/// A fixed event table; [later] only shows up from the second load, like an
/// invitation received after the list was loaded.
class _Events implements EventRepository {
  _Events(this.events, {this.later = const []});

  final List<Event> events;
  final List<Event> later;
  int fetchCount = 0;

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async =>
      ++fetchCount == 1 ? events : [...events, ...later];

  @override
  Future<Event?> fetchById(String id) async => null;

  @override
  Future<Event> create(NewEvent draft) => throw UnimplementedError();

  @override
  Future<Event?> update(String id, EventPatch patch) async => null;

  @override
  Future<void> delete(String id) async {}

  @override
  Stream<void> watchChanges(String userId) => const Stream.empty();
}

class _NoGuests implements EventGuestRepository {
  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async => const EventGuestBook();

  @override
  Future<void> respond(String eventId, {required bool attending}) async {}

  @override
  Future<void> removeGuest(String eventId, String userId) async {}

  @override
  Stream<void> watchChanges(String eventId) => const Stream.empty();
}

Event _event(String id, String name) => Event(
  id: id,
  ownerId: 'owner-1',
  scheduledAt: DateTime.now().add(const Duration(days: 3)),
  location: 'Place du Capitole',
  createdAt: null,
  name: name,
  emojiIcon: '',
  color: '#FF5A1F',
  latitude: 43.6045,
  longitude: 1.4442,
);

Session _session() => Session(
  accessToken: 'access-token',
  tokenType: 'bearer',
  refreshToken: 'refresh-token',
  expiresIn: 3600,
  user: User(
    id: _me,
    audience: 'authenticated',
    createdAt: DateTime(2026, 1, 1),
    email: 'camille@example.com',
  ),
);

/// Text inside the open detail sheet.
Finder _inSheet(String text) => find.descendant(
  of: find.byType(EventDetailSheet),
  matching: find.text(text),
);

int _tab(WidgetTester tester) =>
    tester.widget<Navbar>(find.byType(Navbar)).currentIndex;

/// Bounded pumps: the Map tab's loader never settles under the fake platform.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final originalCreateInstance = MapLibrePlatform.createInstance;
  late FakePushMessaging messaging;
  late FakeDeviceTokenRepository tokens;
  late FakePushPromptStore prompts;

  setUp(() {
    CurrentRoute.name.value = null;
    MapLibrePlatform.createInstance = () => _FakeMapLibrePlatform();
    messaging = FakePushMessaging();
    tokens = FakeDeviceTokenRepository(userId: () => _me);
    prompts = FakePushPromptStore();
  });

  tearDown(() {
    MapLibrePlatform.createInstance = originalCreateInstance;
  });

  /// The signed-in shell. The scope comes up first, then the session is set
  /// (which makes the session-bound controllers follow [_me]), then the shell
  /// is shown, as `AuthGate` does.
  Future<void> pumpShell(
    WidgetTester tester, {
    List<Event> events = const [],
    List<Event> later = const [],
  }) async {
    final signedIn = ValueNotifier(false);
    addTearDown(signedIn.dispose);
    await tester.pumpWidget(
      buildProviderScope(
        dependencies: AppDependencies(
          eventRepository: _Events(events, later: later),
          eventGuestRepository: _NoGuests(),
          eventPhotoRepository: FakeEventPhotoRepository(signUrls: false),
          friendRepository: FakeFriendRepository(),
          chatRepository: FakeChatRepository(),
          pushMessaging: messaging,
          deviceTokenRepository: tokens,
          pushPromptStore: prompts,
        ),
        child: MaterialApp(
          theme: AppThemes.lightTheme,
          navigatorObservers: [currentRouteObserver],
          onGenerateRoute: AppRoutes.onGenerateRoute,
          home: ValueListenableBuilder<bool>(
            valueListenable: signedIn,
            builder: (_, shown, _) =>
                shown ? const NavBarShell() : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    tester
        .element(find.byType(SizedBox))
        .read<AuthController>()
        .setSessionForTest(_session());
    signedIn.value = true;
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the first visit asks for the permission and registers', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(messaging.requests, 1);
    expect(prompts.asked, isTrue);
    expect(tokens.owners, {'token-1': _me});
  });

  testWidgets('a later visit does not ask again', (tester) async {
    prompts.asked = true;
    messaging.current = PushPermission.granted;
    await pumpShell(tester);

    expect(messaging.requests, 0);
    expect(tokens.owners, {'token-1': _me}, reason: 'already allowed');
  });

  testWidgets('a tapped invitation opens its event on the map', (tester) async {
    await pumpShell(tester, events: [_event('e1', 'Pique-nique')]);

    messaging.opened.add(pushFor(_me, eventId: 'e1'));
    await _frames(tester);

    expect(_tab(tester), 1);
    expect(_inSheet('Pique-nique'), findsOneWidget);
  });

  testWidgets('an event not loaded yet is fetched first', (tester) async {
    await pumpShell(tester, later: [_event('e2', 'Brunch')]);

    messaging.opened.add(pushFor(_me, eventId: 'e2'));
    await _frames(tester);

    expect(_tab(tester), 1);
    expect(_inSheet('Brunch'), findsOneWidget);
  });

  testWidgets('an event that is gone says so', (tester) async {
    await pumpShell(tester);

    messaging.opened.add(pushFor(_me, eventId: 'gone'));
    await _frames(tester);

    expect(_tab(tester), 0);
    expect(find.text('Cet événement n’est plus disponible.'), findsOneWidget);
  });

  testWidgets('a tapped friend request opens the account, over any route', (
    tester,
  ) async {
    await pumpShell(tester);
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed(AppRoutes.eventDetail.replaceAll(':id', '42'));
    await _frames(tester);
    expect(find.byType(Navbar), findsNothing);

    messaging.opened.add(pushFor(_me));
    await _frames(tester);

    expect(find.byType(Navbar), findsOneWidget);
    expect(_tab(tester), 3);
  });

  testWidgets('a notification for another account does nothing', (
    tester,
  ) async {
    await pumpShell(tester);

    messaging.opened.add(pushFor('someone-else'));
    await _frames(tester);

    expect(_tab(tester), 0);
  });

  testWidgets('the notification that launched the app is opened', (
    tester,
  ) async {
    messaging.initial = pushFor(_me);
    await pumpShell(tester);
    await _frames(tester);

    expect(_tab(tester), 3);
  });

  testWidgets('in the foreground it shows a snack bar that opens it', (
    tester,
  ) async {
    await pumpShell(tester, events: [_event('e1', 'Pique-nique')]);

    messaging.foreground.add(pushFor(_me, eventId: 'e1'));
    await _frames(tester);

    expect(
      find.text('Nouvelle invitation · Camille vous invite à « Pique-nique »'),
      findsOneWidget,
    );
    expect(_tab(tester), 0);

    await tester.tap(find.text('Voir'));
    await _frames(tester);

    expect(_tab(tester), 1);
    expect(_inSheet('Pique-nique'), findsOneWidget);
  });
}
