import 'dart:async';

import 'package:gathermap/features/friends/domain/friend_repository.dart';
import 'package:gathermap/features/friends/domain/friendship.dart';
import 'package:gathermap/features/friends/domain/person.dart';

/// An in-memory [FriendRepository]: a people directory, a friend table and a
/// block table, with the same rules the database enforces (a block deletes
/// the pair's row; a blocked person cannot send a request to their blocker).
///
/// [failNext] makes the next write throw, and [searchGate] holds searches
/// until it completes, so a test can look at the in-flight state. [changes]
/// fires a realtime signal.
class FakeFriendRepository implements FriendRepository {
  FakeFriendRepository({
    List<Person> people = const [],
    List<Friendship> friendships = const [],
    List<(String, String)> blocks = const [],
  }) : people = [...people],
       friendships = [...friendships],
       blocks = [...blocks];

  final List<Person> people;
  final List<Friendship> friendships;

  /// `(blocker, blocked)` rows, most recent first.
  final List<(String, String)> blocks;

  Object? failNext;
  Completer<void>? searchGate;

  /// Holds [fetchFriendships] (after it read the rows) until completed, so a
  /// test can let a write overtake a reload.
  Completer<void>? fetchGate;

  final List<String> searches = [];
  int fetchCount = 0;
  int _ids = 0;

  void _maybeFail() {
    final failure = failNext;
    if (failure == null) return;
    failNext = null;
    throw failure;
  }

  @override
  Future<List<Person>> searchPeople(
    String query, {
    required String excludeId,
    int limit = 20,
  }) async {
    searches.add(query);
    final gate = searchGate;
    if (gate != null) await gate.future;
    final needle = query.toLowerCase();
    return people
        .where((person) => person.id != excludeId)
        .where(
          (person) => [
            person.username,
            person.name,
            person.surname,
          ].any((field) => field.toLowerCase().contains(needle)),
        )
        .take(limit)
        .toList();
  }

  @override
  Future<List<Friendship>> fetchFriendships(String userId) async {
    fetchCount++;
    final rows = friendships.where((row) => row.involves(userId)).toList();
    await fetchGate?.future;
    return rows;
  }

  @override
  Future<List<Person>> fetchPeople(List<String> ids) async =>
      people.where((person) => ids.contains(person.id)).toList();

  @override
  Future<Friendship> sendRequest({
    required String from,
    required String to,
  }) async {
    _maybeFail();
    if (blocks.contains((to, from))) {
      throw const FriendshipException(
        'Impossible d’envoyer une demande à cette personne.',
      );
    }
    final exists = friendships.any(
      (row) => row.involves(from) && row.involves(to),
    );
    if (exists) {
      throw const FriendshipException('Une demande existe déjà entre vous.');
    }
    final row = Friendship(
      id: 'new-${++_ids}',
      requesterId: from,
      addresseeId: to,
      status: FriendshipStatus.pending,
    );
    friendships.add(row);
    return row;
  }

  @override
  Future<Friendship> accept(String friendshipId) async {
    _maybeFail();
    final index = friendships.indexWhere((row) => row.id == friendshipId);
    if (index < 0) {
      throw const FriendshipException('Cette demande n’existe plus.');
    }
    final accepted = friendships[index].copyWith(
      status: FriendshipStatus.accepted,
    );
    friendships[index] = accepted;
    return accepted;
  }

  @override
  Future<void> remove(String friendshipId) async {
    _maybeFail();
    friendships.removeWhere((row) => row.id == friendshipId);
  }

  @override
  Future<List<String>> fetchBlockedIds(String userId) async => [
    for (final (blocker, blocked) in blocks)
      if (blocker == userId) blocked,
  ];

  @override
  Future<void> block({required String from, required String target}) async {
    _maybeFail();
    if (blocks.contains((from, target))) return;
    blocks.insert(0, (from, target));
    friendships.removeWhere(
      (row) => row.involves(from) && row.involves(target),
    );
  }

  @override
  Future<void> unblock({required String from, required String target}) async {
    _maybeFail();
    blocks.remove((from, target));
  }

  /// Fires a realtime signal, as if a row of `friend` or `blocked_user`
  /// changed; `changes.hasListener` tells whether the controller follows.
  final StreamController<void> changes = StreamController<void>.broadcast();

  @override
  Stream<void> watchChanges() => changes.stream;
}

const me = Person(
  id: 'me',
  username: 'camille_d',
  name: 'Camille',
  surname: 'Durand',
);
const lea = Person(
  id: 'lea',
  username: 'lea_m',
  name: 'Léa',
  surname: 'Martin',
  city: 'Toulouse',
);
const hugo = Person(
  id: 'hugo',
  username: 'hugo_b',
  name: 'Hugo',
  surname: 'Bernard',
);
const ines = Person(
  id: 'ines',
  username: 'ines_r',
  name: 'Inès',
  surname: 'Roux',
);
const marc = Person(
  id: 'marc',
  username: 'marc_l',
  name: 'Marc',
  surname: 'Lefèvre',
);
