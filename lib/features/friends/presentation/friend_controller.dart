import 'dart:async';

import '../../../core/logging/logs.dart';
import '../../../core/state/base_controller.dart';
import '../domain/friend_repository.dart';
import '../domain/friendship.dart';
import '../domain/person.dart';

/// People search, the signed-in user's friend graph and the people they
/// blocked.
///
/// Follows the session like `ProfileController`: [syncSession] is called from
/// the provider scope on every auth change and loads the user's friendships
/// and blocks. While someone is signed in it follows
/// [FriendRepository.watchChanges] and quietly reloads the graph
/// [refreshDelay] after a burst of changes, so requests, acceptances and
/// unfriends made by other people show up without a refresh.
/// Search results are kept apart from the graph, and [relationTo] combines the
/// two to decide which action each result offers.
class FriendController extends BaseController {
  FriendController(
    this._repository, {
    this.refreshDelay = const Duration(milliseconds: 300),
  });

  final FriendRepository _repository;

  /// How long to wait after a realtime change before reloading.
  final Duration refreshDelay;

  /// Shortest query worth sending; shorter ones just clear the results.
  static const int minQueryLength = 2;

  String? _userId;
  List<Friendship> _friendships = const [];
  List<String> _blockedIds = const [];

  /// Who the ids of [_friendships] and [_blockedIds] are.
  Map<String, Person> _people = const {};

  String _query = '';
  List<Person> _results = const [];
  bool _searching = false;
  int _searchToken = 0;
  int _loadToken = 0;
  final Set<String> _busy = {};
  StreamSubscription<void>? _changes;
  Timer? _refresh;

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
            from: _personFor(friendship.requesterId),
          ),
    ];
  }

  /// Accepted friends, by name.
  List<Person> get friends {
    final me = _userId;
    if (me == null) return const [];
    return [
      for (final friendship in _friendships)
        if (!friendship.isPending) _personFor(friendship.otherThan(me)),
    ]..sort(_byName);
  }

  /// People the user blocked, most recent first.
  List<Person> get blockedPeople => [
    for (final id in _blockedIds) _personFor(id),
  ];

  /// Whether the user blocked [personId].
  bool hasBlocked(String personId) => _blockedIds.contains(personId);

  Person _personFor(String id) => _people[id] ?? Person(id: id);

  static int _byName(Person a, Person b) =>
      a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());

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

  /// How the user stands with [personId]. A block wins over anything else.
  FriendRelation relationTo(String personId) {
    if (hasBlocked(personId)) return FriendRelation.blocked;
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
    _blockedIds = const [];
    _people = const {};
    _query = '';
    _results = const [];
    _searching = false;
    _searchToken++;
    _loadToken++;
    _busy.clear();
    _stopFollowing();

    scheduleMicrotask(() {
      if (_userId != userId) return;
      clearError();
      notifySafely();
      if (userId != null) {
        _follow();
        unawaited(load());
      }
    });
  }

  void _follow() {
    _changes = _repository.watchChanges().listen(
      (_) => _scheduleRefresh(),
      // The graph still works without realtime; it reloads on resume, after
      // the user's own actions and once the channel is joined again.
      onError: (Object error) =>
          Logs.warning('Realtime unavailable for friends', error),
    );
  }

  void _scheduleRefresh() {
    _refresh?.cancel();
    _refresh = Timer(refreshDelay, () => unawaited(_reloadQuietly()));
  }

  void _stopFollowing() {
    _refresh?.cancel();
    _refresh = null;
    unawaited(_changes?.cancel());
    _changes = null;
  }

  @override
  void dispose() {
    _stopFollowing();
    super.dispose();
  }

  /// Re-reads the graph in the background, e.g. when the app comes back to
  /// the foreground, where realtime changes may have been missed. Unlike
  /// [load] it shows no loading state and leaves [error] alone; see
  /// [_reloadQuietly].
  Future<void> refresh() {
    _refresh?.cancel();
    return _reloadQuietly();
  }

  /// Loads the user's friendships, their blocks, and who those people are.
  Future<void> load() {
    final me = _userId;
    if (me == null) return Future.value();
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _fetchGraph(me);
      if (token != _loadToken) return;
      _apply(loaded);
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
    _people = {..._people, person.id: person};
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

  /// Blocks [person]: any request or friendship with them goes (the database
  /// deletes it too), and they can no longer send a request.
  Future<void> block(Person person) => _act(person.id, () async {
    final me = _userId;
    if (me == null) return;
    await _repository.block(from: me, target: person.id);
    _friendships = _friendships
        .where((row) => !(row.involves(me) && row.involves(person.id)))
        .toList();
    _blockedIds = [person.id, ..._blockedIds.where((id) => id != person.id)];
    _people = {..._people, person.id: _people[person.id] ?? person};
  }, reloadOnFailure: true);

  /// Unblocks [person]. They are not friends again; either side may send a
  /// new request.
  Future<void> unblock(Person person) => _act(person.id, () async {
    final me = _userId;
    if (me == null) return;
    await _repository.unblock(from: me, target: person.id);
    _blockedIds = _blockedIds.where((id) => id != person.id).toList();
  }, reloadOnFailure: true);

  String _otherSide(Friendship friendship) {
    final me = _userId;
    return me == null ? friendship.requesterId : friendship.otherThan(me);
  }

  /// Runs a write for [personId], marking it busy meanwhile.
  ///
  /// With [reloadOnFailure], a refused write re-reads the graph without
  /// clearing the error (see [_reloadQuietly]): the usual cause is that the
  /// other person acted first, and the buttons should catch up with that.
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
      // A reload that started before this write landed would undo it.
      _loadToken++;
      _busy.remove(personId);
      notifySafely();
    }
    if (reloadOnFailure && hasError) await _reloadQuietly();
  }

  /// Re-reads the graph without going through the loading state and without
  /// clearing [error]: used after a refused write (the usual cause is that
  /// the other person acted first) and for realtime changes, so a reload in
  /// the background neither flickers nor hides a message on screen.
  Future<void> _reloadQuietly() async {
    final me = _userId;
    if (me == null) return;
    final token = ++_loadToken;
    try {
      final loaded = await _fetchGraph(me);
      if (token != _loadToken) return;
      _apply(loaded);
      notifySafely();
    } on Object {
      // The original failure is already on screen; a second one adds nothing.
    }
  }

  void _apply(_Graph loaded) {
    _friendships = loaded.friendships;
    _blockedIds = loaded.blockedIds;
    _people = loaded.people;
  }

  /// The friendships and blocks of [me], plus the people on the other end of
  /// them, in one go.
  Future<_Graph> _fetchGraph(String me) async {
    final friendships = await _repository.fetchFriendships(me);
    final blockedIds = await _repository.fetchBlockedIds(me);
    final ids = {
      for (final friendship in friendships) friendship.otherThan(me),
      ...blockedIds,
    }.toList();
    final people = await _repository.fetchPeople(ids);
    return (
      friendships: friendships,
      blockedIds: blockedIds,
      people: {for (final person in people) person.id: person},
    );
  }
}

typedef _Graph = ({
  List<Friendship> friendships,
  List<String> blockedIds,
  Map<String, Person> people,
});
