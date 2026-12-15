import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/app/shell/nav_bar_shell.dart';
import 'package:gathermap/core/routing/app_routes.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/chats/presentation/chat_list_controller.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/friends/presentation/friend_controller.dart';

import '../support/fake_chat_repository.dart';
import '../support/fake_friend_repository.dart';

final _event = Event(
  id: 'evt-1',
  ownerId: 'owner-1',
  scheduledAt: DateTime(DateTime.now().year + 1, 6, 1, 20),
  location: 'Place du Capitole',
  createdAt: null,
  name: 'Apéro',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: null,
  longitude: null,
);

/// Counts the loads; no realtime.
class _CountingEvents implements EventRepository {
  int fetchCount = 0;

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async {
    fetchCount++;
    return [_event];
  }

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

/// Records which guest books are loaded; no realtime.
class _CountingGuests implements EventGuestRepository {
  final List<String> loaded = [];

  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async {
    loaded.add(eventId);
    return const EventGuestBook();
  }

  @override
  Future<void> respond(String eventId, {required bool attending}) async {}

  @override
  Future<void> removeGuest(String eventId, String userId) async {}

  @override
  Stream<void> watchChanges(String eventId) => const Stream.empty();
}

/// Walks the app to the background and back, as the platform reports it.
void _backgroundThenResume(WidgetTester tester) {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  testWidgets('coming back to the foreground reloads the live data', (
    tester,
  ) async {
    final eventRepository = _CountingEvents();
    final guestRepository = _CountingGuests();
    final friendRepository = FakeFriendRepository();
    final chatRepository = FakeChatRepository();

    final events = EventController(eventRepository)..syncSession('me');
    final guests = EventGuestController(guestRepository);
    final friends = FriendController(friendRepository)..syncSession('me');
    final chats = ChatListController(chatRepository)..syncSession('me');
    for (final controller in [events, guests, friends, chats]) {
      addTearDown(controller.dispose);
    }

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: events),
          ChangeNotifierProvider.value(value: guests),
          ChangeNotifierProvider.value(value: friends),
          ChangeNotifierProvider.value(value: chats),
        ],
        child: MaterialApp(
          theme: AppThemes.lightTheme,
          navigatorObservers: [currentRouteObserver],
          home: const NavBarShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // An open sheet's guest list.
    await guests.loadFor(_event);

    final eventLoads = eventRepository.fetchCount;
    final friendLoads = friendRepository.fetchCount;
    final chatLoads = chatRepository.fetchCount;

    _backgroundThenResume(tester);
    await tester.pumpAndSettle();

    expect(eventRepository.fetchCount, eventLoads + 1);
    expect(friendRepository.fetchCount, friendLoads + 1);
    expect(chatRepository.fetchCount, chatLoads + 1);
    expect(guestRepository.loaded, ['evt-1', 'evt-1']);
  });
}
