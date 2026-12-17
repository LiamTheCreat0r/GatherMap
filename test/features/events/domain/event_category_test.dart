import 'package:flutter_test/flutter_test.dart';

import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_category.dart';
import 'package:gathermap/features/events/presentation/event_type_filter.dart';

Event _event(String id, String emoji) => Event(
  id: id,
  ownerId: 'owner',
  scheduledAt: DateTime(2027),
  location: 'Bar',
  createdAt: null,
  name: id,
  emojiIcon: emoji,
  color: '#FF8000',
  latitude: null,
  longitude: null,
);

void main() {
  group('EventCategory.of', () {
    test('reads the type from the picked emoji', () {
      expect(EventCategory.of('🎉'), EventCategory.party);
      expect(EventCategory.of('🍕'), EventCategory.food);
      expect(EventCategory.of('🎸'), EventCategory.music);
      expect(EventCategory.of('⚽'), EventCategory.sport);
      expect(EventCategory.of('🎮'), EventCategory.games);
      expect(EventCategory.of('🎬'), EventCategory.culture);
      expect(EventCategory.of('🏕️'), EventCategory.outdoors);
    });

    test('ignores the emoji variation selector', () {
      expect(EventCategory.of('🍽'), EventCategory.food);
      expect(EventCategory.of('🍽️'), EventCategory.food);
      expect(EventCategory.of('🏖'), EventCategory.outdoors);
    });

    test('an unknown or missing emoji is « Autre »', () {
      expect(EventCategory.of('🚀'), EventCategory.other);
      expect(EventCategory.of(''), EventCategory.other);
    });
  });

  test('filterByCategories keeps every event when nothing is picked', () {
    final events = [_event('a', '🎉'), _event('b', '⚽')];
    expect(filterByCategories(events, const {}), same(events));
  });

  group('EventTypeFilter', () {
    final events = [
      _event('party', '🎉'),
      _event('match', '⚽'),
      _event('rocket', '🚀'),
    ];

    test('toggles types and keeps only the picked ones', () {
      final filter = EventTypeFilter();
      var notified = 0;
      filter.addListener(() => notified++);

      filter.toggle(EventCategory.sport);
      filter.toggle(EventCategory.other);
      expect(filter.isActive, isTrue);
      expect(filter.apply(events).map((e) => e.id), ['match', 'rocket']);

      filter.toggle(EventCategory.sport);
      expect(filter.apply(events).map((e) => e.id), ['rocket']);
      expect(notified, 3);
    });

    test('hands out a new set on each change', () {
      final filter = EventTypeFilter();
      final before = filter.selected;
      filter.toggle(EventCategory.party);
      expect(identical(before, filter.selected), isFalse);
    });

    test('clear shows every type again', () {
      final filter = EventTypeFilter()..toggle(EventCategory.party);
      filter.clear();
      expect(filter.isActive, isFalse);
      expect(filter.apply(events), hasLength(3));
    });
  });
}
