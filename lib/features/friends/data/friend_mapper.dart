import '../../../models/friend.dart' as friend;
import '../../../models/profile.dart' as row;
import '../domain/friendship.dart';
import '../domain/person.dart';

/// The single bridge between `lib/models/` and the friends feature, so a
/// schema regen only ripples through this class.
class FriendMapper {
  const FriendMapper();

  Person toPerson(row.Profile source) => Person(
    id: source.id ?? '',
    username: source.username?.trim() ?? '',
    name: source.name,
    surname: source.surname,
    city: source.city ?? '',
  );

  /// `user_id_1` sent the request, `user_id_2` received it. Anything but
  /// `accepted` is treated as still pending.
  Friendship toFriendship(friend.Friend source) => Friendship(
    id: source.id ?? '',
    requesterId: source.userId1,
    addresseeId: source.userId2,
    status: source.status == 'accepted'
        ? FriendshipStatus.accepted
        : FriendshipStatus.pending,
    since: source.friendsSince,
  );
}
