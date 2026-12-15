import '../../../models/circle.dart' as rows;
import '../../../models/circle_member.dart' as rows;
import '../../../models/event_circle.dart' as rows;
import '../../../models/event_invitation.dart' as rows;
import '../../../models/friend.dart' as rows;
import '../../../models/profile.dart' as rows;
import '../domain/invite_options.dart';

/// Joins friendship, circle, membership and profile rows into the
/// [InviteOptions] the invite page shows.
///
/// The single bridge between `lib/models/` and the invite page, so a schema
/// regen only ripples through this class.
class EventInviteMapper {
  const EventInviteMapper();

  /// `friend.status` of a request the other person accepted; until then it is
  /// `pending`, and the two are not friends yet.
  static const acceptedFriendship = 'accepted';

  /// The other side of each of [userId]'s accepted [friendships], once each.
  List<String> friendIds(String userId, List<rows.Friend> friendships) => {
    for (final friendship in friendships)
      if (friendship.status == acceptedFriendship)
        friendship.userId1 == userId ? friendship.userId2 : friendship.userId1,
  }.where((id) => id.isNotEmpty && id != userId).toList();

  /// [userId]'s friends and circles, each sorted by name.
  ///
  /// [circles] are the ones [userId] owns or belongs to, [members] the member
  /// rows of those circles, and [profiles] every person either list mentions.
  /// The organiser is left out of each circle's members: they are the ones
  /// sending the invitation.
  InviteOptions toOptions({
    required String userId,
    required List<rows.Friend> friendships,
    required List<rows.Circle> circles,
    required List<rows.CircleMember> members,
    required List<rows.Profile> profiles,
  }) {
    final profilesById = {for (final profile in profiles) profile.id: profile};

    final friends = [
      for (final id in friendIds(userId, friendships))
        if (profilesById[id] case final profile?)
          InviteFriend(
            id: id,
            displayName: displayName(profile),
            username: profile.username?.trim() ?? '',
          ),
    ]..sort((a, b) => _compareNames(a.displayName, b.displayName));

    final uniqueCircles = {for (final circle in circles) circle.id: circle};
    final inviteCircles = [
      for (final circle in uniqueCircles.values)
        InviteCircle(
          id: circle.id,
          name: circle.name,
          memberNames: [
            for (final member in members)
              if (member.circleId == circle.id && member.userId != userId)
                switch (profilesById[member.userId]) {
                  final profile? => displayName(profile),
                  null => 'Membre',
                },
          ]..sort(_compareNames),
        ),
    ]..sort((a, b) => _compareNames(a.displayName, b.displayName));

    return InviteOptions(friends: friends, circles: inviteCircles);
  }

  /// The existing invitations and circle shares of one event.
  InviteSelection toSelection({
    required List<rows.EventInvitation> invitations,
    required List<rows.EventCircle> eventCircles,
  }) {
    return InviteSelection(
      friendIds: {
        for (final invitation in invitations)
          if (invitation.userId.isNotEmpty) invitation.userId,
      },
      circleIds: {
        for (final share in eventCircles)
          if (share.circleId.isNotEmpty) share.circleId,
      },
    );
  }

  /// Full name when known, otherwise the username, otherwise a generic label.
  String displayName(rows.Profile profile) {
    final fullName = '${profile.name} ${profile.surname}'.trim();
    if (fullName.isNotEmpty) return fullName;
    final username = profile.username?.trim() ?? '';
    return username.isNotEmpty ? username : 'Membre';
  }

  static int _compareNames(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());
}
