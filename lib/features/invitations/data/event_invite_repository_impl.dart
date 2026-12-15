import '../domain/event_invite_repository.dart';
import '../domain/invite_options.dart';
import 'event_invite_mapper.dart';
import 'event_invite_remote_data_source.dart';

/// [EventInviteRepository] backed by Supabase.
class SupabaseEventInviteRepository implements EventInviteRepository {
  SupabaseEventInviteRepository(this._source, this._mapper);

  final EventInviteRemoteDataSource _source;
  final EventInviteMapper _mapper;

  @override
  Future<InviteOptions> fetchOptions(String userId) async {
    final (friendships, owned, memberships) = await (
      _source.fetchFriendships(userId),
      _source.fetchOwnedCircles(userId),
      _source.fetchMemberships(userId),
    ).wait;

    // Circles the user belongs to without owning them still have to be read.
    final ownedIds = {for (final circle in owned) circle.id};
    final joinedIds = {
      for (final membership in memberships)
        if (!ownedIds.contains(membership.circleId)) membership.circleId,
    }.toList();
    final joined = await _source.fetchCircles(joinedIds);

    final circles = [...owned, ...joined];
    final members = await _source.fetchMembersOf([
      for (final circle in circles) circle.id,
    ]);

    final profiles = await _source.fetchProfiles(
      {
        ..._mapper.friendIds(userId, friendships),
        for (final member in members) member.userId,
      }.where((id) => id != userId).toList(),
    );

    return _mapper.toOptions(
      userId: userId,
      friendships: friendships,
      circles: circles,
      members: members,
      profiles: profiles,
    );
  }

  @override
  Future<void> invite({
    required String eventId,
    Set<String> friendIds = const {},
    Set<String> circleIds = const {},
  }) async {
    await _source.insertInvitations(eventId, friendIds.toList());
    await _source.insertEventCircles(eventId, circleIds.toList());
  }

  @override
  Future<InviteSelection> fetchSelection(String eventId) async {
    final (invitations, circles) = await (
      _source.fetchInvitations(eventId),
      _source.fetchEventCircles(eventId),
    ).wait;
    return _mapper.toSelection(invitations: invitations, eventCircles: circles);
  }

  @override
  Future<void> updateSelection({
    required String eventId,
    required InviteSelection initial,
    required InviteSelection next,
  }) async {
    final addedFriends = next.friendIds.difference(initial.friendIds).toList();
    final removedFriends = initial.friendIds
        .difference(next.friendIds)
        .toList();
    final addedCircles = next.circleIds.difference(initial.circleIds).toList();
    final removedCircles = initial.circleIds
        .difference(next.circleIds)
        .toList();

    await _source.insertInvitations(eventId, addedFriends);
    await _source.deleteInvitations(eventId, removedFriends);
    await _source.insertEventCircles(eventId, addedCircles);
    await _source.deleteEventCircles(eventId, removedCircles);
  }
}
