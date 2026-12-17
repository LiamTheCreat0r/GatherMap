import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/supabase/realtime_signals.dart';
import '../../../data/supabase/supabase_service.dart';
import '../../../models/profile.dart' as row;
import '../../../models/supadart_header.dart';
import 'chat_mapper.dart';

/// Raw access to `chat`, `message`, `chat_read`, `chat_summaries()` and the
/// realtime changes behind the Messages list, and the `chat-images` bucket.
///
/// Rows travel as maps keyed by [ChatColumns]; only [ChatMapper] turns them
/// into domain objects.
class ChatRemoteDataSource {
  ChatRemoteDataSource(this._service);

  final SupabaseService _service;

  SupabaseClient get client => _service.client;

  /// Most recent messages a conversation streams.
  static const int messageWindow = 200;

  Future<List<Map<String, dynamic>>> fetchSummaries(DateTime eventSince) async {
    final rows = await client.rpc(
      ChatColumns.summariesFunction,
      params: {ChatColumns.eventSince: eventSince.toUtc().toIso8601String()},
    );
    return (rows as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .toList();
  }

  Future<String?> chatIdForEvent(String eventId) async {
    final rows = await client
        .from(ChatColumns.chatTable)
        .select(ChatColumns.id)
        .eq(ChatColumns.eventId, eventId)
        .limit(1);
    if (rows.isEmpty) return null;
    return rows.first[ChatColumns.id] as String?;
  }

  /// The latest [messageWindow] messages of [chatId], newest first.
  Stream<List<Map<String, dynamic>>> watchMessages(String chatId) => client
      .from(ChatColumns.messageTable)
      .stream(primaryKey: [ChatColumns.id])
      .eq(ChatColumns.chatId, chatId)
      .order(ChatColumns.createdAt, ascending: false)
      .limit(messageWindow);

  Future<void> insertMessage(Map<String, dynamic> payload) async {
    await client.from(ChatColumns.messageTable).insert(payload);
  }

  /// How long a photo's signed URL stays valid.
  static const imageUrlLifetime = Duration(hours: 24);

  StorageFileApi get _images => client.storage.from(ChatColumns.imageBucket);

  Future<void> uploadImage(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    await _images.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType),
    );
  }

  Future<void> removeImages(List<String> paths) async {
    if (paths.isEmpty) return;
    await _images.remove(paths);
  }

  /// Signed URLs of [paths]; a path that cannot be signed is left out.
  Future<Map<String, String>> signImages(List<String> paths) async {
    if (paths.isEmpty) return const {};
    final results = await _images.createSignedUrls(
      paths,
      imageUrlLifetime.inSeconds,
    );
    return {
      for (final result in results)
        if (result case SignedUrlSuccess(:final path, :final signedUrl))
          path: signedUrl,
    };
  }

  Future<void> upsertRead({
    required String chatId,
    required String userId,
  }) async {
    await client.from(ChatColumns.readTable).upsert({
      ChatColumns.chatId: chatId,
      ChatColumns.userId: userId,
      ChatColumns.lastReadAt: DateTime.now().toUtc().toIso8601String(),
    }, onConflict: '${ChatColumns.chatId},${ChatColumns.userId}');
  }

  /// Profiles whose ids are in [ids]; empty input issues no query.
  Future<List<row.Profile>> fetchProfilesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await client.profiles.select().inFilter(row.Profile.c_id, ids);
    return row.Profile.converter(rows);
  }

  /// One realtime channel listening to every change the Messages list
  /// depends on. Each event is forwarded as a bare signal; the channel is
  /// removed when the subscription is cancelled.
  Stream<void> watchChanges() => realtimeSignals(
    () => client,
    name: 'chat-list',
    changes: const [
      (
        table: ChatColumns.messageTable,
        event: PostgresChangeEvent.insert,
        filter: null,
      ),
      (
        table: ChatColumns.chatTable,
        event: PostgresChangeEvent.all,
        filter: null,
      ),
      (
        table: ChatColumns.circleMemberTable,
        event: PostgresChangeEvent.all,
        filter: null,
      ),
      (
        table: ChatColumns.circleTable,
        event: PostgresChangeEvent.update,
        filter: null,
      ),
    ],
  );
}
