import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/supabase/supabase_service.dart';
import '../../../models/profile.dart' as row;
import '../../../models/supadart_header.dart';
import 'chat_mapper.dart';

/// Raw access to `chat`, `message`, `chat_read`, `chat_summaries()` and the
/// realtime changes behind the Messages list.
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
  Stream<void> watchChanges() {
    RealtimeChannel? channel;
    final subscriptions = <StreamSubscription<Object?>>[];
    late final StreamController<void> controller;

    controller = StreamController<void>(
      onListen: () {
        final opened = client.channel(
          'chat-list-${DateTime.now().microsecondsSinceEpoch}',
        );
        channel = opened;
        for (final (table, event) in const [
          (ChatColumns.messageTable, PostgresChangeEvent.insert),
          (ChatColumns.chatTable, PostgresChangeEvent.all),
          (ChatColumns.circleMemberTable, PostgresChangeEvent.all),
          (ChatColumns.circleTable, PostgresChangeEvent.update),
        ]) {
          subscriptions.add(
            opened
                .onPostgresChanges(event: event, schema: 'public', table: table)
                .listen(
                  (_) => controller.add(null),
                  onError: controller.addError,
                ),
          );
        }
        opened.subscribe();
      },
      onCancel: () async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
        final opened = channel;
        if (opened != null) await client.removeChannel(opened);
      },
    );
    return controller.stream;
  }
}
