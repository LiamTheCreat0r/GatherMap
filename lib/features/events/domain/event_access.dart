import 'event.dart';

/// Who may see one event according to the signed-in user's links to it.
///
/// Mirrors the `event_select_visible` policy: the owner, an invited person,
/// and a member of a circle the event is shared with. The repository applies
/// this filter on top of the database rule so an event the user is no longer
/// concerned by can never reach the map or the Events tab.
class EventAccess {
  const EventAccess({
    required this.viewerId,
    this.invitedEventIds = const {},
    this.circleEventIds = const {},
  });

  /// The signed-in user whose access this describes.
  final String viewerId;

  /// Events with an `event_invitation` row addressed to [viewerId].
  final Set<String> invitedEventIds;

  /// Events shared with a circle [viewerId] owns or belongs to.
  final Set<String> circleEventIds;

  /// Whether [event] is visible to [viewerId].
  bool canView(Event event) =>
      event.ownerId == viewerId ||
      invitedEventIds.contains(event.id) ||
      circleEventIds.contains(event.id);
}
