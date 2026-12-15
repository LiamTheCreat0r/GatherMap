import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/friend_repository.dart';
import '../domain/friendship.dart';
import '../domain/person.dart';
import 'friend_mapper.dart';
import 'friend_remote_data_source.dart';
import 'people_search_query.dart';

/// [FriendRepository] backed by the Supabase `friend`, `blocked_user` and
/// `profiles` tables.
class SupabaseFriendRepository implements FriendRepository {
  SupabaseFriendRepository(this._source, this._mapper);

  final FriendRemoteDataSource _source;
  final FriendMapper _mapper;

  /// How many rows to pull for a multi-word query before keeping the ones
  /// that match every word.
  static const int _multiWordFetch = 50;

  @override
  Future<List<Person>> searchPeople(
    String query, {
    required String excludeId,
    int limit = 20,
  }) async {
    final search = PeopleSearchQuery(query);
    if (!search.isSearchable) return const [];

    final rows = await _source.searchProfiles(
      search,
      excludeId: excludeId,
      limit: search.terms.length > 1 ? _multiWordFetch : limit,
    );
    return rows
        .where(
          (profile) => search.matchesAll([
            profile.username,
            profile.name,
            profile.surname,
          ]),
        )
        .take(limit)
        .map(_mapper.toPerson)
        .toList();
  }

  @override
  Future<List<Friendship>> fetchFriendships(String userId) async {
    final rows = await _source.fetchFriendships(userId);
    return rows.map(_mapper.toFriendship).toList();
  }

  @override
  Future<List<Person>> fetchPeople(List<String> ids) async {
    final rows = await _source.fetchProfilesByIds(ids);
    return rows.map(_mapper.toPerson).toList();
  }

  @override
  Future<Friendship> sendRequest({
    required String from,
    required String to,
  }) async {
    try {
      return _mapper.toFriendship(
        await _source.insertRequest(from: from, to: to),
      );
    } on PostgrestApiException catch (error) {
      throw _requestRefusal(error) ?? error;
    }
  }

  /// The user-facing reason for a refused request, or `null` when the failure
  /// is not one of the expected refusals.
  static FriendshipException? _requestRefusal(PostgrestApiException error) =>
      switch (error.errorCode) {
        // friend_pair_unique: one of the two already asked.
        '23505' => const FriendshipException(
          'Une demande existe déjà entre vous.',
        ),
        // RLS: blocked, or not allowed to write this row.
        '42501' => const FriendshipException(
          'Impossible d’envoyer une demande à cette personne.',
        ),
        _ => null,
      };

  @override
  Future<Friendship> accept(String friendshipId) async =>
      _mapper.toFriendship(await _source.accept(friendshipId));

  @override
  Future<void> remove(String friendshipId) => _source.delete(friendshipId);

  @override
  Future<List<String>> fetchBlockedIds(String userId) async {
    final rows = await _source.fetchBlocks(userId);
    return [for (final row in rows) row.blockedId];
  }

  @override
  Future<void> block({required String from, required String target}) async {
    try {
      await _source.insertBlock(blockerId: from, blockedId: target);
    } on PostgrestApiException catch (error) {
      // blocked_user_pair_unique: already blocked, which is what was asked.
      if (error.errorCode == '23505') return;
      if (error.errorCode == '42501' || error.errorCode == '23514') {
        throw const FriendshipException(
          'Impossible de bloquer cette personne.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> unblock({required String from, required String target}) =>
      _source.deleteBlock(blockerId: from, blockedId: target);

  @override
  Stream<void> watchChanges() => _source.watchChanges();
}
