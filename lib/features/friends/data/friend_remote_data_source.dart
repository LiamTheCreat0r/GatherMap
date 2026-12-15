import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/supabase/realtime_signals.dart';
import '../../../data/supabase/supabase_service.dart';
import '../../../models/blocked_user.dart' as blocked;
import '../../../models/friend.dart' as friend;
import '../../../models/profile.dart' as row;
import '../../../models/supadart_header.dart';
import '../domain/friendship.dart';
import 'people_search_query.dart';

/// Raw `friend`, `blocked_user` and `profiles` access for the friends feature.
///
/// Returns generated rows only; [FriendMapper] turns them into domain types,
/// so the generated classes never leave `data/`.
class FriendRemoteDataSource {
  FriendRemoteDataSource(this._service);

  final SupabaseService _service;

  /// The Supabase client every query runs against.
  SupabaseClient get client => _service.client;

  /// Profiles matching any word of [query], minus [excludeId] and anyone who
  /// has not finished onboarding (no username yet, nothing to show).
  Future<List<row.Profile>> searchProfiles(
    PeopleSearchQuery query, {
    required String excludeId,
    required int limit,
  }) async {
    final rows = await client.profiles
        .select()
        .or(query.orFilter)
        .neq(row.Profile.c_id, excludeId)
        .eq(row.Profile.c_onboardingCompleted, true)
        .order(row.Profile.c_username)
        .limit(limit);
    return row.Profile.converter(rows);
  }

  /// Profiles whose ids are in [ids]. Returns an empty list for an empty input
  /// instead of issuing a query with an invalid `in` filter.
  Future<List<row.Profile>> fetchProfilesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await client.profiles.select().inFilter(row.Profile.c_id, ids);
    return row.Profile.converter(rows);
  }

  /// Every row where [userId] is either side, newest first.
  Future<List<friend.Friend>> fetchFriendships(String userId) async {
    final rows = await client.friend
        .select()
        .or(
          '${friend.Friend.c_userId1}.eq.$userId,'
          '${friend.Friend.c_userId2}.eq.$userId',
        )
        .order(friend.Friend.c_friendsSince, ascending: false);
    return friend.Friend.converter(rows);
  }

  /// Inserts a pending request from [from] to [to].
  Future<friend.Friend> insertRequest({
    required String from,
    required String to,
  }) async {
    final rows = await client.friend
        .insert(
          friend.Friend.insert(userId1: from, userId2: to, status: 'pending'),
        )
        .select();
    return friend.Friend.converterSingle(rows.single);
  }

  /// Marks [id] accepted. RLS only lets the addressee do it; a refused update
  /// matches no row, which surfaces as a [FriendshipException].
  Future<friend.Friend> accept(String id) async {
    final rows = await client.friend
        .update(friend.Friend.update(status: 'accepted'))
        .eq(friend.Friend.c_id, id)
        .select();
    if (rows.isEmpty) {
      throw const FriendshipException('Cette demande n’existe plus.');
    }
    return friend.Friend.converterSingle(rows.single);
  }

  /// Deletes the row [id].
  Future<void> delete(String id) async {
    await client.friend.delete().eq(friend.Friend.c_id, id);
  }

  /// The block rows of [blockerId], most recent first. RLS only ever shows a
  /// user their own blocks.
  Future<List<blocked.BlockedUser>> fetchBlocks(String blockerId) async {
    final rows = await client.blocked_user
        .select()
        .eq(blocked.BlockedUser.c_blockerId, blockerId)
        .order(blocked.BlockedUser.c_blockedAt, ascending: false);
    return blocked.BlockedUser.converter(rows);
  }

  /// Inserts the block of [blockedId] by [blockerId].
  Future<void> insertBlock({
    required String blockerId,
    required String blockedId,
  }) async {
    await client.blocked_user.insert(
      blocked.BlockedUser.insert(blockerId: blockerId, blockedId: blockedId),
    );
  }

  /// Deletes the block of [blockedId] by [blockerId].
  Future<void> deleteBlock({
    required String blockerId,
    required String blockedId,
  }) async {
    await client.blocked_user
        .delete()
        .eq(blocked.BlockedUser.c_blockerId, blockerId)
        .eq(blocked.BlockedUser.c_blockedId, blockedId);
  }

  /// A signal for every change to the friend graph or the blocks.
  ///
  /// Row-level security already limits insertions and updates to the user's
  /// own rows; deletions reach everyone, so a signal may be about somebody
  /// else and the listener simply reloads.
  Stream<void> watchChanges() => realtimeSignals(
    () => client,
    name: 'friends',
    changes: [
      for (final table in [
        friend.Friend.table_name,
        blocked.BlockedUser.table_name,
      ])
        (table: table, event: PostgresChangeEvent.all, filter: null),
    ],
  );
}
