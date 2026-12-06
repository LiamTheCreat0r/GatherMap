import 'dart:async';

import '../../../core/state/base_controller.dart';
import '../domain/friend_repository.dart';
import '../domain/friendship.dart';
import '../domain/person.dart';

/// People search and the signed-in user's friend graph.
///
/// Follows the session like `ProfileController`: [syncSession] is called from
/// the provider scope on every auth change and loads the user's friendships.
/// Search results are kept apart from the graph, and [relationTo] combines the
/// two to decide which action each result offers.
class FriendController extends BaseController {
  FriendController(this._repository);

  final FriendRepository _repository;

  /// Shortest query worth sending; shorter ones just clear the results.
  static const int minQueryLength = 2;

  String? _userId;
  List<Friendship> _friendships = const [];
  Map<String, Person> _requesters = const {};

  String _query = '';
  List<Person> _results = const [];
  bool _searching = false;
  int _searchToken = 0;
  int _loadToken = 0;
  final Set<String> _busy = {};

  /// The signed-in user the graph belongs to, or `null` when signed out.
  String? get userId => _userId;

  /// Every row involving the user, pending or accepted.
  List<Friendship> get friendships => List.unmodifiable(_friendships);

  /// The text the results were asked for.
  String get query => _query;

  /// True once [query] is long enough to have been sent.
  bool get hasQuery => _query.trim().length >= minQueryLength;

  /// People matching [query].
  List<Person> get results => List.unmodifiable(_results);

  /// True while a search is in flight.
  bool get isSearching => _searching;

  /// Pending requests other people sent to the user, newest first.
  List<FriendRequest> get incomingRequests {
    final me = _userId;
    if (me == null) return const [];
    return [
      for (final friendship in _friendships)
        if (friendship.isPending && friendship.addresseeId == me)
          FriendRequest(
            friendship: friendship,
            from:
                _requesters[friendship.requesterId] ??
                Person(id: friendship.requesterId),
          ),
    ];
  }

  /// The row linking the user to [personId], if any.
  Friendship? friendshipWith(String personId) {
    final me = _userId;
    if (me == null) return null;
    for (final friendship in _friendships) {
      if (friendship.involves(me) && friendship.otherThan(me) == personId) {
        return friendship;
      }
    }
    return null;
  }

  /// How the user stands with [personId].
  FriendRelation relationTo(String personId) {
    final me = _userId;
    final friendship = friendshipWith(personId);
    if (me == null || friendship == null) return FriendRelation.none;
    return friendship.relationFor(me);
  }

  /// True while an action on [personId] is in flight, so its button can be
  /// disabled instead of firing twice.
  bool isBusy(String personId) => _busy.contains(personId);

  /// Points the controller at a new signed-in user.
  ///
  /// Called from a provider `update`, i.e. during a build, so the reset is
  /// announced and the load started from a microtask.
  void syncSession(String? userId) {
    if (userId == _userId) return;
    _userId = userId;
    _friendships = const [];
    _requesters = const {};
    _query = '';
    _results = const [];
    _searching = false;
    _searchToken++;
    _loadToken++;
    _busy.clear();

    scheduleMicrotask(() {
      if (_userId != userId) return;
      clearError();
      notifySafely();
      if (userId != null) unawaited(load());
    });
  }

  /// Loads the user's friendships and who sent the pending requests.
  Future<void> load() {
    final me = _userId;
    if (me == null) return Future.value();
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _fetchGraph(me);
      if (token != _loadToken) return;
      _friendships = loaded.friendships;
      _requesters = loaded.requesters;
    });
  }

  /// Runs a people search for [text]. Responses to an older query are
  /// dropped, so typing fast never shows stale results.
  Future<void> search(String text) async {
    _query = text;
    final token = ++_searchToken;
    final me = _userId;

    if (!hasQuery || me == null) {
      _results = const [];
      _searching = false;
      notifySafely();
      return;
    }

    _searching = true;
    notifySafely();
    final found = await runQuery(
      () => _repository.searchPeople(text.trim(), excludeId: me),
    );
    if (token != _searchToken) return;
    _searching = false;
    if (found != null) _results = found;
    notifySafely();
  }

  /// Sends [person] a friend request.
  Future<void> sendRequest(Person person) => _act(person.id, () async {
    final me = _userId;
    if (me == null) return;
    final sent = await _repository.sendRequest(from: me, to: person.id);
    _friendships = [sent, ..._friendships];
  }, reloadOnFailure: true);

  /// Accepts the pending request [friendship].
  Future<void> accept(Friendship friendship) =>
      _act(_otherSide(friendship), () async {
        final accepted = await _repository.accept(friendship.id);
        _friendships = [
          for (final row in _friendships)
            row.id == friendship.id ? accepted : row,
        ];
      }, reloadOnFailure: true);

  /// Deletes [friendship]: declines a received request, cancels a sent one,
  /// or ends a friendship.
  Future<void> remove(Friendship friendship) =>
      _act(_otherSide(friendship), () async {
        await _repository.remove(friendship.id);
        _friendships = _friendships
            .where((row) => row.id != friendship.id)
            .toList();
      });

  String _otherSide(Friendship friendship) {
    final me = _userId;
    return me == null ? friendship.requesterId : friendship.otherThan(me);
  }

  /// Runs a write for [personId], marking it busy meanwhile.
  ///
  /// With [reloadOnFailure], a refused write re-reads the graph without
  /// clearing the error: the usual cause is that the other person acted
  /// first, and the buttons should catch up with that.
  Future<void> _act(
    String personId,
    Future<void> Function() operation, {
    bool reloadOnFailure = false,
  }) async {
    if (_busy.contains(personId)) return;
    _busy.add(personId);
    notifySafely();
    try {
      await runAction(operation);
    } finally {
      _busy.remove(personId);
      notifySafely();
    }
    if (reloadOnFailure && hasError) await _reloadKeepingError();
  }

  Future<void> _reloadKeepingError() async {
    final me = _userId;
    if (me == null) return;
    final token = ++_loadToken;
    try {
      final loaded = await _fetchGraph(me);
      if (token != _loadToken) return;
      _friendships = loaded.friendships;
      _requesters = loaded.requesters;
      notifySafely();
    } on Object {
      // The original failure is already on screen; a second one adds nothing.
    }
  }

  Future<({List<Friendship> friendships, Map<String, Person> requesters})>
  _fetchGraph(String me) async {
    final friendships = await _repository.fetchFriendships(me);
    final requesterIds = {
      for (final friendship in friendships)
        if (friendship.isPending && friendship.addresseeId == me)
          friendship.requesterId,
    }.toList();
    final people = await _repository.fetchPeople(requesterIds);
    return (
      friendships: friendships,
      requesters: {for (final person in people) person.id: person},
    );
  }
}
