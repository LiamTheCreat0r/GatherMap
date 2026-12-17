import 'dart:async';

import 'package:gathermap/features/chats/domain/chat_image.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/chat_repository.dart';
import 'package:gathermap/features/chats/domain/chat_summary.dart';
import 'package:gathermap/features/chats/domain/gif.dart';
import 'package:gathermap/features/chats/domain/poll.dart';

/// An in-memory [ChatRepository].
///
/// [summaries] is what the list loads (filtered by the event cutoff like the
/// database function), [messages] holds each chat's thread, and [send]
/// appends to it and pushes the new thread to anyone watching. [changes]
/// lets a test fire a realtime signal. [failNext] makes the next call throw.
///
/// Polls live in [polls] (chat id → polls) with the database's rules: votes
/// are refused on a closed poll, several choices on a single-choice one, and
/// closing by anyone but the author. [createPoll] posts the poll message and
/// fires [pollChanges]; so do [vote] and [closePoll]. [userId] is who the
/// fake treats as signed in.
class FakeChatRepository implements ChatRepository {
  FakeChatRepository({
    List<ChatSummary> summaries = const [],
    Map<String, List<ChatMessage>> messages = const {},
    Map<String, String> eventChats = const {},
    Map<String, List<Poll>> polls = const {},
    this.userId = 'me',
  }) : summaries = [...summaries],
       messages = {
         for (final entry in messages.entries) entry.key: [...entry.value],
       },
       eventChats = {...eventChats},
       polls = {
         for (final entry in polls.entries) entry.key: [...entry.value],
       };

  final String userId;
  final Map<String, List<Poll>> polls;
  final StreamController<void> pollChanges = StreamController<void>.broadcast();
  int pollFetchCount = 0;
  final List<({String chatId, String senderId, Gif gif})> sentGifs = [];

  final List<ChatSummary> summaries;
  final Map<String, List<ChatMessage>> messages;

  /// Event id → chat id.
  final Map<String, String> eventChats;

  final StreamController<void> changes = StreamController<void>.broadcast();
  final Map<String, StreamController<List<ChatMessage>>> _threads = {};

  Object? failNext;
  int fetchCount = 0;
  DateTime? lastEventsSince;
  final List<
    ({String chatId, String senderId, String content, ChatImage? image})
  >
  sent = [];
  final List<String> readChats = [];
  int _ids = 0;

  void _maybeFail() {
    final failure = failNext;
    if (failure == null) return;
    failNext = null;
    throw failure;
  }

  @override
  Future<List<ChatSummary>> fetchSummaries({
    required DateTime eventsSince,
  }) async {
    fetchCount++;
    lastEventsSince = eventsSince;
    _maybeFail();
    return [
      for (final chat in summaries)
        if (chat.kind != ChatKind.event ||
            (chat.scheduledAt?.isAfter(eventsSince) ?? true))
          chat,
    ];
  }

  @override
  Stream<void> watchChanges() => changes.stream;

  @override
  Future<String?> chatIdForEvent(String eventId) async {
    _maybeFail();
    return eventChats[eventId];
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) {
    final controller = _threads.putIfAbsent(
      chatId,
      StreamController<List<ChatMessage>>.broadcast,
    );
    // Like Supabase's stream: the current rows first, then every change.
    return Stream<List<ChatMessage>>.multi((listener) {
      listener.add([...?messages[chatId]]);
      final subscription = controller.stream.listen(listener.add);
      listener.onCancel = subscription.cancel;
    });
  }

  @override
  Future<void> send({
    required String chatId,
    required String senderId,
    String? content,
    ChatImage? image,
  }) async {
    _maybeFail();
    sent.add((
      chatId: chatId,
      senderId: senderId,
      content: content ?? '',
      image: image,
    ));
    final thread = messages.putIfAbsent(chatId, () => []);
    thread.add(
      ChatMessage(
        id: 'sent-${_ids++}',
        chatId: chatId,
        senderId: senderId,
        content: content ?? '',
        sentAt: DateTime.now(),
        hasImage: image != null,
      ),
    );
    _threads[chatId]?.add([...thread]);
  }

  @override
  Future<void> sendGif({
    required String chatId,
    required String senderId,
    required Gif gif,
  }) async {
    _maybeFail();
    sentGifs.add((chatId: chatId, senderId: senderId, gif: gif));
    _post(
      ChatMessage(
        id: 'sent-${_ids++}',
        chatId: chatId,
        senderId: senderId,
        content: '',
        sentAt: DateTime.now(),
        kind: MessageKind.gif,
        gifUrl: gif.url,
      ),
    );
  }

  @override
  Future<List<Poll>> fetchPolls(String chatId) async {
    pollFetchCount++;
    _maybeFail();
    return [...?polls[chatId]];
  }

  @override
  Stream<void> watchPollChanges(String chatId) => pollChanges.stream;

  @override
  Future<void> createPoll({
    required String chatId,
    required PollDraft draft,
  }) async {
    _maybeFail();
    final problem = draft.problem;
    if (problem != null) throw ChatException(problem);
    final id = 'poll-${_ids++}';
    final message = ChatMessage(
      id: 'sent-${_ids++}',
      chatId: chatId,
      senderId: userId,
      content: draft.cleanQuestion,
      sentAt: DateTime.now(),
      kind: MessageKind.poll,
    );
    final options = draft.cleanOptions;
    polls
        .putIfAbsent(chatId, () => [])
        .add(
          Poll(
            id: id,
            messageId: message.id,
            chatId: chatId,
            authorId: userId,
            question: draft.cleanQuestion,
            allowsMultiple: draft.allowsMultiple,
            options: [
              for (var i = 0; i < options.length; i++)
                PollOption(id: '$id-o$i', label: options[i]),
            ],
          ),
        );
    _post(message);
    pollChanges.add(null);
  }

  @override
  Future<void> vote({
    required String pollId,
    required Set<String> optionIds,
  }) async {
    _maybeFail();
    final poll = _poll(pollId);
    if (poll.isClosed) throw const ChatException('Ce sondage est clos.');
    if (!poll.allowsMultiple && optionIds.length > 1) {
      throw const ChatException('Ce sondage n’accepte qu’une seule réponse.');
    }
    _replace(poll.withChoices(userId, optionIds));
  }

  @override
  Future<void> closePoll(String pollId) async {
    _maybeFail();
    final poll = _poll(pollId);
    if (!poll.isAuthor(userId)) {
      throw const ChatException('Seul l’auteur du sondage peut le clore.');
    }
    _replace(poll.copyWith(closedAt: DateTime.now()));
  }

  Poll _poll(String pollId) =>
      polls.values.expand((list) => list).firstWhere((p) => p.id == pollId);

  void _replace(Poll poll) {
    final list = polls[poll.chatId]!;
    list[list.indexWhere((p) => p.id == poll.id)] = poll;
    pollChanges.add(null);
  }

  void _post(ChatMessage message) {
    final thread = messages.putIfAbsent(message.chatId, () => []);
    thread.add(message);
    _threads[message.chatId]?.add([...thread]);
  }

  @override
  Future<void> markRead({
    required String chatId,
    required String userId,
  }) async {
    readChats.add(chatId);
  }
}
