import 'dart:async';

import 'package:gathermap/features/chats/domain/chat_image.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/chat_repository.dart';
import 'package:gathermap/features/chats/domain/chat_summary.dart';

/// An in-memory [ChatRepository].
///
/// [summaries] is what the list loads (filtered by the event cutoff like the
/// database function), [messages] holds each chat's thread, and [send]
/// appends to it and pushes the new thread to anyone watching. [changes]
/// lets a test fire a realtime signal. [failNext] makes the next call throw.
class FakeChatRepository implements ChatRepository {
  FakeChatRepository({
    List<ChatSummary> summaries = const [],
    Map<String, List<ChatMessage>> messages = const {},
    Map<String, String> eventChats = const {},
  }) : summaries = [...summaries],
       messages = {
         for (final entry in messages.entries) entry.key: [...entry.value],
       },
       eventChats = {...eventChats};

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
  Future<void> markRead({
    required String chatId,
    required String userId,
  }) async {
    readChats.add(chatId);
  }
}
