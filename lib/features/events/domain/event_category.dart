import 'event.dart';

/// The type of an event, used to filter the map and the Events tab.
///
/// Events carry no type column: the type is read from the emoji the organiser
/// picked ([Event.emojiIcon]), so every existing event already has one. An
/// emoji outside the known sets (or none) falls into [other].
enum EventCategory {
  party('Fête', '🎉', {'🎉', '🎂', '🥂', '🍻'}),
  food('Repas', '🍽️', {'🍕', '🍽️', '☕'}),
  music('Musique', '🎵', {'🎵', '🎸'}),
  sport('Sport', '⚽', {'⚽', '🏀', '🚴'}),
  games('Jeux', '🎮', {'🎮', '🎳', '🎯'}),
  culture('Culture', '🎨', {'🎨', '🎬', '📸', '🍿'}),
  outdoors('Plein air', '🌳', {'🏖️', '🌳', '🏕️'}),
  other('Autre', '✨', {});

  const EventCategory(this.label, this.emoji, this._emojis);

  /// French name shown on the filter chip.
  final String label;

  /// Emoji shown before [label].
  final String emoji;

  final Set<String> _emojis;

  /// The category an event icon belongs to.
  static EventCategory of(String emojiIcon) {
    final icon = _normalize(emojiIcon);
    for (final category in values) {
      if (category._emojis.any((emoji) => _normalize(emoji) == icon)) {
        return category;
      }
    }
    return other;
  }

  /// Drops the variation selector, so `🍽` and `🍽️` read as the same icon.
  static String _normalize(String emoji) => emoji.replaceAll('️', '').trim();
}

/// Extension on [Event] reading its [EventCategory].
extension EventCategoryOf on Event {
  EventCategory get category => EventCategory.of(emojiIcon);
}

/// Keeps the [events] whose category is in [categories]; an empty set keeps
/// them all (no filter).
List<Event> filterByCategories(
  List<Event> events,
  Set<EventCategory> categories,
) {
  if (categories.isEmpty) return events;
  return [
    for (final event in events)
      if (categories.contains(event.category)) event,
  ];
}
