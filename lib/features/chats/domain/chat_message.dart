/// What a message carries.
enum MessageKind {
  /// Plain text in [ChatMessage.content].
  text,

  /// A GIF at [ChatMessage.gifUrl]; no text.
  gif,

  /// A poll; [ChatMessage.content] is its question, the rest is a `Poll`
  /// keyed by the message id.
  poll,
}

/// One message of a conversation.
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
  });

  final String id;
  final String chatId;
  final String senderId;

  /// Display name of the sender; empty until their profile is known.
  final String senderName;

  /// The text, or a poll's question; empty for a GIF.
  final String content;
  final DateTime sentAt;

  final MessageKind kind;

  /// Where the GIF of a [MessageKind.gif] message is.
  final String? gifUrl;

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
