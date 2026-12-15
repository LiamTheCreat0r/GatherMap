import '../../../core/state/base_controller.dart';
import '../domain/event_invite_repository.dart';
import '../domain/invite_options.dart';

/// State of the invite page: who can be invited, who is ticked, and the save.
///
/// In create mode the page starts with nothing ticked and sends the selection.
/// In edit mode it starts from the event's stored selection and saves only the
/// difference. One controller per page visit.
class EventInviteController extends BaseController {
  EventInviteController(this._repository);

  final EventInviteRepository _repository;

  InviteOptions _options = const InviteOptions();
  final Set<String> _friendIds = {};
  final Set<String> _circleIds = {};
  final Set<String> _initialFriendIds = {};
  final Set<String> _initialCircleIds = {};
  bool _editing = false;

  /// Friends and circles that can be invited.
  InviteOptions get options => _options;

  /// True when the page was loaded for an event that already has invitations.
  bool get isEditing => _editing;

  /// How many friends and circles are ticked.
  int get selectionCount => _friendIds.length + _circleIds.length;

  /// Ticks that differ from the stored selection, in edit mode.
  int get changeCount {
    var count = 0;
    for (final id in {..._initialFriendIds, ..._friendIds}) {
      if (_initialFriendIds.contains(id) != _friendIds.contains(id)) count++;
    }
    for (final id in {..._initialCircleIds, ..._circleIds}) {
      if (_initialCircleIds.contains(id) != _circleIds.contains(id)) count++;
    }
    return count;
  }

  /// Stored invitations and circle shares that saving would remove.
  int get removalCount =>
      _initialFriendIds.where((id) => !_friendIds.contains(id)).length +
      _initialCircleIds.where((id) => !_circleIds.contains(id)).length;

  /// True when editing would change at least one invitation or circle share.
  bool get hasChanges => changeCount > 0;

  bool isFriendSelected(String id) => _friendIds.contains(id);

  bool isCircleSelected(String id) => _circleIds.contains(id);

  /// Loads who [userId] can invite, for a new event.
  Future<void> load(String userId) => runAction(() async {
    final options = await _repository.fetchOptions(userId);
    _options = options;
    _editing = false;
    _initialFriendIds.clear();
    _initialCircleIds.clear();
    _friendIds.clear();
    _circleIds.clear();
  });

  /// Loads who [userId] can invite and pre-ticks the selection already stored
  /// for [eventId].
  ///
  /// Invitations and circle shares that are not in [options] (a guest who is
  /// no longer a friend, say) are left alone: they are neither shown nor
  /// removed when saving.
  Future<void> loadForEdit({required String userId, required String eventId}) =>
      runAction(() async {
        final (options, selection) = await (
          _repository.fetchOptions(userId),
          _repository.fetchSelection(eventId),
        ).wait;

        final friendIds = {for (final friend in options.friends) friend.id};
        final circleIds = {for (final circle in options.circles) circle.id};

        _options = options;
        _editing = true;
        _initialFriendIds
          ..clear()
          ..addAll(selection.friendIds.where(friendIds.contains));
        _initialCircleIds
          ..clear()
          ..addAll(selection.circleIds.where(circleIds.contains));
        _friendIds
          ..clear()
          ..addAll(_initialFriendIds);
        _circleIds
          ..clear()
          ..addAll(_initialCircleIds);
      });

  void toggleFriend(String id) {
    if (!_friendIds.remove(id)) _friendIds.add(id);
    notifySafely();
  }

  void toggleCircle(String id) {
    if (!_circleIds.remove(id)) _circleIds.add(id);
    notifySafely();
  }

  /// Sends the ticked invitations for a new [eventId].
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

  /// Saves the difference between the stored selection and the current ticks.
  ///
  /// Returns `true` once saved, or straight away when nothing changed; `false`
  /// when the request failed, with [error] filled in.
  Future<bool> save(String eventId) async {
    if (!hasChanges) return true;
    final saved = await runQuery<bool>(() async {
      await _repository.updateSelection(
        eventId: eventId,
        initial: InviteSelection(
          friendIds: {..._initialFriendIds},
          circleIds: {..._initialCircleIds},
        ),
        next: InviteSelection(
          friendIds: {..._friendIds},
          circleIds: {..._circleIds},
        ),
      );
      return true;
    });
    if (saved ?? false) {
      _initialFriendIds
        ..clear()
        ..addAll(_friendIds);
      _initialCircleIds
        ..clear()
        ..addAll(_circleIds);
      notifySafely();
    } else {
      await _refreshBaseline(eventId);
    }
    return saved ?? false;
  }

  /// Re-reads what is stored for [eventId] after a failed [save], keeping the
  /// current ticks.
  ///
  /// The save is several writes, so some may have landed before the failure;
  /// without this a retry would insert them again and hit the unique index.
  /// A failed refresh leaves the baseline as it was.
  Future<void> _refreshBaseline(String eventId) async {
    final InviteSelection stored;
    try {
      stored = await _repository.fetchSelection(eventId);
    } on Object {
      return;
    }
    final friendIds = {for (final friend in _options.friends) friend.id};
    final circleIds = {for (final circle in _options.circles) circle.id};
    _initialFriendIds
      ..clear()
      ..addAll(stored.friendIds.where(friendIds.contains));
    _initialCircleIds
      ..clear()
      ..addAll(stored.circleIds.where(circleIds.contains));
    notifySafely();
  }
}
