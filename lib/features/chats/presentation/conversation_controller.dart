import 'dart:async';

import '../../../core/error/describe_error.dart';
import '../../../core/state/base_controller.dart';
import '../domain/chat_image.dart';
import '../domain/chat_list_rules.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';

/// One open conversation: its live messages, the send, and the read marker.
///
/// One controller per screen (the conversation page, or the event sheet's
/// chat tab), so leaving it stops the stream.
class ConversationController extends BaseController {
  ConversationController(this._repository, {required this.userId, this.onRead});

  final ChatRepository _repository;

  /// The signed-in user, who sends and reads.
  final String userId;

  /// Called after the conversation was marked read, so the Messages list can
  /// drop its badge at once.
  final void Function(String chatId)? onRead;

  String? _chatId;
  List<ChatMessage> _messages = const [];
  bool _hasLoaded = false;
  bool _missing = false;
  bool _sending = false;
  String? _sendError;
  String? _lastReadMessageId;

  /// The chat followed, once known.
  String? get chatId => _chatId;

  /// Messages, oldest first.
  List<ChatMessage> get messages => _messages;

  /// Whether the messages have been received at least once.
  bool get hasLoaded => _hasLoaded;

  /// True when the event has no chat the user can see.
  bool get isMissing => _missing;

  /// True while a message is being sent.
  bool get isSending => _sending;

  /// Why the last send failed, if it did. Kept apart from [error] so a send
  /// failure never hides the thread.
  String? get sendError => _sendError;

  /// Starts following [chatId].
  void open(String chatId) {
    if (_chatId == chatId && isWatching) return;
    _chatId = chatId;
    _messages = const [];
    _hasLoaded = false;
    _missing = false;
    clearError();
    watchTable<List<ChatMessage>>(
      _repository.watchMessages(chatId),
      onData: (messages) {
        _messages = messages;
        _hasLoaded = true;
        _markRead();
      },
    );
    notifySafely();
  }

  /// Finds the chat of [eventId], then follows it.
  Future<void> openEvent(String eventId) async {
    final found = await runQuery(() => _repository.chatIdForEvent(eventId));
    if (hasError) return;
    if (found == null) {
      _missing = true;
      notifySafely();
      return;
    }
    open(found);
  }

  /// Sends what was typed, with [image] if one is attached. Returns `true`
  /// once it is stored, so the composer can clear; `false` when there was
  /// nothing to send or the send failed.
  Future<bool> send(String typed, {ChatImage? image}) async {
    final chatId = _chatId;
    if (chatId == null ||
        _sending ||
        !ChatRules.canSend(typed, withImage: image != null)) {
      return false;
    }
    if (image != null && !ChatRules.imageFits(image.bytes.length)) {
      _sendError = 'La photo est trop lourde (5 Mo maximum).';
      notifySafely();
      return false;
    }

    _sending = true;
    _sendError = null;
    notifySafely();
    try {
      await _repository.send(
        chatId: chatId,
        senderId: userId,
        content: ChatRules.sendable(typed),
        image: image,
      );
      return true;
    } on Object catch (error) {
      _sendError = describeError(error);
      return false;
    } finally {
      _sending = false;
      notifySafely();
    }
  }

  /// Records the read once per newest message; failures are not worth a
  /// message, the badge simply stays.
  void _markRead() {
    final chatId = _chatId;
    if (chatId == null || _messages.isEmpty) return;
    final newest = _messages.last.id;
    if (newest == _lastReadMessageId) return;
    _lastReadMessageId = newest;
    unawaited(() async {
      try {
        await _repository.markRead(chatId: chatId, userId: userId);
        onRead?.call(chatId);
      } on Object {
        // Left unread; the next message or visit tries again.
      }
    }());
  }
}
