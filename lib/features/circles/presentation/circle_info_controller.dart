import '../../../core/error/describe_error.dart';
import '../../../core/state/base_controller.dart';
import '../domain/circle.dart';
import '../domain/circle_repository.dart';

/// A circle's members and what the viewer may do with them.
///
/// The owner renames, adds their friends, removes members and deletes the
/// circle; a member can only leave. One controller per page visit.
class CircleInfoController extends BaseController {
  CircleInfoController(
    this._repository, {
    required this.circleId,
    required this.viewerId,
  });

  final CircleRepository _repository;
  final String circleId;

  /// The signed-in user.
  final String viewerId;

  CircleDetails? _details;
  bool _loaded = false;
  List<CirclePerson> _friends = const [];
  bool _busy = false;
  String? _actionError;

  /// The circle, once loaded; `null` after a load when it is gone.
  CircleDetails? get details => _details;

  bool get hasLoaded => _loaded;

  bool get isOwner => _details?.isOwner(viewerId) ?? false;

  /// True while a write is running; actions are disabled meanwhile.
  bool get isBusy => _busy;

  /// Why the last write failed, kept apart from the load [error].
  String? get actionError => _actionError;

  /// The owner's friends who are not in the circle yet.
  List<CirclePerson> get addableFriends {
    final details = _details;
    if (details == null) return const [];
    return [
      for (final friend in _friends)
        if (!details.hasMember(friend.id)) friend,
    ];
  }

  /// Loads the circle, and for its owner their friends.
  Future<void> load() => runAction(() async {
    final details = await _repository.fetch(circleId);
    _details = details;
    _loaded = true;
    if (details != null && details.isOwner(viewerId)) {
      _friends = await _repository.fetchFriends(viewerId);
    }
  });

  Future<bool> rename(String name) async {
    final error = CircleRules.nameError(name);
    if (error != null) {
      _actionError = error;
      notifySafely();
      return false;
    }
    return _act(() => _repository.rename(circleId, name.trim()));
  }

  Future<bool> addMembers(Set<String> userIds) async {
    if (userIds.isEmpty) return true;
    return _act(() => _repository.addMembers(circleId, userIds));
  }

  Future<bool> removeMember(String userId) =>
      _act(() => _repository.removeMember(circleId, userId));

  /// Leaves the circle; the page then closes, so nothing is reloaded.
  Future<bool> leave() =>
      _act(() => _repository.removeMember(circleId, viewerId), reload: false);

  /// Deletes the circle; the page then closes, so nothing is reloaded.
  Future<bool> delete() =>
      _act(() => _repository.delete(circleId), reload: false);

  void clearActionError() {
    if (_actionError == null) return;
    _actionError = null;
    notifySafely();
  }

  Future<bool> _act(
    Future<void> Function() operation, {
    bool reload = true,
  }) async {
    if (_busy) return false;
    _busy = true;
    _actionError = null;
    notifySafely();
    try {
      await operation();
      if (reload) await load();
      return true;
    } on Object catch (error) {
      _actionError = describeError(error);
      return false;
    } finally {
      _busy = false;
      notifySafely();
    }
  }
}
