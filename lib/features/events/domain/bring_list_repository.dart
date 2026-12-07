import 'bring_item.dart';

/// How the bring-list is read and written.
///
/// Declared in `domain/` so presentation depends on this contract and never on
/// Supabase. Failures the server enforces arrive as [BringListException].
abstract interface class BringListRepository {
  /// Follows [eventId]'s bring-list over realtime. Every emission is the full
  /// list with commitments and contributor names resolved.
  Stream<List<BringItem>> watch(String eventId);

  /// Adds an item.
  Future<void> addItem(NewBringItem draft);

  /// Patches an item.
  Future<void> updateItem(String itemId, BringItemPatch patch);

  /// Deletes an item and, by cascade, its commitments.
  Future<void> deleteItem(String itemId);

  /// Creates or replaces [userId]'s commitment on [itemId].
  Future<void> commit({
    required String itemId,
    required String userId,
    required int quantity,
  });

  /// Removes [userId]'s commitment on [itemId]; a no-op when there is none.
  Future<void> withdraw({required String itemId, required String userId});
}
