import 'circle.dart';

/// How the circles feature creates and manages circles.
///
/// Declared in `domain/` so the presentation layer depends on this contract
/// rather than on the `circle`/`circle_member` rows or Supabase types. The
/// database adds the owner as a member and creates the circle's chat.
abstract interface class CircleRepository {
  /// [userId]'s accepted friends, sorted by name: who can be added.
  Future<List<CirclePerson>> fetchFriends(String userId);

  /// Creates a circle named [name] owned by [ownerId] with [memberIds] in it,
  /// and returns its id. Nothing is left behind when adding a member fails.
  Future<String> create({
    required String ownerId,
    required String name,
    Set<String> memberIds = const {},
  });

  /// The circle [circleId] with its members, or `null` when the user can no
  /// longer see it.
  Future<CircleDetails?> fetch(String circleId);

  /// Renames [circleId]; only its owner can.
  Future<void> rename(String circleId, String name);

  /// Deletes [circleId] with its conversation; only its owner can.
  Future<void> delete(String circleId);

  /// Adds [userIds] (the owner's friends) to [circleId].
  Future<void> addMembers(String circleId, Set<String> userIds);

  /// Removes [userId] from [circleId]: the owner removing someone, or a
  /// member leaving.
  Future<void> removeMember(String circleId, String userId);
}
