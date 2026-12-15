import 'package:flutter/foundation.dart';

import '../domain/event.dart';
import '../domain/event_category.dart';

/// The event types picked in the filter, shared by the map and the Events tab
/// so both show the same events.
///
/// Pure UI state: no I/O, so it is a plain [ChangeNotifier] rather than a
/// `BaseController`. An empty selection means "every type".
class EventTypeFilter extends ChangeNotifier {
  Set<EventCategory> _selected = const {};

  /// Picked types. A new set instance after every change, so a listener can
  /// detect one with `identical`.
  Set<EventCategory> get selected => _selected;

  /// Whether some types are filtered out.
  bool get isActive => _selected.isNotEmpty;

  /// Whether [category] is picked.
  bool isSelected(EventCategory category) => _selected.contains(category);

  /// Picks [category], or unpicks it when it already is.
  void toggle(EventCategory category) {
    final next = {..._selected};
    if (!next.remove(category)) next.add(category);
    _selected = Set.unmodifiable(next);
    notifyListeners();
  }

  /// Shows every type again.
  void clear() {
    if (_selected.isEmpty) return;
    _selected = const {};
    notifyListeners();
  }

  /// [events] restricted to the picked types.
  List<Event> apply(List<Event> events) =>
      filterByCategories(events, _selected);
}
