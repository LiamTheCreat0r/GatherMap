import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/chat_message.dart';
import '../domain/chat_summary.dart';
import '../domain/gif.dart';
import '../domain/poll.dart';

/// Table, column and function names of the chat schema
/// (`supabase/migrations/20261211090000_circles_and_chat.sql`, polls and
/// GIFs in `20261216120000_chat_polls_and_gifs.sql`).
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
  static const messageKind = 'kind';
  static const image = 'image';

  // Polls.
  static const pollTable = 'poll';
  static const pollOptionTable = 'poll_option';
  static const pollVoteTable = 'poll_vote';
  static const createPollFunction = 'create_poll';
  static const votePollFunction = 'vote_poll';
  static const closePollFunction = 'close_poll';
  static const messageId = 'message_id';
  static const authorId = 'author_id';
  static const question = 'question';
  static const allowsMultiple = 'allows_multiple';
  static const closedAt = 'closed_at';
  static const pollId = 'poll_id';
  static const optionId = 'option_id';
  static const position = 'position';
  static const label = 'label';
  static const targetChat = 'target_chat';
  static const targetPoll = 'target_poll';
  static const options = 'options';
  static const choices = 'choices';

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
    final image = data[ChatColumns.image] as String?;
    final kind = switch (data[ChatColumns.messageKind]) {
      'gif' when image != null && GifRules.isDisplayableUrl(image) =>
        MessageKind.gif,
      'poll' => MessageKind.poll,
      _ => MessageKind.text,
    };
    return ChatMessage(
      id: data[ChatColumns.id] as String? ?? '',
      chatId: data[ChatColumns.chatId] as String? ?? '',
      senderId: senderId,
      senderName: names[senderId] ?? '',
      content: data[ChatColumns.content] as String? ?? '',
      sentAt: _date(data[ChatColumns.createdAt]) ?? DateTime.now(),
      kind: kind,
      gifUrl: kind == MessageKind.gif ? image : null,
    );
  }

  Map<String, dynamic> toGifInsert({
    required String chatId,
    required String senderId,
    required Gif gif,
  }) => {
    ChatColumns.chatId: chatId,
    ChatColumns.senderId: senderId,
    ChatColumns.messageKind: 'gif',
    ChatColumns.image: gif.url,
  };

  /// The polls of one chat from its `poll`, `poll_option` and `poll_vote`
  /// rows. Options and votes of an unknown poll are ignored.
  List<Poll> toPolls({
    required List<Map<String, dynamic>> polls,
    required List<Map<String, dynamic>> options,
    required List<Map<String, dynamic>> votes,
  }) {
    final optionsByPoll = <String, List<Map<String, dynamic>>>{};
    for (final option in options) {
      final pollId = option[ChatColumns.pollId];
      if (pollId is String) {
        optionsByPoll.putIfAbsent(pollId, () => []).add(option);
      }
    }
    for (final list in optionsByPoll.values) {
      list.sort(
        (a, b) => _int(
          a[ChatColumns.position],
        ).compareTo(_int(b[ChatColumns.position])),
      );
    }
    final votesByOption = <String, Set<String>>{};
    for (final vote in votes) {
      final optionId = vote[ChatColumns.optionId];
      final userId = vote[ChatColumns.userId];
      if (optionId is String && userId is String) {
        votesByOption.putIfAbsent(optionId, () => {}).add(userId);
      }
    }

    return [
      for (final data in polls)
        if (data[ChatColumns.id] case final String id)
          Poll(
            id: id,
            messageId: data[ChatColumns.messageId] as String? ?? '',
            chatId: data[ChatColumns.chatId] as String? ?? '',
            authorId: data[ChatColumns.authorId] as String? ?? '',
            question: data[ChatColumns.question] as String? ?? '',
            allowsMultiple: data[ChatColumns.allowsMultiple] == true,
            closedAt: _date(data[ChatColumns.closedAt]),
            options: [
              for (final option in optionsByPoll[id] ?? const [])
                PollOption(
                  id: option[ChatColumns.id] as String? ?? '',
                  label: option[ChatColumns.label] as String? ?? '',
                ),
            ],
            votes: {
              for (final option in optionsByPoll[id] ?? const [])
                if (option[ChatColumns.id] case final String optionId)
                  optionId: {...?votesByOption[optionId]},
            },
          ),
    ];
  }

  /// Arguments of `create_poll`.
  Map<String, dynamic> toCreatePollParams({
    required String chatId,
    required PollDraft draft,
  }) => {
    ChatColumns.targetChat: chatId,
    ChatColumns.question: draft.cleanQuestion,
    ChatColumns.options: draft.cleanOptions,
    ChatColumns.allowsMultiple: draft.allowsMultiple,
  };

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
      // The GIF address check, not the text length one.
      '23514' when error.message.contains('message_kind_shape') =>
        const ChatException('Ce GIF n’est pas accepté par le serveur.'),
      '23514' => const ChatException(
        'Le message doit faire entre 1 et 2000 caractères.',
      ),
      'PGRST202' => const ChatException(
        'Cette fonction n’est pas encore disponible sur le serveur.',
      ),
      'P0001' => _pollError(error.message),
      _ => error,
    };
  }

  static Object _pollError(String message) => ChatException(switch (message) {
    'poll_not_participant' => 'Vous ne participez plus à cette conversation.',
    'poll_closed' => 'Ce sondage est clos.',
    'poll_single_choice' => 'Ce sondage n’accepte qu’une seule réponse.',
    'poll_invalid_choice' => 'Cette réponse n’existe plus.',
    'poll_not_author' => 'Seul l’auteur du sondage peut le clore.',
    'poll_invalid_question' =>
      'La question doit faire entre 1 et ${PollRules.maxQuestionLength} '
          'caractères.',
    'poll_invalid_options' =>
      'Proposez entre ${PollRules.minOptions} et ${PollRules.maxOptions} '
          'réponses différentes.',
    _ => 'Action refusée par le serveur.',
  });

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final num number => number.toInt(),
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static DateTime? _date(Object? value) => switch (value) {
    final DateTime date => date.toLocal(),
    final String text => DateTime.tryParse(text)?.toLocal(),
    _ => null,
  };
}
