import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../models/profile.dart' as row;
import '../domain/bring_item.dart';
import '../domain/event_guest.dart';
import 'event_guest_mapper.dart';

/// Table and column names of the bring-list schema
/// (`supabase/migrations/20261207090000_event_bring_list.sql`).
abstract final class BringColumns {
  static const itemTable = 'event_bring_item';
  static const commitmentTable = 'event_bring_commitment';

  static const id = 'id';
  static const eventId = 'event_id';
  static const authorId = 'author_id';
  static const itemId = 'item_id';
  static const userId = 'user_id';
  static const name = 'name';
  static const quantity = 'quantity';
  static const note = 'note';
  static const createdAt = 'created_at';
}

/// The single bridge between bring-list rows and the domain.
class BringListMapper {
  const BringListMapper({EventGuestMapper people = const EventGuestMapper()})
    : _people = people;

  final EventGuestMapper _people;

  /// Builds the items of one event with their commitments nested.
  ///
  /// A commitment whose item is not in [itemRows] (e.g. the item stream has
  /// not caught up yet) is dropped rather than shown orphaned.
  List<BringItem> toItems({
    required List<Map<String, dynamic>> itemRows,
    required List<Map<String, dynamic>> commitmentRows,
    required Map<String, row.Profile> profilesById,
  }) {
    final byItem = <String, List<BringCommitment>>{};
    for (final data in commitmentRows) {
      final itemId = data[BringColumns.itemId] as String? ?? '';
      final userId = data[BringColumns.userId] as String? ?? '';
      byItem
          .putIfAbsent(itemId, () => [])
          .add(
            BringCommitment(
              id: data[BringColumns.id] as String? ?? '',
              itemId: itemId,
              person: personFor(userId, profilesById),
              quantity: _int(data[BringColumns.quantity]),
            ),
          );
    }

    return [
      for (final data in itemRows)
        BringItem(
          id: data[BringColumns.id] as String? ?? '',
          eventId: data[BringColumns.eventId] as String? ?? '',
          authorId: data[BringColumns.authorId] as String? ?? '',
          name: data[BringColumns.name] as String? ?? '',
          quantity: _int(data[BringColumns.quantity], fallback: 1),
          note: _nonEmpty(data[BringColumns.note] as String?),
          createdAt: _date(data[BringColumns.createdAt]),
          commitments: byItem[data[BringColumns.id]] ?? const [],
        ),
    ];
  }

  /// Contributor shown for [userId]; a generic label when the profile is
  /// unknown.
  EventPerson personFor(String userId, Map<String, row.Profile> profilesById) =>
      _people.toPerson(profilesById[userId]) ??
      EventPerson(id: userId, displayName: 'Quelqu’un');

  Map<String, dynamic> toInsert(NewBringItem draft) => {
    BringColumns.eventId: draft.eventId,
    BringColumns.authorId: draft.authorId,
    BringColumns.name: draft.name.trim(),
    BringColumns.quantity: draft.quantity,
    BringColumns.note: _nonEmpty(draft.note?.trim()),
  };

  Map<String, dynamic> toPatch(BringItemPatch patch) => {
    if (patch.name != null) BringColumns.name: patch.name!.trim(),
    if (patch.quantity != null) BringColumns.quantity: patch.quantity,
    if (patch.clearNote)
      BringColumns.note: null
    else if (patch.note != null)
      BringColumns.note: _nonEmpty(patch.note!.trim()),
  };

  /// Turns a server refusal into a [BringListException]; anything else is
  /// returned unchanged for `describeError`.
  Object mapError(Object error) {
    if (error is! PostgrestApiException) return error;

    if (error.errorCode == '42501') {
      return const BringListException(BringListErrorKind.forbidden);
    }
    if (error.errorCode != 'P0001') return error;

    final amount = int.tryParse('${error.details ?? ''}'.trim());
    return switch (error.message) {
      'bring_over_commit' => BringListException(
        BringListErrorKind.overCommit,
        amount: amount,
      ),
      'bring_target_below_committed' => BringListException(
        BringListErrorKind.targetBelowCommitted,
        amount: amount,
      ),
      'bring_event_started' => const BringListException(
        BringListErrorKind.eventStarted,
      ),
      'bring_item_missing' => const BringListException(
        BringListErrorKind.itemMissing,
      ),
      _ => error,
    };
  }

  static int _int(Object? value, {int fallback = 0}) => switch (value) {
    final int v => v,
    final num v => v.toInt(),
    final String v => int.tryParse(v) ?? fallback,
    _ => fallback,
  };

  static DateTime _date(Object? value) =>
      value is String ? (DateTime.tryParse(value) ?? DateTime(0)) : DateTime(0);

  static String? _nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;
}
