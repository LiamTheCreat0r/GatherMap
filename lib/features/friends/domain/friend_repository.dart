import 'friendship.dart';
import 'person.dart';

/// How the friends feature finds people and manages the friend graph.
///
/// Declared in `domain/` so the presentation layer depends on this contract
/// rather than on the `friend`/`profiles` rows or Supabase types.
abstract interface class FriendRepository {
  /// People whose username, first name or last name contains [query],
  /// excluding [excludeId] (the signed-in user). At most [limit] results.
  Future<List<Person>> searchPeople(
    String query, {
    required String excludeId,
    int limit = 20,
  });

  /// Every row involving [userId], pending or accepted, newest first.
  Future<List<Friendship>> fetchFriendships(String userId);

  /// The people whose ids are in [ids], in no particular order.
  Future<List<Person>> fetchPeople(List<String> ids);

  /// Sends a pending request from [from] to [to].
  Future<Friendship> sendRequest({required String from, required String to});

  /// Accepts the pending request [friendshipId]; only its addressee can.
  Future<Friendship> accept(String friendshipId);

  /// Deletes [friendshipId]: declines, cancels or unfriends.
  Future<void> remove(String friendshipId);

  /// The people [userId] has blocked, most recent first.
  Future<List<String>> fetchBlockedIds(String userId);

  /// [from] blocks [target]. The database also deletes any request or
  /// friendship between them; blocking someone already blocked is a no-op.
  Future<void> block({required String from, required String target});

  /// [from] unblocks [target]. Nothing between them is restored.
  Future<void> unblock({required String from, required String target});

  /// Emits a bare signal whenever the user's friendships or blocks may have
  /// changed (a request sent, accepted, declined or cancelled, an unfriend, a
  /// block). Listeners reload; the realtime channel closes when the
  /// subscription is cancelled.
  Stream<void> watchChanges();
}
