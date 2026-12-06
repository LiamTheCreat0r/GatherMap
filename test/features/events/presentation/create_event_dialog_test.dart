import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/events/domain/address_search.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/create_event_dialog.dart';

Session _session() => Session(
  accessToken: 'access-token',
  tokenType: 'bearer',
  refreshToken: 'refresh-token',
  expiresIn: 3600,
  user: User(
    id: 'owner-1',
    audience: 'authenticated',
    createdAt: DateTime(2026, 1, 1),
  ),
);

/// Records the draft the dialog submits and echoes it back as the new row.
class _RecordingEventRepository implements EventRepository {
  NewEvent? draft;

  @override
  Future<Event> create(NewEvent draft) async {
    this.draft = draft;
    return Event(
      id: 'created-id',
      ownerId: draft.ownerId,
      scheduledAt: draft.scheduledAt,
      location: draft.location,
      createdAt: null,
      name: draft.name,
      emojiIcon: draft.emojiIcon,
      color: draft.color ?? '#FF5A1F',
      isPublic: draft.isPublic,
      latitude: draft.latitude,
      longitude: draft.longitude,
    );
  }

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async =>
      const [];

  @override
  Future<Event?> fetchById(String id) async => null;

  @override
  Future<Event?> update(String id, EventPatch patch) async => null;

  @override
  Future<void> delete(String id) async {}

  @override
  Stream<List<Event>> watch() => const Stream.empty();
}

/// Never suggests anything, so the location is typed freely.
class _NoAddresses implements AddressSearch {
  @override
  Future<List<AddressSuggestion>> search(String query, {int limit = 6}) async =>
      const [];
}

void main() {
  late _RecordingEventRepository repository;
  Event? result;

  Future<void> openDialog(WidgetTester tester) async {
    repository = _RecordingEventRepository();
    result = null;
    final events = EventController(repository);
    addTearDown(events.dispose);
    final auth = AuthController()..setSessionForTest(_session());
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: events),
        ],
        child: MaterialApp(
          theme: AppThemes.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showCreateEventDialog(
                    context,
                    addressService: _NoAddresses(),
                  );
                },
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

  testWidgets('starts with the party emoji selected', (tester) async {
    await openDialog(tester);

    expect(find.text(defaultEventEmoji), findsOneWidget);
  });

  testWidgets('creates an event without picking an icon', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField).first, 'Apéro');
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    // Picking a date also sets the time, to the current one.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Place du Capitole');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();

    expect(repository.draft?.emojiIcon, defaultEventEmoji);
    expect(result?.id, 'created-id');
  });
}
