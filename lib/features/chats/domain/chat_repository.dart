import 'chat_image.dart';
import 'chat_message.dart';
import 'chat_summary.dart';

/// How the chats feature reads conversations and sends messages.
///
/// Declared in `domain/` so the presentation layer depends on this contract
/// rather than on the `chat`/`message` rows or Supabase types. Chats are never
/// created by the client: the database makes one per event, circle and
/// accepted friendship.
abstract interface class ChatRepository {
  /// Every conversation the signed-in user takes part in, except event chats
  /// whose event started on or before [eventsSince].
  Future<List<ChatSummary>> fetchSummaries({required DateTime eventsSince});

  /// Emits whenever something that may change [fetchSummaries] happened: a
  /// message, a chat appearing or going, a circle membership or name change.
  ///
  /// Cancelling the subscription closes the realtime channel.
  Stream<void> watchChanges();

  /// The chat of [eventId], or `null` when the user cannot see it.
  Future<String?> chatIdForEvent(String eventId);

  /// The messages of [chatId], oldest first, kept up to date.
  Stream<List<ChatMessage>> watchMessages(String chatId);

  /// Sends [content], [image] or both from [senderId] into [chatId]. The
  /// photo is uploaded first; it is removed again if the message is refused.
  Future<void> send({
    required String chatId,
    required String senderId,
    String? content,
    ChatImage? image,
  });

  /// Records that [userId] has read [chatId] up to now.
  Future<void> markRead({required String chatId, required String userId});
}
