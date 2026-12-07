import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/data/bring_list_mapper.dart';
import 'package:gathermap/features/events/domain/bring_item.dart';
import 'package:gathermap/models/profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Profile _profile(String id, String name) => Profile(
  id: id,
  username: name.toLowerCase(),
  name: name,
  surname: '',
  birthdate: null,
  city: null,
  profilePicture: null,
  privateAccount: false,
  onboardingCompleted: true,
  createdAt: DateTime.utc(2026),
);

PostgrestApiException _pg(String code, String message, [Object? details]) =>
    PostgrestApiException(
      message: message,
      statusCode: 400,
      errorCode: code,
      details: details,
    );

void main() {
  const mapper = BringListMapper();

  test('toItems nests commitments and resolves contributor names', () {
    final items = mapper.toItems(
      itemRows: [
        {
          'id': 'i1',
          'event_id': 'evt',
          'author_id': 'bob',
          'name': 'Bières',
          'quantity': 12,
          'note': 'bouteilles',
          'created_at': '2026-11-20T10:00:00Z',
        },
        {
          'id': 'i2',
          'event_id': 'evt',
          'author_id': 'bob',
          'name': 'Chips',
          'quantity': 3,
          'note': '',
          'created_at': '2026-11-20T11:00:00Z',
        },
      ],
      commitmentRows: [
        {'id': 'c1', 'item_id': 'i1', 'user_id': 'alice', 'quantity': 8},
        {'id': 'c2', 'item_id': 'i1', 'user_id': 'ghost', 'quantity': 2},
        {'id': 'c3', 'item_id': 'gone', 'user_id': 'alice', 'quantity': 1},
      ],
      profilesById: {'alice': _profile('alice', 'Alice')},
    );

    expect(items, hasLength(2));
    final beers = items.first;
    expect(beers.name, 'Bières');
    expect(beers.quantity, 12);
    expect(beers.note, 'bouteilles');
    expect(beers.createdAt, DateTime.utc(2026, 11, 20, 10));
    expect(beers.committed, 10);
    expect(beers.commitments.map((c) => c.person.displayName), [
      'Alice',
      'Quelqu’un',
    ]);
    expect(items.last.note, isNull, reason: 'empty note becomes null');
    expect(items.last.commitments, isEmpty);
  });

  test('toInsert trims and drops an empty note', () {
    expect(
      mapper.toInsert(
        const NewBringItem(
          eventId: 'evt',
          authorId: 'bob',
          name: '  Chips ',
          quantity: 3,
          note: '  ',
        ),
      ),
      {
        'event_id': 'evt',
        'author_id': 'bob',
        'name': 'Chips',
        'quantity': 3,
        'note': null,
      },
    );
  });

  test('toPatch only sends what changed', () {
    expect(mapper.toPatch(const BringItemPatch(quantity: 6)), {'quantity': 6});
    expect(mapper.toPatch(const BringItemPatch(name: ' Dips ', note: 'pots')), {
      'name': 'Dips',
      'note': 'pots',
    });
    expect(mapper.toPatch(const BringItemPatch(note: 'x', clearNote: true)), {
      'note': null,
    });
  });

  group('mapError', () {
    BringListException? mapped(Object error) {
      final result = mapper.mapError(error);
      return result is BringListException ? result : null;
    }

    test('over-commit carries the remaining amount', () {
      final e = mapped(_pg('P0001', 'bring_over_commit', '4'))!;
      expect(e.kind, BringListErrorKind.overCommit);
      expect(e.amount, 4);
    });

    test('target below committed carries the committed amount', () {
      final e = mapped(_pg('P0001', 'bring_target_below_committed', '8'))!;
      expect(e.kind, BringListErrorKind.targetBelowCommitted);
      expect(e.amount, 8);
    });

    test('event started, missing item and RLS refusals', () {
      expect(
        mapped(_pg('P0001', 'bring_event_started'))!.kind,
        BringListErrorKind.eventStarted,
      );
      expect(
        mapped(_pg('P0001', 'bring_item_missing'))!.kind,
        BringListErrorKind.itemMissing,
      );
      expect(
        mapped(
          _pg('42501', 'new row violates row-level security policy'),
        )!.kind,
        BringListErrorKind.forbidden,
      );
    });

    test('anything else is returned unchanged', () {
      final other = _pg('23505', 'duplicate key');
      expect(mapper.mapError(other), same(other));
      expect(
        mapper.mapError(_pg('P0001', 'something_else')),
        isNot(isA<BringListException>()),
      );
      final plain = StateError('boom');
      expect(mapper.mapError(plain), same(plain));
    });
  });
}
