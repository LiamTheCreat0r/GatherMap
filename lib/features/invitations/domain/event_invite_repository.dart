import 'invite_options.dart';

/// How the invite page reads who can be invited and sends the invitations.
///
/// Declared in `domain/` so the page depends on this contract rather than on
/// the `friend`, `circle`, `event_invitation` or Supabase types.
abstract interface class EventInviteRepository {
  /// The friends and circles [userId] can invite to one of their events.
  ///
  /// Circles are the ones [userId] owns or belongs to.
  Future<InviteOptions> fetchOptions(String userId);

  /// Invites [friendIds] to [eventId], one invitation each, and shares the
  /// event with [circleIds]: every member of those circles can then see it.
  Future<void> invite({
    required String eventId,
    Set<String> friendIds = const {},
    Set<String> circleIds = const {},
  });

  /// The invitations and circle shares currently stored for [eventId].
  Future<InviteSelection> fetchSelection(String eventId);

  /// Moves [eventId] from [initial] to [next]: adds what was ticked and removes
  /// what was unticked, leaving the rest untouched.
  Future<void> updateSelection({
    required String eventId,
    required InviteSelection initial,
    required InviteSelection next,
  });
}
