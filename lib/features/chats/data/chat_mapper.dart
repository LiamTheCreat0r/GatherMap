import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/chat_message.dart';
import '../domain/chat_summary.dart';

/// Table, column and function names of the chat schema
/// (`supabase/migrations/20261211090000_circles_and_chat.sql`).
///
/// The data layer reads these tables as raw maps, so it does not depend on
/// the generated `Chat` row (which still has the old `friend_id` until the
/// next Supadart run).
abstract final class ChatColumns {
  static const chatTable = 'chat';
  static const messageTable = 'message';
  static const readTable = 'chat_read';
  static const circleTable = 'circle';
  static const circleMemberTable = 'circle_member';
  static const summariesFunction = 'chat_summaries';

  static const id = 'id';
  static const chatId = 'chat_id';
  static const eventId = 'event_id';
  static const userId = 'user_id';
  static const senderId = 'sender_id';
  static const content = 'content';
  static const createdAt = 'created_at';
  static const lastReadAt = 'last_read_at';

  // chat_summaries() output.
  static const kind = 'kind';
  static const targetId = 'target_id';
  static const title = 'title';
  static const emoji = 'emoji';
  static const scheduledAt = 'scheduled_at';
  static const friendId = 'friend_id';
  static const friendName = 'friend_name';
  static const friendSurname = 'friend_surname';
  static const friendUsername = 'friend_username';
  static const memberNames = 'member_names';
  static const lastMessage = 'last_message';
  static const lastSenderId = 'last_sender_id';
  static const lastSenderName = 'last_sender_name';
  static const lastMessageAt = 'last_message_at';
  static const unreadCount = 'unread_count';

  static const eventSince = 'event_since';
}

/// The single bridge between chat rows and the domain.
class ChatMapper {
  const ChatMapper();

  /// One row of `chat_summaries()`.
  ChatSummary toSummary(Map<String, dynamic> data) {
    final lastAt = _date(data[ChatColumns.lastMessageAt]);
    final lastContent = data[ChatColumns.lastMessage] as String?;
    return ChatSummary(
      id: data[ChatColumns.chatId] as String? ?? '',
      kind: switch (data[ChatColumns.kind]) {
        'event' => ChatKind.event,
        'circle' => ChatKind.circle,
        _ => ChatKind.friend,
      },
      targetId: data[ChatColumns.targetId] as String? ?? '',
      title: data[ChatColumns.title] as String? ?? '',
      emoji: data[ChatColumns.emoji] as String? ?? '',
      scheduledAt: _date(data[ChatColumns.scheduledAt]),
      friendId: data[ChatColumns.friendId] as String?,
      friendName: displayName(
        name: data[ChatColumns.friendName] as String?,
        surname: data[ChatColumns.friendSurname] as String?,
        username: data[ChatColumns.friendUsername] as String?,
      ),
      memberNames: [
        for (final name in data[ChatColumns.memberNames] as List? ?? const [])
          if (name is String && name.trim().isNotEmpty) name.trim(),
      ],
      lastMessage: lastAt == null || lastContent == null
          ? null
          : ChatPreview(
              content: lastContent,
              senderId: data[ChatColumns.lastSenderId] as String? ?? '',
              senderName:
                  (data[ChatColumns.lastSenderName] as String?)?.trim() ?? '',
              sentAt: lastAt,
            ),
      unreadCount: switch (data[ChatColumns.unreadCount]) {
        final int count => count,
        final num count => count.toInt(),
        final String count => int.tryParse(count) ?? 0,
        _ => 0,
      },
    );
  }

  /// One `message` row; [names] maps sender ids to display names.
  ChatMessage toMessage(
    Map<String, dynamic> data, {
    Map<String, String> names = const {},
  }) {
    final senderId = data[ChatColumns.senderId] as String? ?? '';
    return ChatMessage(
      id: data[ChatColumns.id] as String? ?? '',
      chatId: data[ChatColumns.chatId] as String? ?? '',
      senderId: senderId,
      senderName: names[senderId] ?? '',
      content: data[ChatColumns.content] as String? ?? '',
      sentAt: _date(data[ChatColumns.createdAt]) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMessageInsert({
    required String chatId,
    required String senderId,
    required String content,
  }) => {
    ChatColumns.chatId: chatId,
    ChatColumns.senderId: senderId,
    ChatColumns.content: content,
  };

  /// "Prénom Nom", falling back to the handle, then to an empty string.
  String displayName({String? name, String? surname, String? username}) {
    final full = [
      name,
      surname,
    ].whereType<String>().map((p) => p.trim()).where((p) => p.isNotEmpty);
    if (full.isNotEmpty) return full.join(' ');
    return username?.trim() ?? '';
  }

  /// Turns a server refusal into a [ChatException]; anything else is
  /// returned unchanged for `describeError`.
  Object mapError(Object error) {
    if (error is! PostgrestApiException) return error;
    return switch (error.errorCode) {
      '42501' => const ChatException(
        'Vous ne participez plus à cette conversation.',
      ),
      '23514' => const ChatException(
        'Le message doit faire entre 1 et 2000 caractères.',
      ),
      'PGRST202' => const ChatException(
        'La messagerie n’est pas encore disponible sur le serveur.',
      ),
      _ => error,
    };
  }

  static DateTime? _date(Object? value) => switch (value) {
    final DateTime date => date.toLocal(),
    final String text => DateTime.tryParse(text)?.toLocal(),
    _ => null,
  };
}
