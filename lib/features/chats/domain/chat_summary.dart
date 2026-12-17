/// What a conversation is attached to.
enum ChatKind { event, circle, friend }

/// The latest message of a conversation, as the Messages list previews it.
class ChatPreview {
  const ChatPreview({
    required this.content,
    required this.senderId,
    required this.senderName,
    required this.sentAt,
    this.isPhoto = false,
  });

  /// The text; empty for a photo sent alone.
  final String content;

  /// True when the message is a photo without text.
  final bool isPhoto;
  final String senderId;

  /// First name (or handle) of the sender; empty when unknown.
  final String senderName;

  final DateTime sentAt;
}

/// One row of the Messages list: a conversation the signed-in user takes
/// part in, with what the list shows about it.
class ChatSummary {
  const ChatSummary({
    required this.id,
    required this.kind,
    required this.targetId,
    this.title = '',
    this.emoji = '',
    this.scheduledAt,
    this.friendId,
    this.friendName = '',
    this.memberNames = const [],
    this.lastMessage,
    this.unreadCount = 0,
  });

  /// The chat's id.
  final String id;

  final ChatKind kind;

  /// The event, circle or friendship the chat belongs to.
  final String targetId;

  /// Event or circle name as stored; empty for a direct message and for a
  /// circle created before names were required.
  final String title;

  /// The event's emoji; empty for circles and friends.
  final String emoji;

  /// When the event starts; `null` for circles and friends.
  final DateTime? scheduledAt;

  /// The other person of a direct message.
  final String? friendId;

  /// Their display name ("Prénom Nom", or the handle).
  final String friendName;

  /// First names of the circle's other members.
  final List<String> memberNames;

  final ChatPreview? lastMessage;

  /// Messages from others since the user last opened the chat.
  final int unreadCount;

  /// The circle's id, for a circle chat.
  String? get circleId => kind == ChatKind.circle ? targetId : null;

  /// The event's id, for an event chat.
  String? get eventId => kind == ChatKind.event ? targetId : null;

  /// When something last happened in the chat, for ordering.
  DateTime? get lastActivity => lastMessage?.sentAt;

  /// The name shown for the conversation.
  ///
  /// An unnamed circle is shown by its members, like `Léa, Tom +3`.
  String get displayTitle {
    switch (kind) {
      case ChatKind.friend:
        return friendName.trim().isEmpty ? 'Ami' : friendName.trim();
      case ChatKind.event:
        return title.trim().isEmpty ? 'Événement' : title.trim();
      case ChatKind.circle:
        final name = title.trim();
        if (name.isNotEmpty) return name;
        if (memberNames.isEmpty) return 'Cercle sans nom';
        final shown = memberNames.take(2).join(', ');
        final rest = memberNames.length - 2;
        return rest > 0 ? '$shown +$rest' : shown;
    }
  }

  ChatSummary copyWith({int? unreadCount}) => ChatSummary(
    id: id,
    kind: kind,
    targetId: targetId,
    title: title,
    emoji: emoji,
    scheduledAt: scheduledAt,
    friendId: friendId,
    friendName: friendName,
    memberNames: memberNames,
    lastMessage: lastMessage,
    unreadCount: unreadCount ?? this.unreadCount,
  );
}
