import 'person.dart';

/// Where a `friend` row stands.
enum FriendshipStatus { pending, accepted }

/// One row of the friend graph: a request from [requesterId] to [addresseeId]
/// that becomes a friendship once accepted.
class Friendship {
  const Friendship({
    required this.id,
    required this.requesterId,
    required this.addresseeId,
    required this.status,
    this.since,
  });

  final String id;

  /// The person who sent the request.
  final String requesterId;

  /// The person who received it, and the only one who can accept it.
  final String addresseeId;

  final FriendshipStatus status;

  /// When the request was sent, or when it was accepted once it has been.
  final DateTime? since;

  bool get isPending => status == FriendshipStatus.pending;

  /// True when [userId] is one of the two people on the row.
  bool involves(String userId) =>
      requesterId == userId || addresseeId == userId;

  /// The other person on the row, seen from [userId].
  String otherThan(String userId) =>
      requesterId == userId ? addresseeId : requesterId;

  /// How the row reads from [userId]'s side.
  FriendRelation relationFor(String userId) {
    if (status == FriendshipStatus.accepted) return FriendRelation.friends;
    return requesterId == userId
        ? FriendRelation.requestSent
        : FriendRelation.requestReceived;
  }

  Friendship copyWith({FriendshipStatus? status, DateTime? since}) =>
      Friendship(
        id: id,
        requesterId: requesterId,
        addresseeId: addresseeId,
        status: status ?? this.status,
        since: since ?? this.since,
      );
}

/// The signed-in user's relation to someone else, which decides the action
/// offered next to their name.
enum FriendRelation {
  /// Nothing yet: "Ajouter".
  none,

  /// A request is waiting on them: "Demandé", which cancels it.
  requestSent,

  /// They asked first: "Accepter".
  requestReceived,

  /// Already friends.
  friends,

  /// The signed-in user blocked them: "Débloquer".
  blocked,
}

/// A friend-graph write the database refused for a reason the user can act
/// on. [toString] is the message, so `describeError` shows it as is.
class FriendshipException implements Exception {
  const FriendshipException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A pending request addressed to the signed-in user, with who sent it.
class FriendRequest {
  const FriendRequest({required this.friendship, required this.from});

  final Friendship friendship;
  final Person from;
}
