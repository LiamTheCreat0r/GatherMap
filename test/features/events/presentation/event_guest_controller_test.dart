import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';

Event _event({String id = 'evt-1', String ownerId = 'owner-1'}) => Event(
  id: id,
  ownerId: ownerId,
  scheduledAt: DateTime.utc(2026, 10, 25, 20),
  location: 'Place du Capitole',
  createdAt: DateTime.utc(2026, 10, 1),
  name: 'Rooftop Party',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: 43.6045,
  longitude: 1.4442,
);

EventPerson _person(String name, {String? id}) => EventPerson(
  id: id ?? name.toLowerCase(),
  displayName: name,
  username: name.toLowerCase(),
);

EventGuestBook _book() => EventGuestBook(
  organizer: _person('Maya Chen', id: 'owner-1'),
  guests: [
    EventGuest(person: _person('Léa'), accepted: true),
    EventGuest(person: _person('Tom'), accepted: true),
    EventGuest(person: _person('Inès'), accepted: null),
    EventGuest(person: _person('Marc'), accepted: false),
  ],
);

/// Repository returning a guest book, with optional errors. A successful
/// [respond] records the answer of [viewer] in the book it serves next.
class _FakeGuestRepository implements EventGuestRepository {
  _FakeGuestRepository({
    this.book,
    this.error,
    this.respondError,
    this.removeError,
  });

  EventGuestBook? book;
  Object? error;
  Object? respondError;
  Object? removeError;
  final List<String> requestedEventIds = [];
  final List<(String, bool)> answers = [];
  final List<(String, String)> removals = [];

  /// Who [respond] answers for.
  String viewer = 'inès';

  /// Completes the pending [respond] when set; see the optimistic test.
  Completer<void>? respondGate;

  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async {
    requestedEventIds.add(eventId);
    if (error != null) throw error!;
    return book ?? const EventGuestBook();
  }

  @override
  Future<void> respond(String eventId, {required bool attending}) async {
    answers.add((eventId, attending));
    await respondGate?.future;
    if (respondError != null) throw respondError!;
    final current = book ?? const EventGuestBook();
    final known = current.guests.any((guest) => guest.person.id == viewer);
    book = known
        ? current.withAnswer(viewer, attending)
        : EventGuestBook(
            organizer: current.organizer,
            guests: [
              ...current.guests,
              EventGuest(
                person: _person(viewer, id: viewer),
                accepted: attending,
              ),
            ],
          );
  }

  @override
  Future<void> removeGuest(String eventId, String userId) async {
    removals.add((eventId, userId));
    if (removeError != null) throw removeError!;
    final current = book ?? const EventGuestBook();
    book = EventGuestBook(
      organizer: current.organizer,
      guests: [
        for (final guest in current.guests)
          if (guest.person.id != userId) guest,
      ],
    );
  }

  /// Realtime signals per event id; `hasListener` tells whether the
  /// controller follows that event.
  final Map<String, StreamController<void>> changes = {};

  StreamController<void> changesFor(String eventId) =>
      changes.putIfAbsent(eventId, StreamController<void>.broadcast);

  @override
  Stream<void> watchChanges(String eventId) => changesFor(eventId).stream;
}

/// Repository whose responses are completed manually, to test stale loads.
class _DeferredGuestRepository implements EventGuestRepository {
  final Map<String, Completer<EventGuestBook>> pending = {};

  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) {
    final completer = Completer<EventGuestBook>();
    pending[eventId] = completer;
    return completer.future;
  }

  @override
  Future<void> respond(String eventId, {required bool attending}) async {}

  @override
  Future<void> removeGuest(String eventId, String userId) async {}

  @override
  Stream<void> watchChanges(String eventId) => const Stream.empty();
}

void main() {
  test('counts attending, unanswered and declined guests', () async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await controller.loadFor(_event());

    // The organiser plus the two guests who said yes.
    expect(controller.attending, 3);
    expect(controller.maybe, 1);
    expect(controller.declined, 1);
    expect(controller.organizer?.displayName, 'Maya Chen');
    expect(controller.status, ControllerStatus.ready);
  });

  test('the organiser counts as coming before the guests load', () {
    final controller = EventGuestController(_DeferredGuestRepository());
    addTearDown(controller.dispose);

    controller.loadFor(_event());

    expect(controller.attending, 1);
  });

  test('an organiser with an invitation row is counted once', () async {
    final controller = EventGuestController(
      _FakeGuestRepository(
        book: EventGuestBook(
          organizer: _person('Maya Chen', id: 'owner-1'),
          guests: [
            EventGuest(
              person: _person('Maya Chen', id: 'owner-1'),
              accepted: false,
            ),
            EventGuest(person: _person('Léa'), accepted: true),
          ],
        ),
      ),
    );
    addTearDown(controller.dispose);

    await controller.loadFor(_event());

    expect(controller.attending, 2);
    expect(controller.declined, 0);
  });

  test('a failed load lands in status/error instead of throwing', () async {
    final controller = EventGuestController(
      _FakeGuestRepository(error: StateError('offline')),
    );
    addTearDown(controller.dispose);

    await controller.loadFor(_event());

    expect(controller.status, ControllerStatus.error);
    expect(controller.error, contains('offline'));
    expect(controller.guests, isEmpty);
  });

  test('a slow response cannot overwrite a newer event', () async {
    final repository = _DeferredGuestRepository();
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    final first = controller.loadFor(_event(id: 'evt-a'));
    final second = controller.loadFor(_event(id: 'evt-b'));

    repository.pending['evt-b']!.complete(
      EventGuestBook(
        guests: [EventGuest(person: _person('Nina'), accepted: true)],
      ),
    );
    await second;

    repository.pending['evt-a']!.complete(
      EventGuestBook(
        guests: [EventGuest(person: _person('Old Guest'), accepted: true)],
      ),
    );
    await first;

    expect(controller.eventId, 'evt-b');
    expect(controller.guests.single.person.displayName, 'Nina');
  });

  test('clear drops the loaded event', () async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await controller.loadFor(_event());
    controller.clear();

    expect(controller.eventId, isNull);
    expect(controller.guests, isEmpty);
    expect(controller.attending, 0);
  });

  group('respond', () {
    test('shows the answer at once, then saves and reloads it', () async {
      final repository = _FakeGuestRepository(book: _book())
        ..respondGate = Completer<void>();
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);
      await controller.loadFor(_event());
      expect(controller.answerOf('inès'), isNull);

      final pending = controller.respond(userId: 'inès', attending: true);

      expect(controller.isResponding, isTrue);
      expect(controller.answerOf('inès'), isTrue);
      expect(controller.attending, 4);

      repository.respondGate!.complete();
      expect(await pending, isNull);

      expect(controller.isResponding, isFalse);
      expect(repository.answers, [('evt-1', true)]);
      expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
      expect(controller.answerOf('inès'), isTrue);
      expect(controller.status, ControllerStatus.ready);
    });

    test('a refusal rolls back and returns its message', () async {
      final repository = _FakeGuestRepository(
        book: _book(),
        respondError: const RsvpException(RsvpErrorKind.started),
      );
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);
      await controller.loadFor(_event());

      final failure = await controller.respond(userId: 'léa', attending: false);

      expect(failure, 'L’événement a commencé : les réponses sont closes.');
      expect(controller.answerOf('léa'), isTrue);
      expect(controller.attending, 3);
      // The guest list stays on screen.
      expect(controller.hasError, isFalse);
    });

    test('a circle member joins the guest list with their answer', () async {
      final repository = _FakeGuestRepository(book: _book())..viewer = 'zoe';
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);
      await controller.loadFor(_event());
      expect(controller.guests.map((g) => g.person.id), isNot(contains('zoe')));

      await controller.respond(userId: 'zoe', attending: true);

      expect(controller.answerOf('zoe'), isTrue);
      expect(controller.attending, 4);
    });

    test('does nothing before an event is loaded', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);

      expect(await controller.respond(userId: 'inès', attending: true), isNull);
      expect(repository.answers, isEmpty);
    });

    test('a load in flight cannot bring the old answer back', () async {
      final deferred = _DeferredGuestRepository();
      final controller = EventGuestController(deferred);
      addTearDown(controller.dispose);

      final firstLoad = controller.loadFor(_event());
      final answering = controller.respond(userId: 'léa', attending: true);
      // The first load lands after the answer was sent: it is ignored.
      deferred.pending['evt-1']!.complete(_book().withAnswer('léa', false));
      await firstLoad;
      expect(controller.answerOf('léa'), isNot(isFalse));

      // The reload after the answer is the one that counts.
      await Future<void>.delayed(Duration.zero);
      deferred.pending['evt-1']!.complete(_book());
      await answering;
      expect(controller.answerOf('léa'), isTrue);
    });
  });

  group('removeGuest', () {
    test('removes the invitation and reloads the guest book', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);
      await controller.loadFor(_event());

      final failure = await controller.removeGuest('léa');

      expect(failure, isNull);
      expect(repository.removals, [('evt-1', 'léa')]);
      expect(
        controller.guests.map((guest) => guest.person.id),
        isNot(contains('léa')),
      );
      expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
      expect(controller.isRemoving, isFalse);
      expect(controller.hasError, isFalse);
    });

    test('a refusal returns its message and keeps the guest list', () async {
      final repository = _FakeGuestRepository(
        book: _book(),
        removeError: StateError('refusé'),
      );
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);
      await controller.loadFor(_event());

      final failure = await controller.removeGuest('léa');

      expect(failure, contains('refusé'));
      expect(controller.hasError, isFalse);
      expect(
        controller.guests.map((guest) => guest.person.id),
        contains('léa'),
      );
      expect(repository.requestedEventIds, ['evt-1']);
    });

    test('does nothing before an event is loaded', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = EventGuestController(repository);
      addTearDown(controller.dispose);

      expect(await controller.removeGuest('léa'), isNull);
      expect(repository.removals, isEmpty);
    });
  });

  group('realtime', () {
    EventGuestController controllerFor(_FakeGuestRepository repository) {
      final controller = EventGuestController(
        repository,
        refreshDelay: Duration.zero,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    test('loadFor follows the event and a change reloads it', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());
      expect(repository.changesFor('evt-1').hasListener, isTrue);
      expect(controller.isFollowing, isTrue);

      repository.book = _book().withAnswer('inès', true);
      repository.changesFor('evt-1').add(null);
      await _settle();

      expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
      expect(controller.answerOf('inès'), isTrue);
    });

    test('reloading the same event keeps one subscription', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());
      await controller.loadFor(_event());

      repository.changesFor('evt-1').add(null);
      await _settle();

      expect(repository.requestedEventIds, ['evt-1', 'evt-1', 'evt-1']);
    });

    test('opening another event follows that one instead', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());
      await controller.loadFor(_event(id: 'evt-2'));

      expect(repository.changesFor('evt-1').hasListener, isFalse);
      expect(repository.changesFor('evt-2').hasListener, isTrue);
    });

    test('stopFollowing and clear close the subscription', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());

      controller.stopFollowing();
      expect(repository.changesFor('evt-1').hasListener, isFalse);
      expect(controller.isFollowing, isFalse);
      // The guest book stays for the sheet that is closing.
      expect(controller.guests, isNotEmpty);

      await controller.loadFor(_event());
      expect(repository.changesFor('evt-1').hasListener, isTrue);
      controller.clear();
      expect(repository.changesFor('evt-1').hasListener, isFalse);
    });

    test('no reload while an answer is being saved', () async {
      final repository = _FakeGuestRepository(book: _book())
        ..respondGate = Completer<void>();
      final controller = controllerFor(repository);
      await controller.loadFor(_event());

      final pending = controller.respond(userId: 'inès', attending: true);
      repository.changesFor('evt-1').add(null);
      await _settle();
      expect(repository.requestedEventIds, ['evt-1']);
      expect(controller.answerOf('inès'), isTrue);

      repository.respondGate!.complete();
      await pending;
      expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
    });

    test('refresh reloads the loaded event, or nothing', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);

      await controller.refresh();
      expect(repository.requestedEventIds, isEmpty);

      await controller.loadFor(_event());
      await controller.refresh();
      expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
    });

    test('refresh does nothing once the sheet has closed', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());

      controller.stopFollowing();
      await controller.refresh();

      expect(repository.requestedEventIds, ['evt-1']);
    });

    test('refresh does nothing while an answer is being saved', () async {
      final repository = _FakeGuestRepository(book: _book())
        ..respondGate = Completer<void>();
      final controller = controllerFor(repository);
      await controller.loadFor(_event());

      final pending = controller.respond(userId: 'inès', attending: true);
      await controller.refresh();
      expect(repository.requestedEventIds, ['evt-1']);

      repository.respondGate!.complete();
      await pending;
    });

    test('a background reload shows no loading state', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());
      final statuses = <ControllerStatus>[];
      controller.addListener(() => statuses.add(controller.status));

      repository.book = _book().withAnswer('inès', true);
      repository.changesFor('evt-1').add(null);
      await _settle();

      expect(controller.answerOf('inès'), isTrue);
      expect(statuses, isNot(contains(ControllerStatus.loading)));
    });

    test('a failed background reload keeps the guests on screen', () async {
      final repository = _FakeGuestRepository(book: _book());
      final controller = controllerFor(repository);
      await controller.loadFor(_event());

      repository.error = StateError('offline');
      repository.changesFor('evt-1').add(null);
      await _settle();

      expect(controller.hasError, isFalse);
      expect(controller.guests, hasLength(4));
    });

    test('a successful background reload clears a load error', () async {
      final repository = _FakeGuestRepository(
        book: _book(),
        error: StateError('offline'),
      );
      final controller = controllerFor(repository);
      await controller.loadFor(_event());
      expect(controller.hasError, isTrue);

      repository.error = null;
      await controller.refresh();

      expect(controller.hasError, isFalse);
      expect(controller.guests, hasLength(4));
    });
  });
}

/// Lets a realtime signal's reload finish.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
