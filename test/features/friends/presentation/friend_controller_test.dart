import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/friends/domain/friendship.dart';
import 'package:gathermap/features/friends/presentation/friend_controller.dart';

import '../../../support/fake_friend_repository.dart';

/// A controller signed in as [me], with its first load finished.
Future<FriendController> signedIn(FakeFriendRepository repository) async {
  final controller = FriendController(repository, refreshDelay: Duration.zero);
  addTearDown(controller.dispose);
  controller.syncSession(me.id);
  // syncSession starts the load from a microtask.
  await pumpEventQueue();
  return controller;
}

void main() {
  group('session', () {
    test('signing in loads the graph and who sent the requests', () async {
      final repository = FakeFriendRepository(
        people: [lea, hugo],
        friendships: const [
          Friendship(
            id: 'f-1',
            requesterId: 'lea',
            addresseeId: 'me',
            status: FriendshipStatus.pending,
          ),
          Friendship(
            id: 'f-2',
            requesterId: 'me',
            addresseeId: 'hugo',
            status: FriendshipStatus.pending,
          ),
        ],
      );

      final controller = await signedIn(repository);

      expect(controller.status, ControllerStatus.ready);
      expect(controller.friendships, hasLength(2));
      // Only the request addressed to me is incoming.
      expect(controller.incomingRequests, hasLength(1));
      expect(controller.incomingRequests.single.from, lea);
    });

    test('signing out clears everything without a query', () async {
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: const [
          Friendship(
            id: 'f-1',
            requesterId: 'lea',
            addresseeId: 'me',
            status: FriendshipStatus.pending,
          ),
        ],
      );
      final controller = await signedIn(repository);
      await controller.search('lea');
      final loads = repository.fetchCount;

      controller.syncSession(null);
      await pumpEventQueue();

      expect(controller.friendships, isEmpty);
      expect(controller.incomingRequests, isEmpty);
      expect(controller.results, isEmpty);
      expect(controller.query, isEmpty);
      expect(repository.fetchCount, loads);
    });

    test('the same user again does not reload', () async {
      final repository = FakeFriendRepository();
      final controller = await signedIn(repository);

      controller.syncSession(me.id);
      await pumpEventQueue();

      expect(repository.fetchCount, 1);
    });
  });

  group('relationTo', () {
    test('reads each row from my side', () async {
      final repository = FakeFriendRepository(
        people: [lea, hugo, ines, marc],
        friendships: const [
          Friendship(
            id: 'f-1',
            requesterId: 'me',
            addresseeId: 'lea',
            status: FriendshipStatus.pending,
          ),
          Friendship(
            id: 'f-2',
            requesterId: 'hugo',
            addresseeId: 'me',
            status: FriendshipStatus.pending,
          ),
          Friendship(
            id: 'f-3',
            requesterId: 'ines',
            addresseeId: 'me',
            status: FriendshipStatus.accepted,
          ),
        ],
      );
      final controller = await signedIn(repository);

      expect(controller.relationTo('lea'), FriendRelation.requestSent);
      expect(controller.relationTo('hugo'), FriendRelation.requestReceived);
      expect(controller.relationTo('ines'), FriendRelation.friends);
      expect(controller.relationTo('marc'), FriendRelation.none);
    });
  });

  group('search', () {
    test('a query shorter than two letters clears without asking', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);

      await controller.search('l');

      expect(controller.hasQuery, isFalse);
      expect(controller.results, isEmpty);
      expect(repository.searches, isEmpty);
    });

    test('returns matches and never myself', () async {
      final repository = FakeFriendRepository(people: [me, lea, marc]);
      final controller = await signedIn(repository);

      await controller.search('  ma ');

      expect(repository.searches, ['ma']);
      expect(controller.results.map((person) => person.id), ['lea', 'marc']);
      expect(controller.isSearching, isFalse);
    });

    test('a slow answer to an older query is dropped', () async {
      final repository = FakeFriendRepository(people: [lea, hugo]);
      final controller = await signedIn(repository);

      final gate = repository.searchGate = Completer<void>();
      final first = controller.search('lea');
      expect(controller.isSearching, isTrue);

      repository.searchGate = null;
      await controller.search('hugo');
      gate.complete();
      await first;

      expect(controller.query, 'hugo');
      expect(controller.results.map((person) => person.id), ['hugo']);
    });
  });

  group('requests', () {
    test('sending one makes the person "requested"', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);

      await controller.sendRequest(lea);

      expect(controller.relationTo('lea'), FriendRelation.requestSent);
      expect(repository.friendships.single.requesterId, 'me');
      expect(repository.friendships.single.addresseeId, 'lea');
      expect(controller.isBusy('lea'), isFalse);
    });

    test('a refused request shows why and catches up with the table', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);
      // Léa asked first, after our list was loaded.
      repository.friendships.add(
        const Friendship(
          id: 'f-9',
          requesterId: 'lea',
          addresseeId: 'me',
          status: FriendshipStatus.pending,
        ),
      );

      await controller.sendRequest(lea);

      expect(controller.error, 'Une demande existe déjà entre vous.');
      expect(controller.relationTo('lea'), FriendRelation.requestReceived);
    });

    test('accepting turns the request into a friendship', () async {
      const request = Friendship(
        id: 'f-1',
        requesterId: 'lea',
        addresseeId: 'me',
        status: FriendshipStatus.pending,
      );
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: [request],
      );
      final controller = await signedIn(repository);

      await controller.accept(request);

      expect(controller.relationTo('lea'), FriendRelation.friends);
      expect(controller.incomingRequests, isEmpty);
    });

    test('declining removes the row', () async {
      const request = Friendship(
        id: 'f-1',
        requesterId: 'lea',
        addresseeId: 'me',
        status: FriendshipStatus.pending,
      );
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: [request],
      );
      final controller = await signedIn(repository);

      await controller.remove(request);

      expect(controller.relationTo('lea'), FriendRelation.none);
      expect(repository.friendships, isEmpty);
    });

    test('a failed removal keeps the row and reports the error', () async {
      const sent = Friendship(
        id: 'f-1',
        requesterId: 'me',
        addresseeId: 'lea',
        status: FriendshipStatus.pending,
      );
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: [sent],
      );
      final controller = await signedIn(repository);
      repository.failNext = const FriendshipException('Hors ligne');

      await controller.remove(sent);

      expect(controller.error, 'Hors ligne');
      expect(controller.relationTo('lea'), FriendRelation.requestSent);
    });
  });

  group('friends list', () {
    test('lists accepted friends by name, not pending requests', () async {
      final repository = FakeFriendRepository(
        people: [lea, hugo, ines],
        friendships: const [
          Friendship(
            id: 'f-1',
            requesterId: 'me',
            addresseeId: 'lea',
            status: FriendshipStatus.accepted,
          ),
          Friendship(
            id: 'f-2',
            requesterId: 'hugo',
            addresseeId: 'me',
            status: FriendshipStatus.accepted,
          ),
          Friendship(
            id: 'f-3',
            requesterId: 'ines',
            addresseeId: 'me',
            status: FriendshipStatus.pending,
          ),
        ],
      );

      final controller = await signedIn(repository);

      expect(controller.friends, [hugo, lea]);
    });

    test('a request sent then accepted shows the person by name', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);

      await controller.sendRequest(lea);
      // Léa accepts on her side; the next load picks it up.
      await repository.accept(repository.friendships.single.id);
      await controller.load();

      expect(controller.friends, [lea]);
    });
  });

  group('blocking', () {
    const friendship = Friendship(
      id: 'f-1',
      requesterId: 'lea',
      addresseeId: 'me',
      status: FriendshipStatus.accepted,
    );

    test('loads who the user blocked, with their names', () async {
      final repository = FakeFriendRepository(
        people: [lea, hugo],
        blocks: const [('me', 'hugo'), ('lea', 'me')],
      );

      final controller = await signedIn(repository);

      // Only my own blocks; Léa blocking me is not mine to see.
      expect(controller.blockedPeople, [hugo]);
      expect(controller.relationTo('hugo'), FriendRelation.blocked);
      expect(controller.relationTo('lea'), FriendRelation.none);
    });

    test('blocking a friend ends the friendship', () async {
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: const [friendship],
      );
      final controller = await signedIn(repository);
      expect(controller.friends, [lea]);

      await controller.block(lea);

      expect(controller.friends, isEmpty);
      expect(controller.friendships, isEmpty);
      expect(controller.blockedPeople, [lea]);
      expect(controller.relationTo('lea'), FriendRelation.blocked);
      expect(repository.blocks, [('me', 'lea')]);
      expect(repository.friendships, isEmpty);
    });

    test('blocking someone from the search remembers who they are', () async {
      final repository = FakeFriendRepository(people: [marc]);
      final controller = await signedIn(repository);

      await controller.block(marc);

      expect(controller.blockedPeople, [marc]);
    });

    test('unblocking does not make them friends again', () async {
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: const [friendship],
      );
      final controller = await signedIn(repository);
      await controller.block(lea);

      await controller.unblock(lea);

      expect(controller.blockedPeople, isEmpty);
      expect(controller.relationTo('lea'), FriendRelation.none);
      expect(repository.blocks, isEmpty);
    });

    test('a failed block keeps the friendship and reports why', () async {
      final repository = FakeFriendRepository(
        people: [lea],
        friendships: const [friendship],
      );
      final controller = await signedIn(repository);
      repository.failNext = const FriendshipException('Hors ligne');

      await controller.block(lea);

      expect(controller.error, 'Hors ligne');
      expect(controller.relationTo('lea'), FriendRelation.friends);
      expect(controller.blockedPeople, isEmpty);
    });

    test('a blocked person cannot send a request to their blocker', () async {
      final repository = FakeFriendRepository(
        people: [lea],
        blocks: const [('lea', 'me')],
      );
      final controller = await signedIn(repository);

      await controller.sendRequest(lea);

      expect(
        controller.error,
        'Impossible d’envoyer une demande à cette personne.',
      );
      expect(controller.relationTo('lea'), FriendRelation.none);
    });
  });

  group('realtime', () {
    const incoming = Friendship(
      id: 'f-1',
      requesterId: 'lea',
      addresseeId: 'me',
      status: FriendshipStatus.pending,
    );

    test('a request received elsewhere shows up', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);
      expect(repository.changes.hasListener, isTrue);
      expect(controller.incomingRequests, isEmpty);

      repository.friendships.add(incoming);
      repository.changes.add(null);
      await pumpEventQueue();

      expect(controller.incomingRequests.single.from, lea);
    });

    test('my request accepted elsewhere becomes a friendship', () async {
      final repository = FakeFriendRepository(
        people: [hugo],
        friendships: const [
          Friendship(
            id: 'f-2',
            requesterId: 'me',
            addresseeId: 'hugo',
            status: FriendshipStatus.pending,
          ),
        ],
      );
      final controller = await signedIn(repository);
      expect(controller.relationTo('hugo'), FriendRelation.requestSent);

      repository.friendships[0] = repository.friendships[0].copyWith(
        status: FriendshipStatus.accepted,
      );
      repository.changes.add(null);
      await pumpEventQueue();

      expect(controller.relationTo('hugo'), FriendRelation.friends);
      expect(controller.friends, [hugo]);
    });

    test('a background reload keeps an error on screen', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);
      repository.failNext = const FriendshipException('Refusé.');
      await controller.sendRequest(lea);
      expect(controller.error, 'Refusé.');

      repository.friendships.add(incoming);
      repository.changes.add(null);
      await pumpEventQueue();

      expect(controller.incomingRequests, hasLength(1));
      expect(controller.error, 'Refusé.');
    });

    test('refresh reloads quietly and keeps an error on screen', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);
      repository.failNext = const FriendshipException('Refusé.');
      await controller.sendRequest(lea);
      final statuses = <ControllerStatus>[];
      controller.addListener(() => statuses.add(controller.status));

      repository.friendships.add(incoming);
      await controller.refresh();

      expect(controller.incomingRequests, hasLength(1));
      expect(controller.error, 'Refusé.');
      expect(statuses, isNot(contains(ControllerStatus.loading)));
    });

    test('a reload overtaken by a write does not undo it', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);

      // The reload reads the table before the request is sent...
      final gate = repository.fetchGate = Completer<void>();
      repository.changes.add(null);
      await pumpEventQueue();
      repository.fetchGate = null;
      await controller.sendRequest(lea);
      expect(controller.relationTo('lea'), FriendRelation.requestSent);

      // ...and lands after it: dropped.
      gate.complete();
      await pumpEventQueue();
      expect(controller.relationTo('lea'), FriendRelation.requestSent);
    });

    test('a sign-out stops following changes', () async {
      final repository = FakeFriendRepository(people: [lea]);
      final controller = await signedIn(repository);
      final loads = repository.fetchCount;

      controller.syncSession(null);
      await pumpEventQueue();
      expect(repository.changes.hasListener, isFalse);

      repository.changes.add(null);
      await pumpEventQueue();
      expect(repository.fetchCount, loads);
    });
  });
}
