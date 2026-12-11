import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';

const _organizer = EventPerson(id: 'owner', displayName: 'Maya');

const _book = EventGuestBook(
  organizer: _organizer,
  guests: [
    EventGuest(
      person: EventPerson(id: 'lea', displayName: 'Léa'),
      accepted: true,
    ),
    EventGuest(
      person: EventPerson(id: 'tom', displayName: 'Tom'),
      accepted: null,
    ),
  ],
);

void main() {
  group('RsvpRules.isOpen', () {
    final now = DateTime.utc(2026, 12, 11, 18);

    test('an event still to come takes answers', () {
      expect(
        RsvpRules.isOpen(now.add(const Duration(minutes: 1)), now),
        isTrue,
      );
    });

    test('an event starting right now no longer does', () {
      expect(RsvpRules.isOpen(now, now), isFalse);
      expect(
        RsvpRules.isOpen(now.subtract(const Duration(hours: 1)), now),
        isFalse,
      );
    });
  });

  group('EventGuestBook', () {
    test('answerOf reads a guest answer, null for strangers or nobody', () {
      expect(_book.answerOf('lea'), isTrue);
      expect(_book.answerOf('tom'), isNull);
      expect(_book.answerOf('zoe'), isNull);
      expect(_book.answerOf(null), isNull);
    });

    test('withAnswer changes only that guest and keeps the organiser', () {
      final updated = _book.withAnswer('tom', false);

      expect(updated.answerOf('tom'), isFalse);
      expect(updated.answerOf('lea'), isTrue);
      expect(updated.organizer, same(_organizer));
      expect(updated.guests, hasLength(2));
    });

    test('withAnswer leaves the book alone for someone not in it', () {
      final updated = _book.withAnswer('zoe', true);

      expect(updated.guests.map((guest) => guest.person.id), ['lea', 'tom']);
    });
  });
}
