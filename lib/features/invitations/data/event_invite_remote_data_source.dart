import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/supabase/supabase_service.dart';
import '../../../models/circle.dart' as rows;
import '../../../models/circle_member.dart' as rows;
import '../../../models/event_circle.dart' as rows;
import '../../../models/event_invitation.dart' as rows;
import '../../../models/friend.dart' as rows;
import '../../../models/profile.dart' as rows;
import '../../../models/supadart_header.dart';
import 'event_invite_mapper.dart';

/// Raw `friend`, `circle`, `circle_member`, `profiles`, `event_invitation`
/// and `event_circle` access for the invite page.
///
/// Plain single-table queries; [EventInviteMapper] joins them, so the
/// generated row classes never leave the data layer.
class EventInviteRemoteDataSource {
  EventInviteRemoteDataSource(this._service);

  final SupabaseService _service;

  /// The Supabase client every query runs against.
  SupabaseClient get client => _service.client;

  /// Every accepted friendship [userId] is part of, on either side. Pending
  /// requests are not friendships yet.
  Future<List<rows.Friend>> fetchFriendships(String userId) async {
    final data = await client.friend
        .select()
        .eq(rows.Friend.c_status, EventInviteMapper.acceptedFriendship)
        .or(
          '${rows.Friend.c_userId1}.eq.$userId,'
          '${rows.Friend.c_userId2}.eq.$userId',
        );
    return rows.Friend.converter(data);
  }

  /// Circles [userId] owns.
  Future<List<rows.Circle>> fetchOwnedCircles(String userId) async {
    final data = await client.circle.select().eq(rows.Circle.c_ownerId, userId);
    return rows.Circle.converter(data);
  }

  /// [userId]'s own membership rows, one per circle they belong to.
  Future<List<rows.CircleMember>> fetchMemberships(String userId) async {
    final data = await client.circle_member.select().eq(
      rows.CircleMember.c_userId,
      userId,
    );
    return rows.CircleMember.converter(data);
  }

  /// Circles whose ids are in [ids].
  Future<List<rows.Circle>> fetchCircles(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final data = await client.circle.select().inFilter(rows.Circle.c_id, ids);
    return rows.Circle.converter(data);
  }

  /// Every member row of the circles in [circleIds].
  Future<List<rows.CircleMember>> fetchMembersOf(List<String> circleIds) async {
    if (circleIds.isEmpty) return const [];
    final data = await client.circle_member.select().inFilter(
      rows.CircleMember.c_circleId,
      circleIds,
    );
    return rows.CircleMember.converter(data);
  }

  /// Profiles whose ids are in [ids].
  Future<List<rows.Profile>> fetchProfiles(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final data = await client.profiles.select().inFilter(
      rows.Profile.c_id,
      ids,
    );
    return rows.Profile.converter(data);
  }

  /// Invitations sent for [eventId].
  Future<List<rows.EventInvitation>> fetchInvitations(String eventId) async {
    final data = await client.event_invitation.select().eq(
      rows.EventInvitation.c_eventId,
      eventId,
    );
    return rows.EventInvitation.converter(data);
  }

  /// Circles the event is shared with.
  Future<List<rows.EventCircle>> fetchEventCircles(String eventId) async {
    final data = await client.event_circle.select().eq(
      rows.EventCircle.c_eventId,
      eventId,
    );
    return rows.EventCircle.converter(data);
  }

  /// Deletes the invitations to [eventId] for [userIds].
  Future<void> deleteInvitations(String eventId, List<String> userIds) async {
    if (userIds.isEmpty) return;
    await client.event_invitation
        .delete()
        .eq(rows.EventInvitation.c_eventId, eventId)
        .inFilter(rows.EventInvitation.c_userId, userIds);
  }

  /// Unshares [eventId] from [circleIds].
  Future<void> deleteEventCircles(
    String eventId,
    List<String> circleIds,
  ) async {
    if (circleIds.isEmpty) return;
    await client.event_circle
        .delete()
        .eq(rows.EventCircle.c_eventId, eventId)
        .inFilter(rows.EventCircle.c_circleId, circleIds);
  }

  /// One unanswered invitation to [eventId] per id in [userIds].
  Future<void> insertInvitations(String eventId, List<String> userIds) async {
    if (userIds.isEmpty) return;
    await client.event_invitation.insert([
      for (final userId in userIds)
        rows.EventInvitation.insert(userId: userId, eventId: eventId),
    ]);
  }

  /// Shares [eventId] with every circle in [circleIds].
  Future<void> insertEventCircles(
    String eventId,
    List<String> circleIds,
  ) async {
    if (circleIds.isEmpty) return;
    await client.event_circle.insert([
      for (final circleId in circleIds)
        rows.EventCircle.insert(eventId: eventId, circleId: circleId),
    ]);
  }
}
