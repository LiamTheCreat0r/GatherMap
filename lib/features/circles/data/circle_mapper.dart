import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../models/circle.dart' as rows;
import '../../../models/circle_member.dart' as rows;
import '../../../models/friend.dart' as rows;
import '../../../models/profile.dart' as rows;
import '../domain/circle.dart';

/// The single bridge between `lib/models/` and the circles feature, so a
/// schema regen only ripples through this class.
class CircleMapper {
  const CircleMapper();

  /// `friend.status` once the request was accepted.
  static const acceptedFriendship = 'accepted';

  /// The other side of each of [userId]'s accepted [friendships], once each.
  List<String> friendIds(String userId, List<rows.Friend> friendships) => {
    for (final friendship in friendships)
      if (friendship.status == acceptedFriendship)
        friendship.userId1 == userId ? friendship.userId2 : friendship.userId1,
  }.where((id) => id.isNotEmpty && id != userId).toList();

  CirclePerson toPerson(rows.Profile profile) => CirclePerson(
    id: profile.id,
    displayName: displayName(profile),
    username: profile.username?.trim() ?? '',
  );

  /// People sorted by name.
  List<CirclePerson> toPeople(Iterable<rows.Profile> profiles) =>
      profiles.map(toPerson).toList()
        ..sort((a, b) => _compareNames(a.displayName, b.displayName));

  /// [circle] with its [members]; the owner first, then by name.
  CircleDetails toDetails(
    rows.Circle circle, {
    required List<rows.CircleMember> members,
    required List<rows.Profile> profiles,
  }) {
    final byId = {for (final profile in profiles) profile.id: profile};
    final people =
        [
          for (final userId in {for (final member in members) member.userId})
            switch (byId[userId]) {
              final profile? => toPerson(profile),
              null => CirclePerson(id: userId, displayName: 'Membre'),
            },
        ]..sort((a, b) {
          if (a.id == circle.ownerId) return -1;
          if (b.id == circle.ownerId) return 1;
          return _compareNames(a.displayName, b.displayName);
        });
    return CircleDetails(
      id: circle.id,
      name: circle.name,
      ownerId: circle.ownerId,
      members: people,
    );
  }

  /// Full name when known, otherwise the username, otherwise a generic label.
  String displayName(rows.Profile profile) {
    final fullName = '${profile.name} ${profile.surname}'.trim();
    if (fullName.isNotEmpty) return fullName;
    final username = profile.username?.trim() ?? '';
    return username.isNotEmpty ? username : 'Membre';
  }

  /// Turns a server refusal into a [CircleException]; anything else is
  /// returned unchanged for `describeError`.
  Object mapError(Object error) {
    if (error is CircleException || error is! PostgrestApiException) {
      return error;
    }
    return switch (error.errorCode) {
      '23505' => const CircleException(
        'Cette personne fait déjà partie du cercle.',
      ),
      '42501' => const CircleException(
        'Seul le créateur du cercle peut y ajouter ses amis.',
      ),
      '23514' => const CircleException(
        'Le nom du cercle doit faire entre 1 et '
        '${CircleRules.maxNameLength} caractères.',
      ),
      _ => error,
    };
  }

  static int _compareNames(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());
}
