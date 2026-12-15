import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_access.dart';

Event _event(String id, {String ownerId = 'owner'}) => Event(
  id: id,
  ownerId: ownerId,
  scheduledAt: DateTime(2026, 12, 20, 18),
  location: 'Somewhere',
  createdAt: null,
  name: id,
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: null,
  longitude: null,
);

void main() {
  group('EventAccess.canView', () {
    test('lets the owner see their event', () {
      const access = EventAccess(viewerId: 'me');

      expect(access.canView(_event('e', ownerId: 'me')), isTrue);
    });

    test('lets an invitee see the event', () {
      const access = EventAccess(viewerId: 'me', invitedEventIds: {'e'});

      expect(access.canView(_event('e', ownerId: 'other')), isTrue);
    });

    test('lets a member of a shared circle see the event', () {
      const access = EventAccess(viewerId: 'me', circleEventIds: {'e'});

      expect(access.canView(_event('e', ownerId: 'other')), isTrue);
    });

    test('hides an event the viewer has no link to', () {
      const access = EventAccess(viewerId: 'me');

      expect(access.canView(_event('e', ownerId: 'other')), isFalse);
    });
  });
}
