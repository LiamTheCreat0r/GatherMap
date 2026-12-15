import 'event_guest.dart';

/// How the event detail sheet reads guests and the organiser.
///
/// Declared in `domain/` so the presentation layer depends on this contract
/// rather than on the `event_invitation`, `user` or Supabase types.
abstract interface class EventGuestRepository {
  /// Loads the invitation rows for [eventId] and the profiles they reference.
  ///
  /// [ownerId] is looked up in the same pass so the sheet can show the
  /// organiser without a second round trip.
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  });

  /// Records the signed-in user's answer to [eventId]: [attending] `true` for
  /// « Je viens », `false` for « Absent ». Creates their invitation when they
  /// see the event through a circle and have none yet.
  ///
  /// Throws [RsvpException] when the database refuses the answer.
  Future<void> respond(String eventId, {required bool attending});

  /// Removes [userId]'s invitation from [eventId].
  ///
  /// The database only lets the event's organiser delete someone else's row.
  Future<void> removeGuest(String eventId, String userId);

  /// Emits a bare signal whenever [eventId]'s guest book may have changed (an
  /// invitation added, answered or removed). Listeners reload through
  /// [fetchForEvent]; the realtime channel closes when the subscription is
  /// cancelled.
  Stream<void> watchChanges(String eventId);
}
