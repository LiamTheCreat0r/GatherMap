import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/data/supabase/supabase_service.dart';
import 'package:gathermap/features/friends/data/friend_mapper.dart';
import 'package:gathermap/features/friends/data/friend_remote_data_source.dart';
import 'package:gathermap/features/friends/data/friend_repository_impl.dart';
import 'package:gathermap/features/friends/data/people_search_query.dart';
import 'package:gathermap/features/friends/domain/friendship.dart';
import 'package:gathermap/models/blocked_user.dart';
import 'package:gathermap/models/friend.dart';
import 'package:gathermap/models/profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Profile _profile(
  String id, {
  String? username,
  String name = '',
  String surname = '',
  String? city,
}) => Profile(
  id: id,
  username: username,
  name: name,
  surname: surname,
  birthdate: null,
  city: city,
  profilePicture: null,
  onboardingCompleted: true,
  createdAt: DateTime(2026, 1, 1),
);

/// Serves canned rows instead of querying; the service it extends is never
/// asked for a client.
class _CannedSource extends FriendRemoteDataSource {
  _CannedSource({
    this.profiles = const [],
    this.insertFailure,
    this.blocks = const [],
    this.blockFailure,
  }) : super(SupabaseService());

  final List<Profile> profiles;
  final Object? insertFailure;
  final List<BlockedUser> blocks;
  final Object? blockFailure;
  final List<(String, String)> blocked = [];
  final List<(String, String)> unblocked = [];

  @override
  Future<List<BlockedUser>> fetchBlocks(String blockerId) async => blocks;

  @override
  Future<void> insertBlock({
    required String blockerId,
    required String blockedId,
  }) async {
    final failure = blockFailure;
    if (failure != null) throw failure;
    blocked.add((blockerId, blockedId));
  }

  @override
  Future<void> deleteBlock({
    required String blockerId,
    required String blockedId,
  }) async {
    unblocked.add((blockerId, blockedId));
  }

  PeopleSearchQuery? lastQuery;
  int? lastLimit;

  @override
  Future<List<Profile>> searchProfiles(
    PeopleSearchQuery query, {
    required String excludeId,
    required int limit,
  }) async {
    lastQuery = query;
    lastLimit = limit;
    return profiles;
  }

  @override
  Future<Friend> insertRequest({
    required String from,
    required String to,
  }) async {
    final failure = insertFailure;
    if (failure != null) throw failure;
    return Friend(
      id: 'f-1',
      friendsSince: DateTime(2026, 1, 1),
      userId1: from,
      userId2: to,
      status: 'pending',
    );
  }
}

void main() {
  group('FriendMapper', () {
    const mapper = FriendMapper();

    test('user_id_1 is the sender, and only "accepted" is accepted', () {
      final pending = mapper.toFriendship(
        Friend.fromJson({
          'id': 'f-1',
          'user_id_1': 'a',
          'user_id_2': 'b',
          'status': 'pending',
        }),
      );
      final accepted = mapper.toFriendship(
        Friend.fromJson({
          'id': 'f-2',
          'user_id_1': 'a',
          'user_id_2': 'b',
          'status': 'accepted',
        }),
      );

      expect(pending.requesterId, 'a');
      expect(pending.addresseeId, 'b');
      expect(pending.status, FriendshipStatus.pending);
      expect(accepted.status, FriendshipStatus.accepted);
      expect(accepted.relationFor('b'), FriendRelation.friends);
      expect(pending.relationFor('b'), FriendRelation.requestReceived);
    });

    test('a profile becomes a person', () {
      final person = mapper.toPerson(
        _profile(
          'u-1',
          username: ' lea_m ',
          name: 'Léa',
          surname: 'Martin',
          city: 'Toulouse',
        ),
      );

      expect(person.id, 'u-1');
      expect(person.username, 'lea_m');
      expect(person.displayName, 'Léa Martin');
      expect(person.initials, 'LM');
      expect(person.subtitle, '@lea_m · Toulouse');
    });
  });

  group('SupabaseFriendRepository', () {
    test('a too-short query never reaches the source', () async {
      final source = _CannedSource();
      final repository = SupabaseFriendRepository(source, const FriendMapper());

      expect(await repository.searchPeople('a', excludeId: 'me'), isEmpty);
      expect(source.lastQuery, isNull);
    });

    test('several words keep only the people matching all of them', () async {
      final source = _CannedSource(
        profiles: [
          _profile(
            '1',
            username: 'camille_d',
            name: 'Camille',
            surname: 'Durand',
          ),
          _profile(
            '2',
            username: 'camille_m',
            name: 'Camille',
            surname: 'Martin',
          ),
          _profile('3', username: 'paul_d', name: 'Paul', surname: 'Durand'),
        ],
      );
      final repository = SupabaseFriendRepository(source, const FriendMapper());

      final found = await repository.searchPeople(
        'Camille Dur',
        excludeId: 'me',
        limit: 20,
      );

      expect(found.map((person) => person.id), ['1']);
      // Fetches wider than the limit, since the filter runs afterwards.
      expect(source.lastLimit, greaterThan(20));
    });

    test('a duplicate pair reads as a sentence, not a SQL error', () async {
      final source = _CannedSource(
        insertFailure: const PostgrestApiException(
          message: 'duplicate key value violates unique constraint',
          statusCode: 409,
          errorCode: '23505',
        ),
      );
      final repository = SupabaseFriendRepository(source, const FriendMapper());

      expect(
        () => repository.sendRequest(from: 'me', to: 'lea'),
        throwsA(
          isA<FriendshipException>().having(
            (error) => error.message,
            'message',
            'Une demande existe déjà entre vous.',
          ),
        ),
      );
    });

    test('other failures pass through untouched', () async {
      const failure = PostgrestApiException(
        message: 'boom',
        statusCode: 500,
        errorCode: 'XX000',
      );
      final repository = SupabaseFriendRepository(
        _CannedSource(insertFailure: failure),
        const FriendMapper(),
      );

      expect(
        () => repository.sendRequest(from: 'me', to: 'lea'),
        throwsA(same(failure)),
      );
    });
  });

  group('blocking', () {
    PostgrestApiException refusal(String code) => PostgrestApiException(
      message: 'refused',
      statusCode: 409,
      errorCode: code,
    );

    test('the blocked ids come from the block rows', () async {
      final source = _CannedSource(
        blocks: [
          BlockedUser(
            id: 'b-1',
            blockedAt: DateTime(2026, 12, 1),
            blockerId: 'me',
            blockedId: 'lea',
          ),
        ],
      );
      final repository = SupabaseFriendRepository(source, const FriendMapper());

      expect(await repository.fetchBlockedIds('me'), ['lea']);
    });

    test('block and unblock write the pair', () async {
      final source = _CannedSource();
      final repository = SupabaseFriendRepository(source, const FriendMapper());

      await repository.block(from: 'me', target: 'lea');
      await repository.unblock(from: 'me', target: 'lea');

      expect(source.blocked, [('me', 'lea')]);
      expect(source.unblocked, [('me', 'lea')]);
    });

    test('blocking someone already blocked is not an error', () async {
      final repository = SupabaseFriendRepository(
        _CannedSource(blockFailure: refusal('23505')),
        const FriendMapper(),
      );

      await expectLater(repository.block(from: 'me', target: 'lea'), completes);
    });

    test('a refused block reads as a French message', () async {
      final repository = SupabaseFriendRepository(
        _CannedSource(blockFailure: refusal('42501')),
        const FriendMapper(),
      );

      await expectLater(
        repository.block(from: 'me', target: 'lea'),
        throwsA(
          isA<FriendshipException>().having(
            (e) => e.message,
            'message',
            'Impossible de bloquer cette personne.',
          ),
        ),
      );
    });
  });
}
