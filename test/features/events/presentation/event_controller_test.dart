import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';

Event _event(String id, DateTime scheduledAt) => Event(
  id: id,
  ownerId: 'owner-1',
  scheduledAt: scheduledAt,
  location: 'Somewhere',
  createdAt: null,
  name: id,
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: null,
  longitude: null,
);

/// In-memory [EventRepository] so the controller can be driven without
/// Supabase. Only the behaviour each test exercises is implemented; the rest
/// records the call and returns a neutral value.
class _FakeEventRepository implements EventRepository {
  _FakeEventRepository({this.events = const [], this.failure});

  List<Event> events;

  /// When set, every call throws it instead of returning.
  final Object? failure;

  EventScope? lastScope;
  Event? created;
  String? deletedId;

  Future<T> _guard<T>(T Function() body) async {
    if (failure != null) throw failure!;
    return body();
  }

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async {
    fetchCount++;
    lastScope = scope;
    final snapshot = [...events];
    await fetchGate?.future;
    return _guard(() => snapshot);
  }

  @override
  Future<Event?> fetchById(String id) =>
      _guard(() => events.where((event) => event.id == id).firstOrNull);

  @override
  Future<Event> create(NewEvent draft) => _guard(() {
    final event = Event(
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
    created = event;
    return event;
  });

  @override
  Future<Event?> update(String id, EventPatch patch) => _guard(() {
    final existing = events.where((event) => event.id == id).firstOrNull;
    if (existing == null) return null;
    return Event(
      id: existing.id,
      ownerId: existing.ownerId,
      scheduledAt: patch.scheduledAt ?? existing.scheduledAt,
      location: patch.location ?? existing.location,
      createdAt: existing.createdAt,
      name: patch.name ?? existing.name,
      emojiIcon: patch.emojiIcon ?? existing.emojiIcon,
      color: patch.color ?? existing.color,
      latitude: existing.latitude,
      longitude: existing.longitude,
    );
  });

  @override
  Future<void> delete(String id) => _guard(() => deletedId = id);

  /// Fires a realtime signal; `changes.hasListener` tells whether the
  /// controller follows.
  final StreamController<void> changes = StreamController<void>.broadcast();
  int fetchCount = 0;

  /// Holds [fetch] until completed, to test a reload overtaken by a write.
  Completer<void>? fetchGate;

  /// Whose changes each [watchChanges] call followed.
  final List<String> watchedUserIds = [];

  @override
  Stream<void> watchChanges(String userId) {
    watchedUserIds.add(userId);
    return changes.stream;
  }
}

void main() {
  group('EventController.splitUpcoming', () {
    final now = DateTime(2026, 10, 15, 12);

    test('splits on [now] and sorts upcoming ascending, past descending', () {
      final events = [
        _event('in-two-days', now.add(const Duration(days: 2))),
        _event('three-days-ago', now.subtract(const Duration(days: 3))),
        _event('in-five-days', now.add(const Duration(days: 5))),
        _event('eight-days-ago', now.subtract(const Duration(days: 8))),
      ];

      final result = EventController.splitUpcoming(events, now: now);

      expect(result.upcoming.map((e) => e.id), ['in-two-days', 'in-five-days']);
      expect(result.past.map((e) => e.id), [
        'three-days-ago',
        'eight-days-ago',
      ]);
    });

    test('an event exactly at [now] counts as past', () {
      final result = EventController.splitUpcoming([
        _event('now', now),
      ], now: now);

      expect(result.upcoming, isEmpty);
      expect(result.past, hasLength(1));
    });

    test('upcomingAndPast reads the loaded list', () {
      final controller = EventController(_FakeEventRepository());
      addTearDown(controller.dispose);

      expect(controller.upcomingAndPast(now: now).upcoming, isEmpty);

      controller.events = [
        _event('in-two-days', now.add(const Duration(days: 2))),
      ];

      final result = controller.upcomingAndPast(now: now);
      expect(result.upcoming.map((e) => e.id), ['in-two-days']);
      expect(result.past, isEmpty);
    });
  });

  group('EventController over a repository', () {
    test('fetchUpcoming asks the repository for the upcoming scope', () async {
      final repository = _FakeEventRepository(
        events: [_event('a', DateTime(2026, 10, 20))],
      );
      final controller = EventController(repository);
      addTearDown(controller.dispose);

      await controller.fetchUpcoming();

      expect(repository.lastScope, EventScope.upcoming);
      expect(controller.events.map((e) => e.id), ['a']);
      expect(controller.status, ControllerStatus.ready);
    });

    test('create prepends the new event and selects it', () async {
      final repository = _FakeEventRepository(
        events: [_event('existing', DateTime(2026, 10, 20))],
      );
      final controller = EventController(repository);
      addTearDown(controller.dispose);
      await controller.fetch();

      final created = await controller.create(
        ownerId: 'owner-1',
        scheduledAt: DateTime(2026, 11, 1, 18),
        location: 'Somewhere',
        name: 'New event',
        emojiIcon: '🎉',
      );

      expect(created, isNotNull);
      expect(repository.created?.name, 'New event');
      expect(controller.events.first.id, 'created-id');
      expect(controller.events, hasLength(2));
      expect(controller.selected?.id, 'created-id');
    });

    test('events is the same instance until the list changes', () async {
      final repository = _FakeEventRepository(
        events: [_event('a', DateTime(2026, 10, 20))],
      );
      final controller = EventController(repository);
      addTearDown(controller.dispose);
      await controller.fetch();

      final first = controller.events;
      expect(identical(controller.events, first), isTrue);
      expect(
        () => first.add(_event('b', DateTime(2026, 10, 21))),
        throwsUnsupportedError,
      );

      await controller.remove('a');

      expect(identical(controller.events, first), isFalse);
      expect(controller.events, isEmpty);
    });

    test('a failing fetch records the error instead of throwing', () async {
      final controller = EventController(
        _FakeEventRepository(failure: StateError('offline')),
      );
      addTearDown(controller.dispose);

      await controller.fetch();

      expect(controller.status, ControllerStatus.error);
      expect(controller.error, contains('offline'));
      expect(controller.events, isEmpty);
    });

    test('remove deletes through the repository and drops the row', () async {
      final repository = _FakeEventRepository(
        events: [_event('gone', DateTime(2026, 10, 20))],
      );
      final controller = EventController(repository);
      addTearDown(controller.dispose);

      await controller.fetch();
      await controller.remove('gone');

      expect(repository.deletedId, 'gone');
      expect(controller.events, isEmpty);
    });

    test('syncSession clears events when the account changes', () async {
      final controller = EventController(
        _FakeEventRepository(events: [_event('mine', DateTime(2026, 10, 20))]),
      );
      addTearDown(controller.dispose);
      await controller.fetch();

      controller.syncSession('user-a');
      await Future<void>.delayed(Duration.zero);
      expect(controller.events, isEmpty);

      controller.events = [_event('a-only', DateTime(2026, 10, 20))];
      controller.syncSession('user-b');

      expect(controller.events, isEmpty);
    });

    test('syncSession clears events on sign-out', () async {
      final controller = EventController(
        _FakeEventRepository(events: [_event('mine', DateTime(2026, 10, 20))]),
      );
      addTearDown(controller.dispose);
      controller.syncSession('user-a');
      await controller.fetch();
      expect(controller.events, hasLength(1));

      controller.syncSession(null);

      expect(controller.events, isEmpty);
    });
  });

  group('EventController realtime', () {
    EventController controllerFor(
      _FakeEventRepository repository, {
      Duration refreshDelay = Duration.zero,
    }) {
      final controller = EventController(
        repository,
        refreshDelay: refreshDelay,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    test('a sign-in follows changes, a signed-out session does not', () async {
      final repository = _FakeEventRepository();
      final controller = controllerFor(repository);

      controller.syncSession(null);
      await _settle();
      expect(repository.changes.hasListener, isFalse);

      controller.syncSession('user-a');
      await _settle();
      expect(repository.changes.hasListener, isTrue);
      expect(repository.watchedUserIds, ['user-a']);
    });

    test('a change reloads the list', () async {
      final repository = _FakeEventRepository(
        events: [_event('a', DateTime(2026, 10, 20))],
      );
      final controller = controllerFor(repository);
      controller.syncSession('user-a');
      await _settle();
      await controller.fetch();

      repository.events = [
        ...repository.events,
        _event('invited', DateTime(2026, 10, 21)),
      ];
      repository.changes.add(null);
      await _settle();

      expect(controller.events.map((e) => e.id), ['a', 'invited']);
      expect(controller.hasLoaded, isTrue);
    });

    test('a burst of changes is folded into one reload', () async {
      final repository = _FakeEventRepository();
      final controller = controllerFor(
        repository,
        refreshDelay: const Duration(milliseconds: 20),
      );
      controller.syncSession('user-a');
      await _settle();

      for (var i = 0; i < 5; i++) {
        repository.changes.add(null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repository.fetchCount, 1);
    });

    test('a sign-out stops following and drops hasLoaded', () async {
      final repository = _FakeEventRepository(
        events: [_event('a', DateTime(2026, 10, 20))],
      );
      final controller = controllerFor(repository);
      controller.syncSession('user-a');
      await _settle();
      await controller.fetch();
      expect(controller.hasLoaded, isTrue);

      controller.syncSession(null);
      await _settle();

      expect(repository.changes.hasListener, isFalse);
      expect(controller.hasLoaded, isFalse);
      repository.changes.add(null);
      await _settle();
      expect(repository.fetchCount, 1);
    });

    test('an account change follows the new session only', () async {
      final repository = _FakeEventRepository();
      final controller = controllerFor(repository);
      controller.syncSession('user-a');
      await _settle();

      controller.syncSession('user-b');
      await _settle();
      repository.changes.add(null);
      await _settle();

      // One subscription, so one reload per signal.
      expect(repository.fetchCount, 1);
      expect(repository.watchedUserIds, ['user-a', 'user-b']);
    });

    test('a reload overtaken by a write does not undo it', () async {
      final repository = _FakeEventRepository(
        events: [_event('a', DateTime(2026, 10, 20))],
      );
      final controller = controllerFor(repository);
      controller.syncSession('user-a');
      await _settle();
      await controller.fetch();

      final gate = repository.fetchGate = Completer<void>();
      final reload = controller.fetch();
      repository.fetchGate = null;
      await controller.create(
        ownerId: 'owner-1',
        scheduledAt: DateTime(2026, 11, 1, 18),
        location: 'Somewhere',
        name: 'New event',
        emojiIcon: '🎉',
      );
      gate.complete();
      await reload;

      expect(controller.events.map((e) => e.id), ['created-id', 'a']);
    });

    test('refresh reloads only while someone is signed in', () async {
      final repository = _FakeEventRepository();
      final controller = controllerFor(repository);

      await controller.refresh();
      expect(repository.fetchCount, 0);

      controller.syncSession('user-a');
      await _settle();
      await controller.refresh();
      expect(repository.fetchCount, 1);
    });

    test('a realtime failure leaves the list usable', () async {
      final repository = _FakeEventRepository();
      final controller = controllerFor(repository);
      controller.syncSession('user-a');
      await _settle();

      repository.changes.addError(StateError('socket closed'));
      await _settle();

      expect(controller.hasError, isFalse);
    });
  });
}

/// Lets the microtask of `syncSession` and the reload it triggers finish.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
