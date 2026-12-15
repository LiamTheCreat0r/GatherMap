import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/address_search.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';

Event _event({
  String location = 'Rooftop, Place du Capitole',
  DateTime? scheduledAt,
  double? latitude = 43.6045,
  double? longitude = 1.4442,
  String description = '',
}) => Event(
  id: 'evt-1',
  ownerId: 'owner-1',
  scheduledAt: scheduledAt ?? DateTime(DateTime.now().year + 1, 10, 25, 20),
  location: location,
  createdAt: DateTime(2026, 10, 1, 9),
  name: 'Rooftop Party',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: latitude,
  longitude: longitude,
  description: description,
);

/// Applies patches to one in-memory event and records them.
class _EditableEvents implements EventRepository {
  _EditableEvents({this.failure});

  Event stored = _event();
  final List<EventPatch> patches = [];

  /// When set, [update] throws it.
  final Object? failure;

  @override
  Future<Event?> update(String id, EventPatch patch) async {
    if (failure != null) throw failure!;
    patches.add(patch);
    final old = stored;
    stored = _event(
      location: patch.location ?? old.location,
      scheduledAt: patch.scheduledAt ?? old.scheduledAt,
      latitude: patch.latitude ?? old.latitude,
      longitude: patch.longitude ?? old.longitude,
      description: patch.description ?? old.description,
    );
    return stored;
  }

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async => [
    stored,
  ];

  @override
  Future<Event?> fetchById(String id) async => stored;

  @override
  Future<Event> create(NewEvent draft) => throw UnimplementedError();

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

/// Always suggests the same geocoded place.
class _OneAddress implements AddressSearch {
  static const suggestion = AddressSuggestion(
    placeName: 'Jardin des Plantes, Toulouse',
    latitude: 43.5928,
    longitude: 1.4508,
  );

  @override
  Future<List<AddressSuggestion>> search(String query, {int limit = 6}) async =>
      const [suggestion];
}

void main() {
  late _EditableEvents repository;

  Future<void> pumpSheet(
    WidgetTester tester, {
    String currentUserId = 'owner-1',
    Object? failure,
  }) async {
    repository = _EditableEvents(failure: failure);
    final events = EventController(repository);
    addTearDown(events.dispose);
    await events.fetch();
    final guests = EventGuestController(_NoGuests());
    addTearDown(guests.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: events),
          ChangeNotifierProvider.value(value: guests),
          Provider<AddressSearch>.value(value: _OneAddress()),
        ],
        child: MaterialApp(
          theme: AppThemes.darkTheme,
          home: Scaffold(
            body: EventDetailSheet(
              event: repository.stored,
              onClose: () {},
              currentUserId: currentUserId,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Expand, so the overview sections are on screen.
    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('only the organiser sees the edit affordances', (tester) async {
    await pumpSheet(tester, currentUserId: 'lea');

    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.byKey(const ValueKey('event-edit-location')));
    await tester.pumpAndSettle();
    expect(find.text('Modifier le lieu'), findsNothing);
  });

  testWidgets('the organiser writes the description', (tester) async {
    await pumpSheet(tester);
    expect(find.text('Ajoutez une description pour vos invités.'), findsOne);

    await tester.tap(find.byKey(const ValueKey('event-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('event-description-field')),
      '  Ramenez vos verres !  ',
    );
    await tester.tap(find.byKey(const ValueKey('event-description-save')));
    await tester.pumpAndSettle();

    expect(repository.patches.single.description, 'Ramenez vos verres !');
    expect(find.text('Ramenez vos verres !'), findsOneWidget);
  });

  testWidgets('a guest reads the description without editing it', (
    tester,
  ) async {
    await pumpSheet(tester, currentUserId: 'lea');

    expect(find.text('Aucune description pour cet événement.'), findsOne);
    await tester.tap(find.byKey(const ValueKey('event-edit-description')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('event-description-field')), findsNothing);
  });

  testWidgets('there is no visibility setting to edit', (tester) async {
    await pumpSheet(tester);

    expect(find.text('Visibilité'), findsNothing);
    expect(find.byKey(const ValueKey('event-edit-visibility')), findsNothing);
  });

  testWidgets('the organiser moves the event to a geocoded place', (
    tester,
  ) async {
    await pumpSheet(tester);

    await tester.tap(find.byKey(const ValueKey('event-edit-location')));
    await tester.pumpAndSettle();
    expect(find.text('Modifier le lieu'), findsOneWidget);
    // Nothing picked yet: free text cannot be saved.
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('event-location-save')),
          )
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Jardin',
    );
    // Past the field's lookup debounce.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_OneAddress.suggestion.placeName).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('event-location-save')));
    await tester.pumpAndSettle();

    final patch = repository.patches.single;
    expect(patch.location, 'Jardin des Plantes, Toulouse');
    expect(patch.latitude, 43.5928);
    expect(patch.longitude, 1.4508);
    expect(find.text('Jardin des Plantes, Toulouse'), findsWidgets);
  });

  testWidgets('the organiser reschedules the event', (tester) async {
    await pumpSheet(tester);
    final before = repository.stored.scheduledAt;

    await tester.tap(find.byKey(const ValueKey('event-edit-when')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // The time picker follows the date picker.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final scheduledAt = repository.patches.single.scheduledAt;
    expect(scheduledAt, isNotNull);
    // Keeping both pickers' initial values keeps the date and time.
    expect(scheduledAt, before);
  });

  testWidgets('a failed edit is explained', (tester) async {
    await pumpSheet(tester, failure: StateError('offline'));

    await tester.tap(find.byKey(const ValueKey('event-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('event-description-field')),
      'Ramenez vos verres !',
    );
    await tester.tap(find.byKey(const ValueKey('event-description-save')));
    await tester.pumpAndSettle();

    expect(find.textContaining('offline'), findsOneWidget);
    expect(find.text('Ajoutez une description pour vos invités.'), findsOne);
  });
}
