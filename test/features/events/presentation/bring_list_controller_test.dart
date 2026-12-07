import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/events/domain/bring_item.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/presentation/bring_list_controller.dart';

import '../support/fake_bring_list_repository.dart';

BringItem _item(
  String id, {
  int quantity = 12,
  int committed = 0,
  DateTime? createdAt,
}) => BringItem(
  id: id,
  eventId: 'evt',
  authorId: 'bob',
  name: id,
  quantity: quantity,
  createdAt: createdAt ?? DateTime.utc(2026, 11, 20),
  commitments: [
    if (committed > 0)
      BringCommitment(
        id: 'c-$id',
        itemId: id,
        person: const EventPerson(id: 'alice', displayName: 'Alice'),
        quantity: committed,
      ),
  ],
);

void main() {
  late FakeBringListRepository repository;
  late BringListController controller;

  setUp(() {
    repository = FakeBringListRepository();
    controller = BringListController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);
  });

  test('open follows the event and sorts each emission', () async {
    controller.open('evt');
    expect(repository.watchedEventIds, ['evt']);
    expect(controller.hasLoaded, isFalse);

    repository.emit([
      _item('covered', quantity: 1, committed: 1),
      _item('needed'),
    ]);
    await pumpEventQueue();

    expect(controller.hasLoaded, isTrue);
    expect(controller.items.map((i) => i.id), ['needed', 'covered']);
    expect(controller.status, ControllerStatus.ready);
  });

  test('a new emission replaces the list without any user action', () async {
    controller.open('evt');
    repository.emit([_item('beers')]);
    await pumpEventQueue();
    expect(controller.items.single.committed, 0);

    repository.emit([_item('beers', committed: 8)]);
    await pumpEventQueue();
    expect(controller.items.single.committed, 8);
  });

  test('opening another event clears the old list at once', () async {
    controller.open('evt');
    repository.emit([_item('beers')]);
    await pumpEventQueue();

    controller.open('other');
    expect(controller.eventId, 'other');
    expect(controller.items, isEmpty);
    expect(controller.hasLoaded, isFalse);
  });

  test('close stops the watch and forgets the list', () async {
    controller.open('evt');
    repository.emit([_item('beers')]);
    await pumpEventQueue();

    controller.close();
    expect(controller.isWatching, isFalse);
    expect(controller.items, isEmpty);
    expect(repository.hasListener, isFalse);
  });

  test('actions forward their arguments', () async {
    const draft = NewBringItem(eventId: 'evt', authorId: 'bob', name: 'Chips');
    const patch = BringItemPatch(quantity: 4);

    await controller.addItem(draft);
    await controller.updateItem('i1', patch);
    await controller.commit(itemId: 'i1', userId: 'alice', quantity: 3);
    await controller.withdraw(itemId: 'i1', userId: 'alice');
    await controller.deleteItem('i1');

    expect(repository.calls, [
      ('add', draft),
      ('update', ('i1', patch)),
      ('commit', ('i1', 'alice', 3)),
      ('withdraw', ('i1', 'alice')),
      ('delete', 'i1'),
    ]);
    expect(controller.status, ControllerStatus.ready);
  });

  test('a refused commit reports the reason and keeps the list', () async {
    controller.open('evt');
    repository.emit([_item('beers', committed: 8)]);
    await pumpEventQueue();

    repository.failWith = const BringListException(
      BringListErrorKind.overCommit,
      amount: 4,
    );
    await controller.commit(itemId: 'beers', userId: 'bob', quantity: 6);

    expect(controller.hasError, isTrue);
    expect(controller.error, 'Il n’en manque plus que 4.');
    expect(controller.items.single.committed, 8);
  });

  test('a stream error is reported without dropping received rows', () async {
    controller.open('evt');
    repository.emit([_item('beers')]);
    await pumpEventQueue();

    repository.emitError(StateError('realtime down'));
    await pumpEventQueue();

    expect(controller.hasError, isTrue);
    expect(controller.items, hasLength(1));
  });
}
