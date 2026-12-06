import '../../../core/state/base_controller.dart';
import '../domain/event_invite_repository.dart';
import '../domain/invite_options.dart';

/// State of the invite page shown after an event is created: who can be
/// invited, who is ticked, and the send.
///
/// One controller per page visit, so a fresh visit always starts with nothing
/// ticked.
class EventInviteController extends BaseController {
  EventInviteController(this._repository);

  final EventInviteRepository _repository;

  InviteOptions _options = const InviteOptions();
  final Set<String> _friendIds = {};
  final Set<String> _circleIds = {};

  /// Friends and circles that can be invited.
  InviteOptions get options => _options;

  /// How many friends and circles are ticked.
  int get selectionCount => _friendIds.length + _circleIds.length;

  bool isFriendSelected(String id) => _friendIds.contains(id);

  bool isCircleSelected(String id) => _circleIds.contains(id);

  /// Loads who [userId] can invite.
  Future<void> load(String userId) => runAction(() async {
    _options = await _repository.fetchOptions(userId);
  });

  void toggleFriend(String id) {
    if (!_friendIds.remove(id)) _friendIds.add(id);
    notifySafely();
  }

  void toggleCircle(String id) {
    if (!_circleIds.remove(id)) _circleIds.add(id);
    notifySafely();
  }

  /// Sends the ticked invitations for [eventId].
  ///
  /// Returns `true` once they are stored, or straight away when nothing is
  /// ticked; `false` when the request failed, with [error] filled in.
  Future<bool> send(String eventId) async {
    if (selectionCount == 0) return true;
    final sent = await runQuery<bool>(() async {
      await _repository.invite(
        eventId: eventId,
        friendIds: {..._friendIds},
        circleIds: {..._circleIds},
      );
      return true;
    });
    return sent ?? false;
  }
}
