import 'dart:async';

import '../../../../core/error/describe_error.dart';
import '../../../../core/logging/logs.dart';
import '../../../../core/state/base_controller.dart';
import '../domain/event.dart';
import '../domain/event_guest.dart';
import '../domain/event_guest_repository.dart';

/// Loads the guests and organiser for the event currently open in the detail
/// sheet.
///
/// One controller is shared by the app: [loadFor] replaces its contents when
/// the user taps a different pin. A monotonically increasing token discards a
/// slow response that lands after a newer event has already been requested.
///
/// While an event is loaded, the controller follows
/// [EventGuestRepository.watchChanges] for it and reloads [refreshDelay] after
/// a burst of changes, so answers and invitations from other people show up
/// in the open sheet. The sheet calls [stopFollowing] when it closes.
class EventGuestController extends BaseController {
  EventGuestController(
    this._repository, {
    this.refreshDelay = const Duration(milliseconds: 300),
  });

  final EventGuestRepository _repository;

  /// How long to wait after a realtime change before reloading.
  final Duration refreshDelay;

  EventGuestBook _book = const EventGuestBook();
  String? _eventId;
  String? _ownerId;
  int _loadToken = 0;

  /// The event [_changes] follows.
  String? _followedId;
  StreamSubscription<void>? _changes;
  Timer? _refresh;

  /// Whether realtime changes of the loaded event are being followed.
  bool get isFollowing => _changes != null;

  /// The event whose guest book is loaded, if any.
  String? get eventId => _eventId;

  /// Guests and organiser currently held.
  EventGuestBook get book => _book;

  /// The event's owner profile, when visible.
  EventPerson? get organizer => _book.organizer;

  /// Invitation rows joined with their profiles.
  List<EventGuest> get guests => _book.guests;

  /// Invited people other than the organiser.
  Iterable<EventGuest> get _invitees =>
      _book.guests.where((guest) => guest.person.id != _ownerId);

  /// People coming: the organiser, who always is, plus the guests who
  /// answered yes.
  int get attending =>
      (_ownerId == null ? 0 : 1) +
      _invitees.where((guest) => guest.accepted == true).length;

  /// Guests who have not answered yet.
  int get maybe => _invitees.where((guest) => guest.accepted == null).length;

  /// Guests who answered no.
  int get declined =>
      _invitees.where((guest) => guest.accepted == false).length;

  /// Whether an RSVP answer is being saved.
  bool get isResponding => _responding;
  bool _responding = false;

  /// [userId]'s answer to the loaded event; see [EventGuestBook.answerOf].
  bool? answerOf(String? userId) => _book.answerOf(userId);

  /// Loads the guest book for [event] and follows its changes.
  ///
  /// Clears the previous event's data as soon as a different event is opened,
  /// so the sheet never flashes the wrong names while the query runs.
  Future<void> loadFor(Event event) {
    if (_eventId != event.id) {
      _eventId = event.id;
      _book = const EventGuestBook();
    }
    _ownerId = event.ownerId;
    _follow(event.id);
    return _load(event.id, event.ownerId);
  }

  /// Reloads the open sheet's guest book in the background — after a
  /// realtime change, or when the app comes back to the foreground, where
  /// changes may have been missed.
  ///
  /// Does nothing once the sheet has closed ([isFollowing] is false) or while
  /// an answer or a removal is being saved, which reloads once it is done.
  /// The reload is quiet: no loading state, and a failure keeps the guests
  /// on screen rather than replacing them with an error. A success clears a
  /// previous load error.
  Future<void> refresh() async {
    final eventId = _eventId;
    final ownerId = _ownerId;
    if (!isFollowing || eventId == null || ownerId == null) return;
    if (_responding || _removing) return;
    _refresh?.cancel();
    // A load already running may have started before the change: replace it
    // with one that shows its progress like the load it supersedes.
    if (isLoading) return _load(eventId, ownerId);

    final token = ++_loadToken;
    try {
      final loaded = await _repository.fetchForEvent(eventId, ownerId: ownerId);
      if (token != _loadToken) return;
      _book = loaded;
      clearError();
      notifySafely();
    } on Object catch (error) {
      Logs.warning('Could not reload the guests of $eventId', error);
    }
  }

  /// Stops following the loaded event's changes, e.g. when the detail sheet
  /// closes. The guest book stays until [clear] or the next [loadFor].
  ///
  /// Never notifies, so it is safe to call from a widget's `dispose`.
  void stopFollowing() {
    _refresh?.cancel();
    _refresh = null;
    unawaited(_changes?.cancel());
    _changes = null;
    _followedId = null;
  }

  void _follow(String eventId) {
    if (_followedId == eventId && _changes != null) return;
    stopFollowing();
    _followedId = eventId;
    _changes = _repository
        .watchChanges(eventId)
        .listen(
          (_) => _scheduleRefresh(),
          // The guest list still works without realtime; it reloads on
          // resume, after the user's own changes and once the channel is
          // joined again.
          onError: (Object error) =>
              Logs.warning('Realtime unavailable for guests', error),
        );
  }

  void _scheduleRefresh() {
    _refresh?.cancel();
    _refresh = Timer(refreshDelay, () => unawaited(refresh()));
  }

  Future<void> _load(String eventId, String ownerId) {
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _repository.fetchForEvent(eventId, ownerId: ownerId);
      if (token != _loadToken) return;
      _book = loaded;
    });
  }

  /// Saves [userId]'s answer to the loaded event: [attending] `true` for
  /// « Je viens », `false` for « Absent ».
  ///
  /// The answer shows at once and is rolled back if the database refuses it;
  /// either way the guest book is reloaded afterwards, which is what brings in
  /// a circle member's new invitation row. Returns the French message of a
  /// refusal, or `null` on success. A failure is returned rather than left in
  /// [error], so the guest list stays on screen while the sheet shows it.
  Future<String?> respond({
    required String userId,
    required bool attending,
  }) async {
    final eventId = _eventId;
    final ownerId = _ownerId;
    if (eventId == null || ownerId == null || _responding) return null;

    final previous = _book;
    // Invalidates a load in flight, which would bring back the old answer.
    _loadToken++;
    _responding = true;
    _book = _book.withAnswer(userId, attending);
    notifySafely();

    String? failure;
    try {
      await _repository.respond(eventId, attending: attending);
    } on Object catch (error) {
      failure = describeError(error);
      if (_eventId == eventId) _book = previous;
    } finally {
      _responding = false;
      notifySafely();
    }

    if (_eventId == eventId) await _load(eventId, ownerId);
    return failure;
  }

  /// Whether an invitation removal is being saved.
  bool get isRemoving => _removing;
  bool _removing = false;

  /// Removes [userId]'s invitation from the loaded event and reloads the book.
  ///
  /// Returns the French message of a refusal, or `null` on success. Like
  /// [respond], a failure is returned rather than left in [error], so the
  /// guest list stays on screen while the sheet shows it.
  Future<String?> removeGuest(String userId) async {
    final eventId = _eventId;
    final ownerId = _ownerId;
    if (eventId == null || ownerId == null || _removing) return null;

    _removing = true;
    notifySafely();
    String? failure;
    try {
      await _repository.removeGuest(eventId, userId);
    } on Object catch (error) {
      failure = describeError(error);
    } finally {
      _removing = false;
      notifySafely();
    }

    if (failure == null && _eventId == eventId) {
      await _load(eventId, ownerId);
    }
    return failure;
  }

  /// Drops the loaded guest book and stops following its changes.
  void clear() {
    stopFollowing();
    _loadToken++;
    _eventId = null;
    _ownerId = null;
    _book = const EventGuestBook();
    notifySafely();
  }

  @override
  void dispose() {
    stopFollowing();
    super.dispose();
  }
}
