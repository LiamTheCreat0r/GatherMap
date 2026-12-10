import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/circles/data/circle_mapper.dart';
import 'package:gathermap/features/circles/domain/circle.dart';
import 'package:gathermap/models/circle.dart';
import 'package:gathermap/models/circle_member.dart';
import 'package:gathermap/models/friend.dart';
import 'package:gathermap/models/profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Profile _profile(
  String id,
  String name, {
  String surname = '',
  String? username,
}) => Profile(
  id: id,
  name: name,
  surname: surname,
  username: username,
  onboardingCompleted: true,
  createdAt: DateTime(2026),
);

void main() {
  const mapper = CircleMapper();

  test('friendIds keeps the other side of accepted friendships only', () {
    final rows = [
      Friend(
        id: 'f1',
        userId1: 'me',
        userId2: 'lea',
        status: 'accepted',
        friendsSince: DateTime(2026),
      ),
      Friend(
        id: 'f2',
        userId1: 'tom',
        userId2: 'me',
        status: 'accepted',
        friendsSince: DateTime(2026),
      ),
      Friend(
        id: 'f3',
        userId1: 'me',
        userId2: 'zoe',
        status: 'pending',
        friendsSince: DateTime(2026),
      ),
    ];
    expect(mapper.friendIds('me', rows), ['lea', 'tom']);
  });

  test('toDetails lists the owner first, then by name', () {
    final details = mapper.toDetails(
      Circle(
        id: 'c1',
        createdAt: DateTime(2026),
        ownerId: 'tom',
        name: 'Les Carmes',
      ),
      members: [
        CircleMember(id: 'm1', userId: 'zoe', circleId: 'c1'),
        CircleMember(id: 'm2', userId: 'tom', circleId: 'c1'),
        CircleMember(id: 'm3', userId: 'ana', circleId: 'c1'),
        CircleMember(id: 'm4', userId: 'ghost', circleId: 'c1'),
      ],
      profiles: [
        _profile('zoe', 'Zoé'),
        _profile('tom', 'Tom', surname: 'Durand'),
        _profile('ana', '', username: 'ana_b'),
      ],
    );

    expect(details.members.map((m) => m.displayName), [
      'Tom Durand',
      'ana_b',
      'Membre',
      'Zoé',
    ]);
    expect(details.isOwner('tom'), isTrue);
  });

  group('mapError', () {
    test('a duplicate member is explained', () {
      final mapped = mapper.mapError(
        const PostgrestApiException(
          message: 'duplicate',
          statusCode: 409,
          errorCode: '23505',
        ),
      );
      expect(mapped, isA<CircleException>());
      expect(mapped.toString(), contains('déjà'));
    });

    test('an RLS refusal says only the owner adds friends', () {
      final mapped = mapper.mapError(
        const PostgrestApiException(
          message: 'rls',
          statusCode: 403,
          errorCode: '42501',
        ),
      );
      expect(mapped.toString(), contains('créateur'));
    });

    test('a CircleException passes through untouched', () {
      const error = CircleException('déjà fait');
      expect(mapper.mapError(error), same(error));
    });
  });
}
