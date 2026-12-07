import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/supabase/supabase_service.dart';
import '../../../../models/profile.dart' as row;
import '../../../../models/supadart_header.dart';
import 'bring_list_mapper.dart';

/// Raw access to `event_bring_item`, `event_bring_commitment` and the
/// `profiles` of contributors.
///
/// Rows travel as maps keyed by the column names in [BringColumns]; only
/// [BringListMapper] turns them into domain objects.
class BringListRemoteDataSource {
  BringListRemoteDataSource(this._service);

  final SupabaseService _service;

  SupabaseClient get client => _service.client;

  SupabaseQueryBuilder get _items => client.from(BringColumns.itemTable);
  SupabaseQueryBuilder get _commitments =>
      client.from(BringColumns.commitmentTable);

  Future<void> insertItem(Map<String, dynamic> payload) async {
    await _items.insert(payload);
  }

  Future<void> updateItem(String id, Map<String, dynamic> payload) async {
    if (payload.isEmpty) return;
    await _items.update(payload).eq(BringColumns.id, id);
  }

  Future<void> deleteItem(String id) async {
    await _items.delete().eq(BringColumns.id, id);
  }

  /// Inserts or replaces the caller's commitment; one per (item, user).
  ///
  /// `event_id` is left out on purpose: the server's `bring_commitment_guard`
  /// trigger fills it from the item before constraints and RLS are checked.
  Future<void> upsertCommitment({
    required String itemId,
    required String userId,
    required int quantity,
  }) async {
    await _commitments.upsert({
      BringColumns.itemId: itemId,
      BringColumns.userId: userId,
      BringColumns.quantity: quantity,
    }, onConflict: '${BringColumns.itemId},${BringColumns.userId}');
  }

  Future<void> deleteCommitment({
    required String itemId,
    required String userId,
  }) async {
    await _commitments
        .delete()
        .eq(BringColumns.itemId, itemId)
        .eq(BringColumns.userId, userId);
  }

  Stream<List<Map<String, dynamic>>> watchItems(String eventId) => _items
      .stream(primaryKey: [BringColumns.id])
      .eq(BringColumns.eventId, eventId);

  Stream<List<Map<String, dynamic>>> watchCommitments(String eventId) =>
      _commitments
          .stream(primaryKey: [BringColumns.id])
          .eq(BringColumns.eventId, eventId);

  /// Profiles whose ids are in [ids]; empty input issues no query.
  Future<List<row.Profile>> fetchProfilesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await client.profiles.select().inFilter(row.Profile.c_id, ids);
    return row.Profile.converter(rows);
  }
}
