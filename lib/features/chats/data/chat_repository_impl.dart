import 'dart:async';
import 'dart:math';

import '../../../models/profile.dart' as row;
import '../domain/chat_image.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';
import '../domain/chat_summary.dart';
import '../domain/gif.dart';
import '../domain/poll.dart';
import 'chat_mapper.dart';
import 'chat_remote_data_source.dart';

/// [ChatRepository] over the Supabase chat tables.
class SupabaseChatRepository implements ChatRepository {
  SupabaseChatRepository(this._source, this._mapper);

  final ChatRemoteDataSource _source;
  final ChatMapper _mapper;

  @override
  Future<List<ChatSummary>> fetchSummaries({required DateTime eventsSince}) =>
      _guard(() async {
        final rows = await _source.fetchSummaries(eventsSince);
        return rows.map(_mapper.toSummary).toList();
      });

  @override
  Stream<void> watchChanges() => _source.watchChanges();

  @override
  Future<String?> chatIdForEvent(String eventId) =>
      _guard(() => _source.chatIdForEvent(eventId));

  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) {
    final names = <String, String>{};
    final requested = <String>{};
    final imageUrls = <String, String>{};

    return _source.watchMessages(chatId).asyncMap((rows) async {
      final missing = <String>{
        for (final data in rows)
          if (data[ChatColumns.senderId] case final String id) id,
      }.difference(requested).toList();

      if (missing.isNotEmpty) {
        requested.addAll(missing);
        for (final profile in await _source.fetchProfilesByIds(missing)) {
          names[profile.id] = _nameOf(profile);
        }
      }

      // Photos are signed once per opening; a failure shows a placeholder
      // and is tried again on the next change.
      final unsigned = <String>{
        for (final data in rows) ?_mapper.imagePathOf(data),
      }.difference(imageUrls.keys.toSet()).toList();
      if (unsigned.isNotEmpty) {
        try {
          imageUrls.addAll(await _source.signImages(unsigned));
        } on Object {
          // Left unsigned.
        }
      }

      final messages = [
        for (final data in rows)
          _mapper.toMessage(data, names: names, imageUrls: imageUrls),
      ]..sort((a, b) => a.sentAt.compareTo(b.sentAt));
      return messages;
    });
  }

  @override
  Future<void> send({
    required String chatId,
    required String senderId,
    String? content,
    ChatImage? image,
  }) => _guard(() async {
    String? path;
    if (image != null) {
      path = _mapper.imagePath(
        chatId: chatId,
        senderId: senderId,
        stamp: _stamp(),
        extension: image.extension,
      );
      await _source.uploadImage(path, image.bytes, contentType: image.mimeType);
    }
    try {
      await _source.insertMessage(
        _mapper.toMessageInsert(
          chatId: chatId,
          senderId: senderId,
          content: content,
          imagePath: path,
        ),
      );
    } on Object {
      if (path != null) {
        // Best effort: an orphan photo is unreachable anyway.
        unawaited(_source.removeImages([path]).catchError((Object _) {}));
      }
      rethrow;
    }
  });

  /// A unique-enough file name: the time plus a random part.
  String _stamp() =>
      '${DateTime.now().microsecondsSinceEpoch}-'
      '${_random.nextInt(1 << 32).toRadixString(36)}';

  static final _random = Random.secure();

  @override
  Future<void> sendGif({
    required String chatId,
    required String senderId,
    required Gif gif,
  }) {
    if (!GifRules.isAllowedUrl(gif.url)) {
      return Future.error(
        const ChatException('Ce GIF ne peut pas être envoyé.'),
      );
    }
    return _guard(
      () => _source.insertMessage(
        _mapper.toGifInsert(chatId: chatId, senderId: senderId, gif: gif),
      ),
    );
  }

  @override
  Future<List<Poll>> fetchPolls(String chatId) => _guard(() async {
    final rows = await _source.fetchPollRows(chatId);
    return _mapper.toPolls(
      polls: rows.polls,
      options: rows.options,
      votes: rows.votes,
    );
  });

  @override
  Stream<void> watchPollChanges(String chatId) =>
      _source.watchPollChanges(chatId);

  @override
  Future<void> createPoll({required String chatId, required PollDraft draft}) {
    final problem = draft.problem;
    if (problem != null) return Future.error(ChatException(problem));
    return _guard(
      () => _source.createPoll(
        _mapper.toCreatePollParams(chatId: chatId, draft: draft),
      ),
    );
  }

  @override
  Future<void> vote({required String pollId, required Set<String> optionIds}) =>
      _guard(() => _source.votePoll(pollId, optionIds.toList()));

  @override
  Future<void> closePoll(String pollId) =>
      _guard(() => _source.closePoll(pollId));

  @override
  Future<void> markRead({required String chatId, required String userId}) =>
      _guard(() => _source.upsertRead(chatId: chatId, userId: userId));

  String _nameOf(row.Profile profile) {
    final first = profile.name.trim();
    if (first.isNotEmpty) return first;
    return _mapper.displayName(username: profile.username);
  }

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on Object catch (error) {
      throw _mapper.mapError(error);
    }
  }
}
