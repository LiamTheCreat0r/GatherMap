import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:gathermap/features/events/data/event_guest_mapper.dart';
import 'package:gathermap/models/event_invitation.dart' as invitation;
import 'package:gathermap/models/profile.dart' as row;

row.Profile _profile({
  required String id,
  required String name,
  required String surname,
  String? username = 'handle',
}) => row.Profile(
  id: id,
  username: username,
  name: name,
  surname: surname,
  birthdate: DateTime.utc(2000),
  city: 'Toulouse',
  profilePicture: null,
  onboardingCompleted: true,
  createdAt: DateTime.utc(2026),
);

invitation.EventInvitation _invitation(String userId, bool? accepted) =>
    invitation.EventInvitation(
      id: 'inv-$userId',
      createdAt: DateTime.utc(2026, 10, 1),
      accepted: accepted,
      userId: userId,
      eventId: 'evt-1',
    );

void main() {
  const mapper = EventGuestMapper();

  test(
    'avatars include the organizer once and only confirmed guests per event',
    () {
      final ids = mapper.attendeeIds(
        {'evt-1': 'host', 'evt-2': 'other'},
        [
          _invitation('pending', null),
          _invitation('guest', true),
          _invitation('host', true),
          _invitation('absent', false),
        ],
      );
      expect(ids['evt-1'], orderedEquals(['host', 'guest']));
      expect(ids['evt-2'], orderedEquals(['other']));
    },
  );

  test('joins invitations with profiles and keeps their answer', () {
    final book = mapper.toBook(
      invitations: [
        _invitation('u1', true),
        _invitation('u2', null),
        _invitation('u3', false),
      ],
      profiles: [
        _profile(id: 'u1', name: 'Léa', surname: 'Martin', username: 'lea'),
        _profile(id: 'u2', name: 'Tom', surname: 'Bernard', username: 'tom'),
        _profile(id: 'u3', name: 'Inès', surname: 'Petit', username: 'ines'),
      ],
      ownerId: 'u1',
    );

    expect(book.organizer?.displayName, 'Léa Martin');
    expect(book.guests.map((guest) => guest.person.displayName), [
      'Léa Martin',
      'Tom Bernard',
      'Inès Petit',
    ]);
    expect(book.guests.map((guest) => guest.accepted), [true, null, false]);
  });

  test('a profile hidden by RLS still counts as a guest', () {
    final book = mapper.toBook(
      invitations: [_invitation('missing', true)],
      profiles: const [],
      ownerId: 'owner',
    );

    expect(book.guests.single.person.id, 'missing');
    expect(book.guests.single.person.displayName, 'Invité');
    expect(book.organizer, isNull);
  });

  test('falls back to the username when the full name is empty', () {
    final person = mapper.toPerson(
      _profile(id: 'u1', name: '', surname: '', username: 'lea'),
    );

    expect(person?.displayName, 'lea');
  });

  group('mapRsvpError', () {
    const mapper = EventGuestMapper();

    PostgrestApiException refusal(String message, {String code = 'P0001'}) =>
        PostgrestApiException(
          message: message,
          statusCode: 400,
          errorCode: code,
        );

    test('turns each respond_to_event key into its kind', () {
      const keys = {
        'rsvp_not_signed_in': RsvpErrorKind.notSignedIn,
        'rsvp_event_missing': RsvpErrorKind.eventMissing,
        'rsvp_organizer': RsvpErrorKind.organizer,
        'rsvp_not_invited': RsvpErrorKind.notInvited,
        'rsvp_event_started': RsvpErrorKind.started,
      };
      for (final MapEntry(:key, :value) in keys.entries) {
        final mapped = mapper.mapRsvpError(refusal(key));
        expect(mapped, isA<RsvpException>(), reason: key);
        expect((mapped as RsvpException).kind, value, reason: key);
        expect(mapped.toString(), isNotEmpty);
      }
    });

    test('an RLS refusal means not invited', () {
      final mapped = mapper.mapRsvpError(refusal('denied', code: '42501'));
      expect((mapped as RsvpException).kind, RsvpErrorKind.notInvited);
    });

    test('anything else passes through unchanged', () {
      final unknown = refusal('something_else');
      final network = Exception('offline');
      expect(mapper.mapRsvpError(unknown), same(unknown));
      expect(mapper.mapRsvpError(network), same(network));
    });
  });
}
