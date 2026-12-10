import 'package:gathermap/features/circles/domain/circle.dart';
import 'package:gathermap/features/circles/domain/circle_repository.dart';

/// An in-memory [CircleRepository] with the database's rules: only the owner
/// manages a circle, only their friends can be added, the owner cannot leave.
///
/// [viewerId] plays the signed-in user for those checks.
class FakeCircleRepository implements CircleRepository {
  FakeCircleRepository({
    required this.viewerId,
    List<CirclePerson> friends = const [],
    List<CircleDetails> circles = const [],
  }) : friends = [...friends],
       circles = {for (final circle in circles) circle.id: circle};

  final String viewerId;
  final List<CirclePerson> friends;
  final Map<String, CircleDetails> circles;

  Object? failNext;
  int _ids = 0;

  void _maybeFail() {
    final failure = failNext;
    if (failure == null) return;
    failNext = null;
    throw failure;
  }

  CirclePerson _person(String id) =>
      friends.where((f) => f.id == id).firstOrNull ??
      CirclePerson(id: id, displayName: id == viewerId ? 'Moi' : id);

  CircleDetails _require(String circleId) {
    final circle = circles[circleId];
    if (circle == null) throw const CircleException('Ce cercle n’existe plus.');
    return circle;
  }

  void _requireOwner(CircleDetails circle) {
    if (!circle.isOwner(viewerId)) {
      throw const CircleException('Action réservée au créateur.');
    }
  }

  @override
  Future<List<CirclePerson>> fetchFriends(String userId) async {
    _maybeFail();
    return [...friends];
  }

  @override
  Future<String> create({
    required String ownerId,
    required String name,
    Set<String> memberIds = const {},
  }) async {
    _maybeFail();
    final error = CircleRules.nameError(name);
    if (error != null) throw CircleException(error);
    final id = 'circle-${_ids++}';
    circles[id] = CircleDetails(
      id: id,
      name: name.trim(),
      ownerId: ownerId,
      members: [_person(ownerId), for (final m in memberIds) _person(m)],
    );
    return id;
  }

  @override
  Future<CircleDetails?> fetch(String circleId) async {
    _maybeFail();
    return circles[circleId];
  }

  @override
  Future<void> rename(String circleId, String name) async {
    _maybeFail();
    final circle = _require(circleId);
    _requireOwner(circle);
    circles[circleId] = CircleDetails(
      id: circle.id,
      name: name.trim(),
      ownerId: circle.ownerId,
      members: circle.members,
    );
  }

  @override
  Future<void> delete(String circleId) async {
    _maybeFail();
    _requireOwner(_require(circleId));
    circles.remove(circleId);
  }

  @override
  Future<void> addMembers(String circleId, Set<String> userIds) async {
    _maybeFail();
    final circle = _require(circleId);
    _requireOwner(circle);
    circles[circleId] = CircleDetails(
      id: circle.id,
      name: circle.name,
      ownerId: circle.ownerId,
      members: [...circle.members, for (final id in userIds) _person(id)],
    );
  }

  @override
  Future<void> removeMember(String circleId, String userId) async {
    _maybeFail();
    final circle = _require(circleId);
    final leaving = userId == viewerId;
    if (leaving && circle.isOwner(viewerId)) {
      throw const CircleException('Le créateur ne peut pas quitter.');
    }
    if (!leaving) _requireOwner(circle);
    circles[circleId] = CircleDetails(
      id: circle.id,
      name: circle.name,
      ownerId: circle.ownerId,
      members: [
        for (final m in circle.members)
          if (m.id != userId) m,
      ],
    );
  }
}
