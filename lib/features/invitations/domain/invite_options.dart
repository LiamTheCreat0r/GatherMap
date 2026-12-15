/// A friend the organiser can invite to their event.
class InviteFriend {
  const InviteFriend({
    required this.id,
    required this.displayName,
    this.username = '',
  });

  /// The friend's profile id.
  final String id;

  /// Full name when known, otherwise the username.
  final String displayName;

  /// The profile's unique handle, without the leading `@`.
  final String username;
}

/// A circle the organiser can share their event with.
///
/// Sharing is a live link: everyone in the circle sees the event, including
/// people who join it later.
class InviteCircle {
  const InviteCircle({
    required this.id,
    required this.name,
    this.memberNames = const [],
  });

  /// The circle's id.
  final String id;

  /// The circle's name; empty for a circle that was never named.
  final String name;

  /// Display names of the circle's members, the organiser excluded.
  final List<String> memberNames;

  /// How many people besides the organiser will see the event.
  int get memberCount => memberNames.length;

  /// [name], or for an unnamed circle a summary of its members such as
  /// `Léa, Tom +3`.
  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    if (memberNames.isEmpty) return 'Cercle sans nom';
    final shown = memberNames.take(2).join(', ');
    final rest = memberNames.length - 2;
    return rest > 0 ? '$shown +$rest' : shown;
  }
}

/// Everyone the organiser can invite: their friends and their circles.
class InviteOptions {
  const InviteOptions({this.friends = const [], this.circles = const []});

  final List<InviteFriend> friends;
  final List<InviteCircle> circles;

  bool get isEmpty => friends.isEmpty && circles.isEmpty;
}

/// The friends invited and circles shared with one event.
///
/// Used both to pre-tick the invite page when editing an existing event and
/// to describe the state it should be saved in.
class InviteSelection {
  const InviteSelection({this.friendIds = const {}, this.circleIds = const {}});

  /// User ids with an `event_invitation` row for the event.
  final Set<String> friendIds;

  /// Circle ids linked to the event through `event_circle`.
  final Set<String> circleIds;

  bool get isEmpty => friendIds.isEmpty && circleIds.isEmpty;
}
