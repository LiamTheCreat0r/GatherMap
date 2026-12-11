import '../domain/circle.dart';
import '../domain/circle_repository.dart';
import 'circle_mapper.dart';
import 'circle_remote_data_source.dart';

/// [CircleRepository] backed by Supabase.
class SupabaseCircleRepository implements CircleRepository {
  SupabaseCircleRepository(this._source, this._mapper);

  final CircleRemoteDataSource _source;
  final CircleMapper _mapper;

  @override
  Future<List<CirclePerson>> fetchFriends(String userId) => _guard(() async {
    final friendships = await _source.fetchFriendships(userId);
    final profiles = await _source.fetchProfiles(
      _mapper.friendIds(userId, friendships),
    );
    return _mapper.toPeople(profiles);
  });

  @override
  Future<String> create({
    required String ownerId,
    required String name,
    Set<String> memberIds = const {},
  }) => _guard(() async {
    final circle = await _source.insertCircle(
      ownerId: ownerId,
      name: name.trim(),
    );
    try {
      await _source.insertMembers(
        circle.id,
        memberIds.where((id) => id != ownerId).toList(),
      );
    } on Object {
      // Don't leave a half-made circle behind.
      try {
        await _source.deleteCircle(circle.id);
      } on Object {
        // The original failure is the one worth reporting.
      }
      rethrow;
    }
    return circle.id;
  });

  @override
  Future<CircleDetails?> fetch(String circleId) => _guard(() async {
    final circle = await _source.fetchCircle(circleId);
    if (circle == null) return null;
    final members = await _source.fetchMembers(circleId);
    final profiles = await _source.fetchProfiles(
      {for (final member in members) member.userId}.toList(),
    );
    return _mapper.toDetails(circle, members: members, profiles: profiles);
  });

  @override
  Future<void> rename(String circleId, String name) => _guard(() async {
    final updated = await _source.updateName(circleId, name.trim());
    if (updated == 0) {
      throw const CircleException(
        'Seul le créateur du cercle peut le renommer.',
      );
    }
  });

  @override
  Future<void> delete(String circleId) => _guard(() async {
    final deleted = await _source.deleteCircle(circleId);
    if (deleted == 0) {
      throw const CircleException(
        'Seul le créateur du cercle peut le supprimer.',
      );
    }
  });

  @override
  Future<void> addMembers(String circleId, Set<String> userIds) =>
      _guard(() => _source.insertMembers(circleId, userIds.toList()));

  @override
  Future<void> removeMember(String circleId, String userId) => _guard(() async {
    final removed = await _source.deleteMember(circleId, userId);
    if (removed == 0) {
      throw const CircleException(
        'Impossible de retirer cette personne du cercle.',
      );
    }
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on Object catch (error) {
      throw _mapper.mapError(error);
    }
  }
}
