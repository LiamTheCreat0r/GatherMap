import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../../core/logging/logs.dart';
import '../../../../core/state/base_controller.dart';
import '../domain/event.dart';
import '../domain/event_repository.dart';
import '../domain/event_schedule.dart' as schedule;

/// Presentation state for the events feature.
///
/// Owns the loaded list of [Event]s plus the detail row in [selected]. While
/// someone is signed in it follows [EventRepository.watchChanges] and reloads
/// the list [refreshDelay] after a burst of changes, like the Messages list.
/// All I/O goes through the injected [EventRepository], so this class never
/// imports Supabase and tests can drive it with a hand-written fake.
class EventController extends BaseController {
  EventController(
    this._repository, {
    this.refreshDelay = const Duration(milliseconds: 300),
  });

  final EventRepository _repository;

  /// How long to wait after a realtime change before reloading.
  final Duration refreshDelay;

  List<Event> _events = const [];
  Event? _selected;
  String? _sessionUserId;
  bool _hasLoaded = false;

  /// Bumped by every write and session change, so a reload that started
  /// before them cannot bring back the list they replaced.
  int _loadToken = 0;
  StreamSubscription<void>? _changes;
  Timer? _refresh;

  /// Whether the full list has been received since the session started, so
  /// an event missing from [events] is really gone (deleted, or no longer
  /// visible to the user) rather than not loaded yet.
  bool get hasLoaded => _hasLoaded;

  /// Points the controller at the signed-in user.
  ///
  /// Called from the provider scope on every auth change, i.e. during a
  /// build, so the list is cleared synchronously (a new account must never
  /// see the previous one's events) while the notification is deferred to a
  /// microtask, which also starts following the new user's changes. The
  /// Events tab and the map load the list on mount.
  void syncSession(String? userId) {
    if (userId == _sessionUserId) return;
    _sessionUserId = userId;
    _events = const [];
    _selected = null;
    _hasLoaded = false;
    _loadToken++;
    _stopFollowing();
    scheduleMicrotask(() {
      if (_sessionUserId != userId) return;
      clearError();
      notifySafely();
      if (userId != null) _follow(userId);
    });
  }

  /// Reloads the list when someone is signed in, e.g. when the app comes
  /// back to the foreground, where realtime changes may have been missed.
  Future<void> refresh() {
    if (_sessionUserId == null) return Future.value();
    _refresh?.cancel();
    return fetch();
  }

  void _follow(String userId) {
    _changes = _repository
        .watchChanges(userId)
        .listen(
          (_) => _scheduleRefresh(),
          // The list still works without realtime; it refreshes on pull, on
          // resume and once the channel is joined again.
          onError: (Object error) =>
              Logs.warning('Realtime unavailable for events', error),
        );
  }

  void _scheduleRefresh() {
    _refresh?.cancel();
    _refresh = Timer(refreshDelay, () => unawaited(fetch()));
  }

  void _stopFollowing() {
    _refresh?.cancel();
    _refresh = null;
    unawaited(_changes?.cancel());
    _changes = null;
  }

  @override
  void dispose() {
    _stopFollowing();
    super.dispose();
  }

  /// Read-only copy of [_events] handed out by [events], and the list it was
  /// made from. Rebuilt only once [_events] is replaced.
  List<Event> _eventsView = const [];
  List<Event> _eventsViewSource = const [];

  /// Events currently held by the controller, in no guaranteed order —
  /// sort them through [upcomingAndPast] or your own comparator.
  ///
  /// Returns the same instance until the list changes, so callers can detect
  /// a change with `identical` (the map does, to avoid re-uploading its pins
  /// on every rebuild).
  List<Event> get events {
    if (!identical(_eventsViewSource, _events)) {
      _eventsViewSource = _events;
      _eventsView = List.unmodifiable(_events);
    }
    return _eventsView;
  }

  /// The event loaded last by [fetchById], [create] or [update].
  Event? get selected => _selected;

  /// Loads every event the current RLS policies allow the client to see.
  ///
  /// A response overtaken by a write or a session change is dropped.
  Future<void> fetch() {
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _repository.fetch();
      if (token != _loadToken) return;
      _events = loaded;
      _hasLoaded = true;
    });
  }

  /// Loads events scheduled at or after now, soonest first.
  Future<void> fetchUpcoming() => _fetchPart(EventScope.upcoming);

  /// Loads events already in the past, most recent first.
  Future<void> fetchPast() => _fetchPart(EventScope.past);

  /// Loads a part of the events; [hasLoaded] stays false, since an event
  /// missing from the part may well still exist.
  Future<void> _fetchPart(EventScope scope) {
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _repository.fetch(scope: scope);
      if (token != _loadToken) return;
      _events = loaded;
      _hasLoaded = false;
    });
  }

  /// Loads one event into [selected] and returns it, or `null` when the id
  /// matches no row.
  Future<Event?> fetchById(String id) => runQuery<Event?>(() async {
    _selected = await _repository.fetchById(id);
    return _selected;
  });

  /// Inserts a new event, prepends it to [events] and returns it.
  Future<Event?> create({
    required String ownerId,
    required DateTime scheduledAt,
    required String location,
    required String name,
    required String emojiIcon,
    String? color,
    double? latitude,
    double? longitude,
  }) => runQuery<Event?>(() async {
    final created = await _repository.create(
      NewEvent(
        ownerId: ownerId,
        scheduledAt: scheduledAt,
        location: location,
        name: name,
        emojiIcon: emojiIcon,
        color: color,
        latitude: latitude,
        longitude: longitude,
      ),
    );
    _loadToken++;
    _events = [created, ..._events];
    _selected = created;
    return created;
  });

  /// Patches the event with [id]; omitted fields keep their stored value.
  ///
  /// Returns the updated row, or `null` when the id matches no row or the
  /// request failed.
  Future<Event?> update(
    String id, {
    DateTime? scheduledAt,
    String? location,
    String? name,
    String? emojiIcon,
    String? color,
    double? latitude,
    double? longitude,
    String? description,
  }) => runQuery<Event?>(() async {
    final updated = await _repository.update(
      id,
      EventPatch(
        scheduledAt: scheduledAt,
        location: location,
        name: name,
        emojiIcon: emojiIcon,
        color: color,
        latitude: latitude,
        longitude: longitude,
        description: description,
      ),
    );
    if (updated == null) return null;
    _loadToken++;
    _events = [for (final event in _events) event.id == id ? updated : event];
    if (_selected?.id == id) _selected = updated;
    return updated;
  });

  /// Deletes the event with [id] and drops it from the local state.
  Future<void> remove(String id) => runAction(() async {
    await _repository.delete(id);
    _loadToken++;
    _events = _events.where((event) => event.id != id).toList();
    if (_selected?.id == id) _selected = null;
  });

  /// Splits [events] into upcoming and past — the two sections of the Events
  /// tab. Delegates to the pure [schedule.splitUpcoming].
  static ({List<Event> upcoming, List<Event> past}) splitUpcoming(
    List<Event> events, {
    DateTime? now,
  }) => schedule.splitUpcoming(events, now: now);

  /// [splitUpcoming] applied to the loaded [events].
  ({List<Event> upcoming, List<Event> past}) upcomingAndPast({DateTime? now}) =>
      schedule.splitUpcoming(_events, now: now);

  /// Replaces the loaded list without a query.
  ///
  /// Lets a test drive [upcomingAndPast] without a repository; production code
  /// fills the list through [fetch], [fetchUpcoming], [fetchPast], [create]
  /// or [update].
  @visibleForTesting
  set events(List<Event> value) {
    _events = value;
    notifySafely();
  }
}
