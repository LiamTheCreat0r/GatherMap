import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session, User;

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/events/domain/address_search.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';
import 'package:gathermap/features/invitations/domain/event_invite_repository.dart';
import 'package:gathermap/features/invitations/presentation/event_invite_page.dart';
import 'package:gathermap/features/map/presentation/map_focus.dart';
import 'package:gathermap/features/map/presentation/map_page.dart';
import 'package:gathermap/features/map/presentation/widgets/map_widget.dart'
    as map_widget;

import '../../invitations/support/fake_event_invite_repository.dart';

/// Inert map: no platform view is ever created.
class _InertMapPlatform extends MapLibreMethodChannel {
  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) => const SizedBox.expand();

  // The real implementation dereferences a channel that never gets created.
  @override
  // ignore: must_call_super
  void dispose() {}
}

class _NoEvents implements EventRepository {
  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async =>
      const [];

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

/// Inserts whatever the form submits, as the signed-in organiser's event.
class _CreatingEvents extends _NoEvents {
  @override
  Future<Event> create(NewEvent draft) async => Event(
    id: 'created-id',
    ownerId: draft.ownerId,
    scheduledAt: draft.scheduledAt,
    location: draft.location,
    createdAt: null,
    name: draft.name,
    emojiIcon: draft.emojiIcon,
    color: draft.color ?? '#FF5A1F',
    latitude: draft.latitude,
    longitude: draft.longitude,
  );
}

/// Serves [events] and fires realtime signals through [changes].
class _LiveEvents extends _NoEvents {
  _LiveEvents(this.events);

  List<Event> events;
  final StreamController<void> changes = StreamController<void>.broadcast();

  /// Holds every [fetch] until completed.
  Completer<void>? fetchGate;

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async {
    await fetchGate?.future;
    return [...events];
  }

  @override
  Stream<void> watchChanges(String userId) => changes.stream;
}

/// No guests; records which events' guest lists are followed.
class _FollowedGuests extends _NoGuests {
  final Map<String, StreamController<void>> changes = {};

  StreamController<void> changesFor(String eventId) =>
      changes.putIfAbsent(eventId, StreamController<void>.broadcast);

  @override
  Stream<void> watchChanges(String eventId) => changesFor(eventId).stream;
}

class _NoAddresses implements AddressSearch {
  @override
  Future<List<AddressSuggestion>> search(String query, {int limit = 6}) async =>
      const [];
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

final _created = Event(
  id: 'created-id',
  ownerId: 'owner-1',
  scheduledAt: DateTime(DateTime.now().year + 1, 6, 1, 20),
  location: 'Place du Capitole',
  createdAt: null,
  name: 'Apéro',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: 43.6045,
  longitude: 1.4442,
);

void main() {
  final originalCreateInstance = MapLibrePlatform.createInstance;

  setUp(() => MapLibrePlatform.createInstance = () => _InertMapPlatform());
  tearDown(() => MapLibrePlatform.createInstance = originalCreateInstance);

  Future<void> pumpPage(
    WidgetTester tester,
    Future<Event?> Function(BuildContext) createEvent,
  ) async {
    final events = EventController(_NoEvents());
    addTearDown(events.dispose);
    final guests = EventGuestController(_NoGuests());
    addTearDown(guests.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: events),
          ChangeNotifierProvider.value(value: guests),
        ],
        child: MaterialApp(
          theme: AppThemes.darkTheme,
          home: MapPage(createEvent: createEvent),
        ),
      ),
    );
    // The map's loading dots never settle; pump a bounded amount instead.
    await tester.pump(const Duration(milliseconds: 100));
  }

  map_widget.Map map(WidgetTester tester) =>
      tester.widget<map_widget.Map>(find.byType(map_widget.Map));

  testWidgets('a created event is focused on the map and opened', (
    tester,
  ) async {
    // Like the real form, which inserts through EventController before
    // closing, so the new event is already in the list the map reads.
    await pumpPage(tester, (context) async {
      context.read<EventController>().events = [_created];
      return _created;
    });

    await tester.tap(find.text('Créer un événement'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(map(tester).focusRequest?.event.id, 'created-id');
    expect(map(tester).selectedEvent?.id, 'created-id');
    expect(find.byType(EventDetailSheet), findsOneWidget);
    expect(find.text('Apéro'), findsOneWidget);
  });

  testWidgets('an abandoned creation leaves the map as it was', (tester) async {
    await pumpPage(tester, (_) async => null);

    await tester.tap(find.text('Créer un événement'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(map(tester).focusRequest, isNull);
    expect(find.byType(EventDetailSheet), findsNothing);
  });

  testWidgets('creating an event asks who to invite, then opens it', (
    tester,
  ) async {
    final events = EventController(_CreatingEvents());
    addTearDown(events.dispose);
    final guests = EventGuestController(_NoGuests());
    addTearDown(guests.dispose);
    final auth = AuthController()
      ..setSessionForTest(
        Session(
          accessToken: 'access-token',
          tokenType: 'bearer',
          expiresIn: 3600,
          user: User(
            id: 'owner-1',
            audience: 'authenticated',
            createdAt: DateTime(2026, 1, 1),
          ),
        ),
      );
    addTearDown(auth.dispose);
    final invites = FakeEventInviteRepository(options: sampleInviteOptions);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: events),
          ChangeNotifierProvider.value(value: guests),
          Provider<AddressSearch>.value(value: _NoAddresses()),
          Provider<EventInviteRepository>.value(value: invites),
        ],
        child: MaterialApp(theme: AppThemes.darkTheme, home: const MapPage()),
      ),
    );
    // The map's loading dots never settle, so every wait is a bounded series
    // of frames: enough for an async step and the route transition after it.
    Future<void> wait() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await wait();

    await tester.tap(find.text('Créer un événement'));
    await wait();
    await tester.enterText(find.byType(TextField).first, 'Apéro');
    await tester.tap(find.text('Date'));
    await wait();
    await tester.tap(find.text('OK'));
    await wait();
    await tester.enterText(find.byType(TextField).last, 'Place du Capitole');
    await wait();
    await tester.tap(find.text('Créer'));
    await wait();

    expect(find.byType(EventInvitePage), findsOneWidget);
    expect(invites.loadedFor, 'owner-1');

    await tester.tap(find.byKey(const ValueKey('invite-circle-coloc')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await wait();

    expect(invites.sent.single.eventId, 'created-id');
    expect(invites.sent.single.circleIds, {'coloc'});
    expect(find.byType(EventInvitePage), findsNothing);
    expect(map(tester).focusRequest?.event.id, 'created-id');
    expect(find.byType(EventDetailSheet), findsOneWidget);

    // The signed-in user made it, so they cannot answer the RSVP.
    final attend = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const ValueKey('rsvp-attend')),
        matching: find.byType(InkWell),
      ),
    );
    expect(attend.onTap, isNull);
  });

  group('an open event that disappears', () {
    Future<({_LiveEvents repository, _FollowedGuests guests})> pumpOpen(
      WidgetTester tester, {
      List<Event>? stored,
      Completer<void>? fetchGate,
      ValueNotifier<int>? tab,
    }) async {
      final repository = _LiveEvents(stored ?? [_created])
        ..fetchGate = fetchGate;
      final events = EventController(repository, refreshDelay: Duration.zero)
        ..syncSession('me');
      addTearDown(events.dispose);
      final guestRepository = _FollowedGuests();
      final guests = EventGuestController(guestRepository);
      addTearDown(guests.dispose);
      final page = MapPage(focusRequest: MapFocusRequest(_created));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: events),
            ChangeNotifierProvider.value(value: guests),
          ],
          child: MaterialApp(
            theme: AppThemes.darkTheme,
            // With [tab], the page sits in an IndexedStack like the shell's,
            // next to another tab.
            home: tab == null
                ? page
                : Scaffold(
                    body: ValueListenableBuilder<int>(
                      valueListenable: tab,
                      builder: (context, index, _) => IndexedStack(
                        index: index,
                        children: [page, const Text('Autre onglet')],
                      ),
                    ),
                  ),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return (repository: repository, guests: guestRepository);
    }

    testWidgets('stays open while the event is still there', (tester) async {
      final (:repository, :guests) = await pumpOpen(tester);
      expect(find.byType(EventDetailSheet), findsOneWidget);
      expect(guests.changesFor('created-id').hasListener, isTrue);

      repository.changes.add(null);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(EventDetailSheet), findsOneWidget);
    });

    testWidgets('stays open until a load has finished', (tester) async {
      final gate = Completer<void>();
      final (:repository, guests: _) = await pumpOpen(
        tester,
        stored: const [],
        fetchGate: gate,
      );

      // Nothing loaded yet: an empty list says nothing about the event.
      expect(find.byType(EventDetailSheet), findsOneWidget);

      gate.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(repository.events, isEmpty);
      expect(find.byType(EventDetailSheet), findsNothing);
    });

    testWidgets('closes with a snack bar once a reload drops it', (
      tester,
    ) async {
      final (:repository, :guests) = await pumpOpen(tester);

      // Deleted by the organiser, or the user was uninvited.
      repository.events = const [];
      repository.changes.add(null);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(EventDetailSheet), findsNothing);
      expect(map(tester).selectedEvent, isNull);
      expect(find.text('Cet événement n’est plus disponible.'), findsOneWidget);
      // Closing the sheet stopped following its guest list.
      expect(guests.changesFor('created-id').hasListener, isFalse);
    });

    testWidgets('on another tab, the snack bar waits for the map', (
      tester,
    ) async {
      final tab = ValueNotifier(0);
      addTearDown(tab.dispose);
      final (:repository, guests: _) = await pumpOpen(tester, tab: tab);
      tab.value = 1;
      await tester.pump();

      repository.events = const [];
      repository.changes.add(null);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(EventDetailSheet, skipOffstage: false), findsNothing);
      expect(
        find.text('Cet événement n’est plus disponible.', skipOffstage: false),
        findsNothing,
      );

      tab.value = 0;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Cet événement n’est plus disponible.'), findsOneWidget);
    });
  });
}
