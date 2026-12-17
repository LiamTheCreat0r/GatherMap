import 'dart:async';

import '../../../core/error/describe_error.dart';
import '../../../core/logging/logs.dart';
import '../../../core/state/base_controller.dart';
import '../domain/chat_image.dart';
import '../domain/chat_list_rules.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';
import '../domain/gif.dart';
import '../domain/poll.dart';

/// One open conversation: its live messages, the send, the read marker, and
/// its polls.
///
/// One controller per screen (the conversation page, or the event sheet's
/// chat tab), so leaving it stops the streams.
///
/// Polls follow the realtime pattern of the other lists: a signal from
/// [ChatRepository.watchPollChanges] reloads them [refreshDelay] later, and a
/// poll message the controller does not know yet loads them at once.
class ConversationController extends BaseController {
  ConversationController(
    this._repository, {
    required this.userId,
    this.onRead,
    this.refreshDelay = const Duration(milliseconds: 300),
  });

  final ChatRepository _repository;

  /// How long a poll change waits before the polls are reloaded, so a burst
  /// of votes costs one read.
  final Duration refreshDelay;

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

  Map<String, Poll> _polls = const {};
  final Set<String> _pollsRequestedFor = {};
  final Set<String> _busyPolls = {};
  StreamSubscription<void>? _pollChanges;
  Timer? _pollRefresh;
  int _pollToken = 0;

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

  /// The poll shown by the message [messageId], once loaded.
  Poll? pollFor(String messageId) => _polls[messageId];

  /// True while an answer to, or the closing of, [pollId] is being saved.
  bool isPollBusy(String pollId) => _busyPolls.contains(pollId);

  /// Starts following [chatId].
  void open(String chatId) {
    if (_chatId == chatId && isWatching) return;
    _chatId = chatId;
    _messages = const [];
    _hasLoaded = false;
    _missing = false;
    _stopPolls();
    clearError();
    watchTable<List<ChatMessage>>(
      _repository.watchMessages(chatId),
      onData: (messages) {
        _messages = messages;
        _hasLoaded = true;
        _markRead();
        _loadMissingPolls();
      },
    );
    _pollChanges = _repository
        .watchPollChanges(chatId)
        .listen(
          (_) => _schedulePollRefresh(),
          onError: (Object error) =>
              Logs.warning('Poll changes of $chatId failed', error),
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
    if (_chatId == null ||
        _sending ||
        !ChatRules.canSend(typed, withImage: image != null)) {
      return false;
    }
    if (image != null && !ChatRules.imageFits(image.bytes.length)) {
      _sendError = 'La photo est trop lourde (5 Mo maximum).';
      notifySafely();
      return false;
    }
    return _post(
      (chatId) => _repository.send(
        chatId: chatId,
        senderId: userId,
        content: ChatRules.sendable(typed),
        image: image,
      ),
    );
  }

  /// Sends [gif]. Same contract as [send].
  Future<bool> sendGif(Gif gif) => _post(
    (chatId) => _repository.sendGif(chatId: chatId, senderId: userId, gif: gif),
  );

  /// Posts [draft] as a poll. Same contract as [send]; a draft that breaks
  /// [PollRules] is refused here with its reason in [sendError].
  Future<bool> createPoll(PollDraft draft) {
    final problem = draft.problem;
    if (problem != null) {
      _sendError = problem;
      notifySafely();
      return Future.value(false);
    }
    return _post(
      (chatId) => _repository.createPoll(chatId: chatId, draft: draft),
    );
  }

  /// Taps [optionId] of [pollId] for the signed-in user (see [Poll.toggled]).
  ///
  /// The answer shows at once and is rolled back if the server refuses it.
  /// Returns why it failed, or `null` once it is saved.
  Future<String?> vote(String pollId, String optionId) async {
    final poll = _pollById(pollId);
    if (poll == null || poll.isClosed || _busyPolls.contains(pollId)) {
      return null;
    }
    final choices = poll.toggled(userId, optionId);
    return _savePoll(
      poll,
      optimistic: poll.withChoices(userId, choices),
      save: () => _repository.vote(pollId: pollId, optionIds: choices),
    );
  }

  /// Closes [pollId]; only its author is offered this. Returns why it failed,
  /// or `null` once it is closed.
  Future<String?> closePoll(String pollId) async {
    final poll = _pollById(pollId);
    if (poll == null || poll.isClosed || _busyPolls.contains(pollId)) {
      return null;
    }
    return _savePoll(
      poll,
      optimistic: poll.copyWith(closedAt: DateTime.now()),
      save: () => _repository.closePoll(pollId),
    );
  }

  Future<String?> _savePoll(
    Poll poll, {
    required Poll optimistic,
    required Future<void> Function() save,
  }) async {
    _busyPolls.add(poll.id);
    _pollToken++; // A reload in flight would undo the optimistic answer.
    _replacePoll(optimistic);
    try {
      await save();
      return null;
    } on Object catch (error) {
      if (_pollById(poll.id) case final current?
          when identical(current, optimistic)) {
        _replacePoll(poll);
      }
      return describeError(error);
    } finally {
      _busyPolls.remove(poll.id);
      notifySafely();
      unawaited(_loadPolls());
    }
  }

  Poll? _pollById(String pollId) {
    for (final poll in _polls.values) {
      if (poll.id == pollId) return poll;
    }
    return null;
  }

  void _replacePoll(Poll poll) {
    _polls = {..._polls, poll.messageId: poll};
    notifySafely();
  }

  /// Loads the polls when a poll message arrived that is not known yet. Each
  /// message triggers this once, so a poll the user cannot read never loops.
  void _loadMissingPolls() {
    final missing = [
      for (final message in _messages)
        if (message.kind == MessageKind.poll &&
            !_polls.containsKey(message.id) &&
            !_pollsRequestedFor.contains(message.id))
          message.id,
    ];
    if (missing.isEmpty) return;
    _pollsRequestedFor.addAll(missing);
    unawaited(_loadPolls());
  }

  void _schedulePollRefresh() {
    _pollRefresh?.cancel();
    _pollRefresh = Timer(refreshDelay, () => unawaited(_loadPolls()));
  }

  /// Reloads every poll of the chat, quietly: a failure keeps what is shown.
  Future<void> _loadPolls() async {
    final chatId = _chatId;
    if (chatId == null) return;
    final token = ++_pollToken;
    try {
      final polls = await _repository.fetchPolls(chatId);
      if (token != _pollToken || chatId != _chatId) return;
      _polls = {for (final poll in polls) poll.messageId: poll};
      notifySafely();
    } on Object catch (error) {
      Logs.warning('Could not load the polls of $chatId', error);
    }
  }

  void _stopPolls() {
    unawaited(_pollChanges?.cancel());
    _pollChanges = null;
    _pollRefresh?.cancel();
    _pollRefresh = null;
    _pollToken++;
    _polls = const {};
    _pollsRequestedFor.clear();
    _busyPolls.clear();
  }

  /// Runs one post (text, photo, GIF or poll): one at a time, failure in
  /// [sendError].
  Future<bool> _post(Future<void> Function(String chatId) post) async {
    final chatId = _chatId;
    if (chatId == null || _sending) return false;

    _sending = true;
    _sendError = null;
    notifySafely();
    try {
      await post(chatId);
      return true;
    } on Object catch (error) {
      _sendError = describeError(error);
      return false;
    } finally {
      _sending = false;
      notifySafely();
    }
  }

  @override
  void dispose() {
    _stopPolls();
    super.dispose();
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
