/// A person attached to an event — a guest or the organiser.
///
/// Kept independent of the generated `user` row so the presentation layer only
/// ever sees the handful of fields the event screen actually renders.
class EventPerson {
  const EventPerson({
    required this.id,
    required this.displayName,
    this.username = '',
    this.profilePicture,
  });

  /// The `user.id` this person comes from.
  final String id;

  /// Full name when known, otherwise the username, otherwise a generic label.
  final String displayName;

  /// The profile's unique handle, without the leading `@`.
  final String username;

  /// Optional profile picture URL.
  final String? profilePicture;
}

/// One invitation row joined with its person.
class EventGuest {
  const EventGuest({required this.person, required this.accepted});

  final EventPerson person;

  /// `true` = attending, `false` = declined, `null` = no answer yet.
  final bool? accepted;
}

/// The guests and organiser of one event, as the detail sheet needs them.
class EventGuestBook {
  const EventGuestBook({this.organizer, this.guests = const []});

  /// The event owner, when their profile is visible to the caller.
  final EventPerson? organizer;

  /// Every invitation row with a person attached, in query order.
  final List<EventGuest> guests;

  /// [userId]'s answer: `true` coming, `false` not coming, `null` when they
  /// have not answered or hold no invitation (a circle member, say).
  bool? answerOf(String? userId) {
    if (userId == null) return null;
    for (final guest in guests) {
      if (guest.person.id == userId) return guest.accepted;
    }
    return null;
  }

  /// A copy where [userId]'s answer is [accepted]. A person without an
  /// invitation row is left out: the next load brings their row and profile.
  EventGuestBook withAnswer(String userId, bool? accepted) => EventGuestBook(
    organizer: organizer,
    guests: [
      for (final guest in guests)
        guest.person.id == userId
            ? EventGuest(person: guest.person, accepted: accepted)
            : guest,
    ],
  );
}

/// When an event can still be answered: before it starts. The database
/// applies the same rule (`respond_to_event`).
abstract final class RsvpRules {
  /// Whether an event starting at [scheduledAt] still takes answers at [now].
  static bool isOpen(DateTime scheduledAt, DateTime now) =>
      scheduledAt.isAfter(now);
}

/// Why an RSVP was refused.
enum RsvpErrorKind { notSignedIn, eventMissing, organizer, notInvited, started }

/// An RSVP the database refused, with a French message.
///
/// [toString] is the message: `describeError` falls back to it, so controllers
/// show it without special casing.
class RsvpException implements Exception {
  const RsvpException(this.kind);

  final RsvpErrorKind kind;

  @override
  String toString() => switch (kind) {
    RsvpErrorKind.notSignedIn => 'Connecte-toi pour répondre.',
    RsvpErrorKind.eventMissing => 'Cet événement n’existe plus.',
    RsvpErrorKind.organizer =>
      'Tu organises cet événement : tu es forcément présent.',
    RsvpErrorKind.notInvited => 'Tu n’es pas invité à cet événement.',
    RsvpErrorKind.started =>
      'L’événement a commencé : les réponses sont closes.',
  };
}
