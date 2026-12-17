/// Where tapping a push notification takes the user.
sealed class PushTarget {
  const PushTarget();
}

/// An event invitation: the event's sheet on the map.
final class OpenEvent extends PushTarget {
  const OpenEvent(this.eventId);

  final String eventId;

  @override
  bool operator ==(Object other) =>
      other is OpenEvent && other.eventId == eventId;

  @override
  int get hashCode => eventId.hashCode;

  @override
  String toString() => 'OpenEvent($eventId)';
}

/// A friend request or an accepted one: the account page, where the incoming
/// requests and the friends are listed.
final class OpenFriends extends PushTarget {
  const OpenFriends();

  @override
  bool operator ==(Object other) => other is OpenFriends;

  @override
  int get hashCode => (OpenFriends).hashCode;

  @override
  String toString() => 'OpenFriends()';
}

/// What the notification is about, as `data.type` names it. Kept in step with
/// the `notification.kind` check in
/// `supabase/migrations/20261217180000_push_notifications.sql`.
enum PushKind {
  eventInvitation('event_invitation'),
  friendRequest('friend_request'),
  friendAccepted('friend_accepted');

  const PushKind(this.wireName);

  final String wireName;

  static PushKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wireName == value) return kind;
    }
    return null;
  }
}

/// A push notification the app received or the user tapped.
class PushMessage {
  const PushMessage({
    required this.kind,
    required this.target,
    required this.recipientId,
    this.title,
    this.body,
  });

  final PushKind kind;
  final PushTarget target;

  /// The account it was sent to. A device can switch accounts, so a
  /// notification for someone else is ignored.
  final String recipientId;

  final String? title;
  final String? body;

  /// Reads the FCM data payload the `send-push` function sends:
  /// `type`, `recipient_id` and, for invitations, `event_id`.
  ///
  /// Returns `null` for anything else (another kind, a missing field), so an
  /// unknown notification is shown by the system but does nothing when tapped.
  static PushMessage? fromData(
    Map<String, Object?> data, {
    String? title,
    String? body,
  }) {
    final kind = PushKind.fromWire(data['type']);
    final recipient = data['recipient_id'];
    if (kind == null || recipient is! String || recipient.isEmpty) {
      return null;
    }

    final PushTarget target;
    switch (kind) {
      case PushKind.eventInvitation:
        final eventId = data['event_id'];
        if (eventId is! String || eventId.isEmpty) return null;
        target = OpenEvent(eventId);
      case PushKind.friendRequest || PushKind.friendAccepted:
        target = const OpenFriends();
    }

    return PushMessage(
      kind: kind,
      target: target,
      recipientId: recipient,
      title: title,
      body: body,
    );
  }

  /// True when it was sent to [userId].
  bool isFor(String? userId) => userId != null && recipientId == userId;
}
