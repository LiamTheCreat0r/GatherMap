import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/supabase/supabase_service.dart';
import '../../../models/circle.dart' as rows;
import '../../../models/circle_member.dart' as rows;
import '../../../models/friend.dart' as rows;
import '../../../models/profile.dart' as rows;
import '../../../models/supadart_header.dart';
import 'circle_mapper.dart';

/// Raw `circle`, `circle_member`, `friend` and `profiles` access for the
/// circles feature. Returns generated rows only; [CircleMapper] turns them
/// into domain types.
class CircleRemoteDataSource {
  CircleRemoteDataSource(this._service);

  final SupabaseService _service;

  SupabaseClient get client => _service.client;

  /// Every accepted friendship [userId] is part of, on either side.
  Future<List<rows.Friend>> fetchFriendships(String userId) async {
    final data = await client.friend
        .select()
        .eq(rows.Friend.c_status, CircleMapper.acceptedFriendship)
        .or(
          '${rows.Friend.c_userId1}.eq.$userId,'
          '${rows.Friend.c_userId2}.eq.$userId',
        );
    return rows.Friend.converter(data);
  }

  Future<List<rows.Profile>> fetchProfiles(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final data = await client.profiles.select().inFilter(
      rows.Profile.c_id,
      ids,
    );
    return rows.Profile.converter(data);
  }

  Future<rows.Circle> insertCircle({
    required String ownerId,
    required String name,
  }) async {
    final data = await client.circle
        .insert(rows.Circle.insert(ownerId: ownerId, name: name))
        .select();
    return rows.Circle.converterSingle(data.single);
  }

  Future<void> insertMembers(String circleId, List<String> userIds) async {
    if (userIds.isEmpty) return;
    await client.circle_member.insert([
      for (final userId in userIds)
        rows.CircleMember.insert(userId: userId, circleId: circleId),
    ]);
  }

  Future<rows.Circle?> fetchCircle(String circleId) async {
    final data = await client.circle
        .select()
        .eq(rows.Circle.c_id, circleId)
        .limit(1);
    return data.isEmpty ? null : rows.Circle.converterSingle(data.first);
  }

  Future<List<rows.CircleMember>> fetchMembers(String circleId) async {
    final data = await client.circle_member.select().eq(
      rows.CircleMember.c_circleId,
      circleId,
    );
    return rows.CircleMember.converter(data);
  }

  /// Renames [circleId]; returns how many rows RLS let through.
  Future<int> updateName(String circleId, String name) async {
    final data = await client.circle
        .update(rows.Circle.update(name: name))
        .eq(rows.Circle.c_id, circleId)
        .select(rows.Circle.c_id);
    return data.length;
  }

  /// Deletes [circleId]; returns how many rows RLS let through.
  Future<int> deleteCircle(String circleId) async {
    final data = await client.circle
        .delete()
        .eq(rows.Circle.c_id, circleId)
        .select(rows.Circle.c_id);
    return data.length;
  }

  /// Deletes [userId]'s membership of [circleId]; returns how many rows RLS
  /// let through.
  Future<int> deleteMember(String circleId, String userId) async {
    final data = await client.circle_member
        .delete()
        .eq(rows.CircleMember.c_circleId, circleId)
        .eq(rows.CircleMember.c_userId, userId)
        .select(rows.CircleMember.c_id);
    return data.length;
  }
}
