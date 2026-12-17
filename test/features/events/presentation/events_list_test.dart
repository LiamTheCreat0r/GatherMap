import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/widgets/avatar_row.dart';
import 'package:gathermap/core/widgets/loading_dots.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_category.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/event_type_filter.dart';
import 'package:gathermap/features/events/presentation/events_list.dart';

Event _event(
  String id,
  DateTime scheduledAt, {
  String location = 'Bar',
  String emoji = '',
}) => Event(
  id: id,
  ownerId: 'owner-1',
  attendeeNames: const ['Ana Ruiz', 'Max Roy'],
  scheduledAt: scheduledAt,
  location: location,
  createdAt: null,
  name: id,
  emojiIcon: emoji,
  color: '#FF5A1F',
  latitude: null,
  longitude: null,
);

/// In-memory [EventRepository]: [fetch] returns [events], or throws [failure]
/// when set, or waits on [gate] when set.
class _FakeEventRepository implements EventRepository {
  _FakeEventRepository({this.events = const [], this.failure});

  List<Event> events;
  Object? failure;
  Completer<void>? gate;
  final List<EventScope> scopes = [];

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async {
    scopes.add(scope);
    await gate?.future;
    if (failure != null) throw failure!;
    return events;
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

Widget _harness(
  EventController controller, {
  ValueChanged<Event>? onEventTap,
  EventTypeFilter? filter,
}) {
  final app = MaterialApp(
    theme: AppThemes.lightTheme,
    home: EventsList(onEventTap: onEventTap),
  );
  return ChangeNotifierProvider<EventController>.value(
    value: controller,
    child: filter == null
        ? app
        : ChangeNotifierProvider<EventTypeFilter>.value(
            value: filter,
            child: app,
          ),
  );
}

/// Vertical position of the row whose title is [name].
double _top(WidgetTester tester, String name) =>
    tester.getTopLeft(find.text(name)).dy;

void main() {
  final now = DateTime.now();

  testWidgets('loads every event once and splits upcoming from past', (
    tester,
  ) async {
    final repository = _FakeEventRepository(
      events: [
        _event('Past far', now.subtract(const Duration(days: 20))),
        _event('Soon', now.add(const Duration(days: 1))),
        _event('Past near', now.subtract(const Duration(days: 2))),
        _event('Later', now.add(const Duration(days: 10))),
      ],
    );
    final controller = EventController(repository);

    await tester.pumpWidget(_harness(controller));
    await tester.pumpAndSettle();

    // One unscoped query: past events must be in the shared list too.
    expect(repository.scopes, [EventScope.all]);

    expect(find.text('À VENIR'), findsOneWidget);
    expect(find.text('PASSÉS'), findsOneWidget);

    // Upcoming soonest first, then past most recent first.
    final order = ['Soon', 'Later', 'Past near', 'Past far'];
    for (var i = 1; i < order.length; i++) {
      expect(
        _top(tester, order[i - 1]),
        lessThan(_top(tester, order[i])),
        reason: '${order[i - 1]} should sit above ${order[i]}',
      );
    }
    expect(_top(tester, 'À VENIR'), lessThan(_top(tester, 'Soon')));
    expect(_top(tester, 'Later'), lessThan(_top(tester, 'PASSÉS')));
    expect(_top(tester, 'PASSÉS'), lessThan(_top(tester, 'Past near')));
  });

  testWidgets('the header filter keeps only the picked event types', (
    tester,
  ) async {
    final controller = EventController(
      _FakeEventRepository(
        events: [
          _event('Apéro', now.add(const Duration(days: 1)), emoji: '🍻'),
          _event('Match', now.add(const Duration(days: 2)), emoji: '⚽'),
          _event('Foot', now.subtract(const Duration(days: 2)), emoji: '⚽'),
        ],
      ),
    );
    final filter = EventTypeFilter();

    await tester.pumpWidget(_harness(controller, filter: filter));
    await tester.pumpAndSettle();
    expect(find.text('🍻 Apéro'), findsOneWidget);

    await tester.tap(find.byTooltip('Filtrer par type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('⚽ Sport'));
    await tester.pumpAndSettle();

    expect(filter.selected, {EventCategory.sport});
    expect(find.text('🍻 Apéro'), findsNothing);
    expect(find.text('⚽ Match'), findsOneWidget);
    expect(find.text('⚽ Foot'), findsOneWidget);
    // The badge counts the picked types.
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('1')),
      findsOneWidget,
    );

    // « Tout afficher » in the sheet clears it.
    await tester.tap(find.widgetWithText(TextButton, 'Tout afficher'));
    await tester.pumpAndSettle();
    expect(filter.isActive, isFalse);
    expect(find.text('🍻 Apéro'), findsOneWidget);
  });

  testWidgets('a filter hiding every event offers to show them all', (
    tester,
  ) async {
    final controller = EventController(
      _FakeEventRepository(
        events: [
          _event('Apéro', now.add(const Duration(days: 1)), emoji: '🍻'),
        ],
      ),
    );
    final filter = EventTypeFilter()..toggle(EventCategory.music);

    await tester.pumpWidget(_harness(controller, filter: filter));
    await tester.pumpAndSettle();

    expect(find.text('Aucun événement de ce type'), findsOneWidget);
    expect(find.text('Aucun événement'), findsNothing);

    await tester.tap(find.text('Tout afficher'));
    await tester.pumpAndSettle();
    expect(find.text('🍻 Apéro'), findsOneWidget);
  });

  testWidgets('a row shows the local start time, location and avatars', (
    tester,
  ) async {
    final start = DateTime(now.year + 1, 3, 14, 18, 30);
    final controller = EventController(
      _FakeEventRepository(
        events: [_event('Apéro', start.toUtc(), location: 'Café de la Gare')],
      ),
    );

    await tester.pumpWidget(_harness(controller));
    await tester.pumpAndSettle();

    expect(find.text('18h30 · Café de la Gare'), findsOneWidget);
    expect(find.text('MARS'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(tester.widget<AvatarRow>(find.byType(AvatarRow)).names, [
      'Ana Ruiz',
      'Max Roy',
    ]);
  });

  testWidgets('tapping a row reports that event, upcoming or past', (
    tester,
  ) async {
    final soon = _event('Soon', now.add(const Duration(days: 1)));
    final before = _event('Before', now.subtract(const Duration(days: 1)));
    final tapped = <Event>[];
    final controller = EventController(
      _FakeEventRepository(events: [soon, before]),
    );

    await tester.pumpWidget(_harness(controller, onEventTap: tapped.add));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Soon'));
    await tester.tap(find.text('Before'));

    expect(tapped, [soon, before]);
  });

  testWidgets('shows the loader until the first load lands', (tester) async {
    final repository = _FakeEventRepository(
      events: [_event('Soon', now.add(const Duration(days: 1)))],
    )..gate = Completer<void>();
    final controller = EventController(repository);

    await tester.pumpWidget(_harness(controller));
    await tester.pump();

    expect(find.byType(LoadingDots), findsOneWidget);
    expect(find.text('Soon'), findsNothing);

    repository.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(LoadingDots), findsNothing);
    expect(find.text('Soon'), findsOneWidget);
  });

  testWidgets('shows the empty state when there are no events', (tester) async {
    final controller = EventController(_FakeEventRepository());

    await tester.pumpWidget(_harness(controller));
    await tester.pumpAndSettle();

    expect(find.text('Aucun événement'), findsOneWidget);
    expect(find.text('À VENIR'), findsNothing);
    expect(find.text('PASSÉS'), findsNothing);
  });

  testWidgets('a failed load can be retried', (tester) async {
    final repository = _FakeEventRepository(
      events: [_event('Soon', now.add(const Duration(days: 1)))],
      failure: Exception('offline'),
    );
    final controller = EventController(repository);

    await tester.pumpWidget(_harness(controller));
    await tester.pumpAndSettle();

    expect(find.text('Impossible de charger les événements'), findsOneWidget);
    expect(find.text('Soon'), findsNothing);

    repository.failure = null;
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();

    expect(repository.scopes, hasLength(2));
    expect(find.text('Impossible de charger les événements'), findsNothing);
    expect(find.text('Soon'), findsOneWidget);
  });

  testWidgets('a failed refresh keeps the rows already shown', (tester) async {
    final repository = _FakeEventRepository(
      events: [_event('Soon', now.add(const Duration(days: 1)))],
    );
    final controller = EventController(repository);

    await tester.pumpWidget(_harness(controller));
    await tester.pumpAndSettle();

    repository.failure = Exception('offline');
    await controller.fetch();
    await tester.pumpAndSettle();

    expect(find.text('Soon'), findsOneWidget);
    expect(find.text('Impossible de charger les événements'), findsNothing);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });
}
