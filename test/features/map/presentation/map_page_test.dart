import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';
import 'package:gathermap/features/map/presentation/map_page.dart';
import 'package:gathermap/features/map/presentation/widgets/map_widget.dart'
    as map_widget;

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
  Stream<List<Event>> watch() => const Stream.empty();
}

class _NoGuests implements EventGuestRepository {
  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async => const EventGuestBook();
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
  isPublic: false,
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
}
