/// What a message carries.
enum MessageKind {
  /// Text in [ChatMessage.content], a photo, or a photo with a caption.
  text,

  /// A GIF at [ChatMessage.gifUrl]; no text.
  gif,

  /// A poll; [ChatMessage.content] is its question, the rest is a `Poll`
  /// keyed by the message id.
  poll,
}

/// One message of a conversation: text, a photo (with or without a
/// caption), a GIF or a poll.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.chatId,
    required this.senderId,
    required this.content,
    required this.sentAt,
    this.senderName = '',
    this.kind = MessageKind.text,
    this.gifUrl,
    this.hasImage = false,
    this.imageUrl,
  });

  final String id;
  final String chatId;
  final String senderId;

  /// Display name of the sender; empty until their profile is known.
  final String senderName;

  /// The text, a photo's caption or a poll's question; empty for a GIF or a
  /// photo alone.
  final String content;
  final DateTime sentAt;

  final MessageKind kind;

  /// Where the GIF of a [MessageKind.gif] message is.
  final String? gifUrl;

  /// True when a [MessageKind.text] message carries a photo.
  final bool hasImage;

  /// Where the photo can be loaded from; `null` while it is not available
  /// (not signed yet, or no photo).
  final String? imageUrl;

  /// True when [userId] wrote it.
  bool isFrom(String? userId) => userId != null && senderId == userId;
}

/// A chat write the database refused for a reason the user can act on.
/// [toString] is the message, so `describeError` shows it as is.
class ChatException implements Exception {
  const ChatException(this.message);

  final String message;

  @override
  String toString() => message;
}
