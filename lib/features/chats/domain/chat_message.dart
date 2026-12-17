/// One message of a conversation: text, a photo, or a photo with a caption.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.chatId,
    required this.senderId,
    required this.content,
    required this.sentAt,
    this.senderName = '',
    this.hasImage = false,
    this.imageUrl,
  });

  final String id;
  final String chatId;
  final String senderId;

  /// Display name of the sender; empty until their profile is known.
  final String senderName;

  /// The text, or the photo's caption; empty for a photo alone.
  final String content;
  final DateTime sentAt;

  /// True when the message carries a photo.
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
