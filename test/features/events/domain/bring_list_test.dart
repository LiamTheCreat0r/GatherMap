import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/domain/bring_access.dart';
import 'package:gathermap/features/events/domain/bring_item.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';

final _start = DateTime.utc(2026, 12, 24, 20);

Event _event({String ownerId = 'owner'}) => Event(
  id: 'evt',
  ownerId: ownerId,
  scheduledAt: _start,
  location: 'Chez Maya',
  createdAt: DateTime.utc(2026, 11, 1),
  name: 'Réveillon',
  emojiIcon: '🎄',
  color: '#FF5A1F',
  isPublic: true,
  latitude: null,
  longitude: null,
);

BringCommitment _commit(String userId, int quantity, {String item = 'i1'}) =>
    BringCommitment(
      id: 'c-$userId-$item',
      itemId: item,
      person: EventPerson(id: userId, displayName: userId),
      quantity: quantity,
    );

BringItem _item({
  String id = 'i1',
  String name = 'Bières',
  int quantity = 12,
  String authorId = 'bob',
  List<BringCommitment> commitments = const [],
  DateTime? createdAt,
}) => BringItem(
  id: id,
  eventId: 'evt',
  authorId: authorId,
  name: name,
  quantity: quantity,
  createdAt: createdAt ?? DateTime.utc(2026, 11, 2),
  commitments: commitments,
);

void main() {
  group('BringItemRules.validate', () {
    test('accepts valid fields', () {
      expect(
        BringItemRules.validate(name: ' Chips ', quantity: 3, note: 'paquets'),
        isNull,
      );
    });

    test('rejects an empty or blank name', () {
      expect(
        BringItemRules.validate(name: '   ', quantity: 1),
        BringItemProblem.emptyName,
      );
    });

    test('rejects a name over 60 characters', () {
      expect(
        BringItemRules.validate(name: 'a' * 61, quantity: 1),
        BringItemProblem.nameTooLong,
      );
      expect(BringItemRules.validate(name: 'a' * 60, quantity: 1), isNull);
    });

    test('rejects a note over 60 characters', () {
      expect(
        BringItemRules.validate(name: 'x', quantity: 1, note: 'n' * 61),
        BringItemProblem.noteTooLong,
      );
    });

    test('rejects quantities outside 1..999', () {
      expect(
        BringItemRules.validate(name: 'x', quantity: 0),
        BringItemProblem.quantityOutOfRange,
      );
      expect(
        BringItemRules.validate(name: 'x', quantity: 1000),
        BringItemProblem.quantityOutOfRange,
      );
      expect(BringItemRules.validate(name: 'x', quantity: 999), isNull);
    });
  });

  test('isDuplicate ignores case, surrounding spaces and the edited item', () {
    final items = [_item(name: 'Bières')];
    expect(BringItemRules.isDuplicate('  bières ', items), isTrue);
    expect(BringItemRules.isDuplicate('Chips', items), isFalse);
    expect(
      BringItemRules.isDuplicate('Bières', items, ignoreId: 'i1'),
      isFalse,
    );
  });

  group('BringItem totals', () {
    final item = _item(commitments: [_commit('alice', 8), _commit('bob', 3)]);

    test('committed, remaining and covered', () {
      expect(item.committed, 11);
      expect(item.remaining, 1);
      expect(item.isCovered, isFalse);
      expect(_item(commitments: [_commit('alice', 12)]).isCovered, isTrue);
    });

    test('maxFor adds the viewer\'s own share to what is left', () {
      expect(item.maxFor('alice'), 9);
      expect(item.maxFor('carol'), 1);
      expect(item.maxFor(null), 1);
    });

    test('commitmentOf finds the viewer\'s commitment', () {
      expect(item.commitmentOf('alice')?.quantity, 8);
      expect(item.commitmentOf('carol'), isNull);
    });
  });

  test('sortForDisplay lists needed items before covered, oldest first', () {
    final covered = _item(
      id: 'covered',
      quantity: 1,
      commitments: [_commit('a', 1, item: 'covered')],
      createdAt: DateTime.utc(2026, 11, 1),
    );
    final neededLate = _item(id: 'late', createdAt: DateTime.utc(2026, 11, 5));
    final neededEarly = _item(
      id: 'early',
      createdAt: DateTime.utc(2026, 11, 3),
    );

    expect(
      sortForDisplay([covered, neededLate, neededEarly]).map((i) => i.id),
      ['early', 'late', 'covered'],
    );
  });

  group('BringAccess', () {
    final before = _start.subtract(const Duration(hours: 1));
    final after = _start.add(const Duration(minutes: 1));
    final open = _item(authorId: 'bob');
    final full = _item(
      authorId: 'bob',
      quantity: 1,
      commitments: [_commit('bob', 1)],
    );

    BringAccess access(
      String? viewer, {
      bool accepted = false,
      DateTime? now,
    }) => BringAccess.forViewer(
      event: _event(),
      viewerId: viewer,
      viewerAccepted: accepted,
      now: now ?? before,
    );

    test('the organiser can add, commit and edit any item', () {
      final a = access('owner');
      expect(a.canAdd, isTrue);
      expect(a.canCommit(open), isTrue);
      expect(a.canEdit(open), isTrue);
    });

    test('an accepted guest can add and commit, and edit only their items', () {
      final carol = access('carol', accepted: true);
      expect(carol.canAdd, isTrue);
      expect(carol.canCommit(open), isTrue);
      expect(carol.canEdit(open), isFalse);
      expect(access('bob', accepted: true).canEdit(open), isTrue);
    });

    test('pending, declined guests and strangers can only read', () {
      for (final a in [access('ines'), access('marc'), access('stranger')]) {
        expect(a.canAdd, isFalse);
        expect(a.canCommit(open), isFalse);
        expect(a.canEdit(open), isFalse);
      }
    });

    test('a signed-out viewer can do nothing', () {
      final a = access(null, accepted: true);
      expect(a.canAdd, isFalse);
      expect(a.canEdit(open), isFalse);
    });

    test('a covered item accepts changes only from its contributors', () {
      expect(access('carol', accepted: true).canCommit(full), isFalse);
      expect(access('bob', accepted: true).canCommit(full), isTrue);
    });

    test('everything is read-only once the event has started', () {
      final a = access('owner', now: after);
      expect(a.isReadOnly, isTrue);
      expect(a.canAdd, isFalse);
      expect(a.canCommit(open), isFalse);
      expect(a.canEdit(open), isFalse);
      expect(access('owner', now: _start).isReadOnly, isTrue);
    });
  });

  test('BringListException speaks French', () {
    expect(
      const BringListException(
        BringListErrorKind.overCommit,
        amount: 4,
      ).toString(),
      'Il n’en manque plus que 4.',
    );
    expect(
      const BringListException(
        BringListErrorKind.overCommit,
        amount: 0,
      ).toString(),
      'Cet élément est déjà entièrement couvert.',
    );
    expect(
      const BringListException(
        BringListErrorKind.targetBelowCommitted,
        amount: 8,
      ).toString(),
      '8 sont déjà promis : impossible de descendre en dessous.',
    );
    expect(
      const BringListException(BringListErrorKind.eventStarted).toString(),
      contains('figée'),
    );
    expect(
      const BringListException(BringListErrorKind.forbidden).toString(),
      contains('pas le droit'),
    );
  });
}
