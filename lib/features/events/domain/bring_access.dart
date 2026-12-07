import 'bring_item.dart';
import 'event.dart';

/// What the current viewer may do on an event's bring-list.
///
/// Mirrors the server's RLS so the UI only offers allowed actions; the server
/// stays authoritative and refuses anything a stale screen still offers.
class BringAccess {
  const BringAccess._({
    required this.viewerId,
    required this.isReadOnly,
    required this.isOrganizer,
    required this.isAttendee,
  });

  /// Access for [viewerId] on [event].
  ///
  /// [viewerAccepted] is whether the viewer's own invitation is accepted; the
  /// organiser counts as attending regardless.
  factory BringAccess.forViewer({
    required Event event,
    required String? viewerId,
    required bool viewerAccepted,
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    final isOrganizer = viewerId != null && viewerId == event.ownerId;
    return BringAccess._(
      viewerId: viewerId,
      isReadOnly: !event.scheduledAt.isAfter(reference),
      isOrganizer: isOrganizer,
      isAttendee: viewerId != null && (isOrganizer || viewerAccepted),
    );
  }

  final String? viewerId;

  /// The event has started: nobody may change the list any more.
  final bool isReadOnly;

  final bool isOrganizer;

  /// Organiser or accepted guest.
  final bool isAttendee;

  /// May add items.
  bool get canAdd => !isReadOnly && isAttendee;

  /// May commit to [item], or change an existing commitment on it.
  bool canCommit(BringItem item) =>
      canAdd && (item.remaining > 0 || item.commitmentOf(viewerId) != null);

  /// May rename, change or delete [item].
  bool canEdit(BringItem item) =>
      !isReadOnly &&
      viewerId != null &&
      (item.authorId == viewerId || isOrganizer);
}
