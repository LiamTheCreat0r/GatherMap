# Contract: `BringListRepository` (domain interface)

File: `lib/features/events/domain/bring_list_repository.dart`. It's implemented by `SupabaseBringListRepository` in `data/` and faked by hand in tests.

```dart
abstract interface class BringListRepository {
  /// Follows [eventId]'s bring-list over realtime. Every emission is the
  /// full list with commitments and contributor names resolved.
  Stream<List<BringItem>> watch(String eventId);

  /// Adds an item. Throws BringListException(forbidden | eventStarted).
  Future<void> addItem(NewBringItem draft);

  /// Patches an item. Throws BringListException(targetBelowCommitted |
  /// forbidden | eventStarted).
  Future<void> updateItem(String itemId, BringItemPatch patch);

  /// Deletes an item and, by cascade, its commitments.
  Future<void> deleteItem(String itemId);

  /// Creates or replaces [userId]'s commitment on [itemId] (upsert on
  /// item_id + user_id). Throws BringListException(overCommit, amount:
  /// remaining) | itemMissing | forbidden | eventStarted.
  Future<void> commit({
    required String itemId,
    required String userId,
    required int quantity,
  });

  /// Removes [userId]'s commitment on [itemId]; a no-op if there is none.
  Future<void> withdraw({required String itemId, required String userId});
}
```

## Server error mapping (data layer)

| Postgres | Meaning | Domain |
|----------|---------|--------|
| `P0001` `bring_over_commit`, DETAIL `n` | Commitment exceeds the remainder | `BringListException(overCommit, amount: n)` |
| `P0001` `bring_target_below_committed`, DETAIL `n` | Target lowered below what's committed | `BringListException(targetBelowCommitted, amount: n)` |
| `P0001` `bring_event_started` | Event already started | `BringListException(eventStarted)` |
| `P0001` `bring_item_missing` | Item deleted while committing | `BringListException(itemMissing)` |
| `42501` / RLS refusal | Not an attendee, not the author or owner, or started | `BringListException(forbidden)` |
| anything else | — | rethrown as-is, rendered by `describeError` |

# Contract: `BringListController` (presentation)

File: `lib/features/events/presentation/bring_list_controller.dart`. It extends `BaseController`, registered in `buildProviderScope` with `deps.bringListRepository`.

| Member | Behaviour |
|--------|-----------|
| `items` | Sorted with `sortForDisplay` |
| `hasLoaded` | Whether the first emission for `eventId` has arrived; the tab shows `LoadingDots` until then |
| `eventId` | The list currently being followed |
| `open(String eventId)` | Clears the old list if the event differs, then `watchTable(repo.watch(eventId))`. Called by `BringListTab` in a post-frame callback when the tab mounts. |
| `close()` | `stopWatch()` and clears the state. Called by `BringListTab.dispose`, i.e. when the tab is left or the sheet closes. |
| `addItem(...)`, `updateItem(...)`, `deleteItem(...)`, `commit(...)`, `withdraw(...)` | Each goes through `runAction`; a failure lands in `error` and the list is untouched (FR-021) |

Note: `runAction` failing sets `status = error` while the realtime watch keeps running. The tab shows `error` as a dismissable inline message (`clearError`) above the list rather than replacing the list.
