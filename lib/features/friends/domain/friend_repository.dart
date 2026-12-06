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
}
