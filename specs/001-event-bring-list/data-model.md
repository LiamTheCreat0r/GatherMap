# Data Model: Event Bring-List

## Database (new migration `supabase/migrations/20261207090000_event_bring_list.sql`)

### `public.event_bring_item`

| Column | Type | Rules |
|--------|------|-------|
| `id` | `uuid` PK | `default gen_random_uuid()` |
| `event_id` | `uuid` not null | FK → `event(id)` **on delete cascade** (FR-019); immutable after insert |
| `author_id` | `uuid` not null | FK → `profiles(id)` on delete cascade; must equal `auth.uid()` on insert; immutable |
| `name` | `text` not null | `check (char_length(btrim(name)) between 1 and 60)` |
| `quantity` | `integer` not null default 1 | `check (quantity between 1 and 999)`; trigger: `>=` sum of commitments |
| `note` | `text` null | `check (note is null or char_length(note) <= 60)` |
| `created_at` | `timestamptz` not null | `default now()` |

Index: `(event_id, created_at)`.

### `public.event_bring_commitment`

| Column | Type | Rules |
|--------|------|-------|
| `id` | `uuid` PK | `default gen_random_uuid()` |
| `item_id` | `uuid` not null | FK → `event_bring_item(id)` **on delete cascade** (FR-012) |
| `event_id` | `uuid` not null | Copied from the item by the trigger; the client value is ignored (research R4) |
| `user_id` | `uuid` not null | FK → `profiles(id)` on delete cascade; must equal `auth.uid()` |
| `quantity` | `integer` not null | `check (quantity between 1 and 999)`; trigger: fits in the remainder (R1) |
| `created_at` | `timestamptz` not null | `default now()` |

Constraints: `unique (item_id, user_id)` (FR-014: one commitment per person per item; the client upserts on this key). Index: `(event_id)`.

### Helpers (all `security definer stable`, `search_path = ''`)

- `can_view_event(uuid)`: event is public, or the caller owns it, or the caller is invited.
- `is_event_attendee(uuid)`: the caller owns the event, or has an invitation with `accepted = true`.
- `is_event_open(uuid)`: `scheduled_at > now()`.

### Triggers

| Trigger | When | Effect |
|---------|------|--------|
| `bring_item_guard` | before update on item | Keeps `event_id`/`author_id` unchanged. Raises `bring_target_below_committed` (DETAIL = committed) if `quantity <` the sum committed. |
| `bring_commitment_guard` | before insert/update on commitment | Sets `event_id` from the item (raises `bring_item_missing` if the item is gone), locks the item `FOR UPDATE`, raises `bring_event_started` if the event isn't open, and raises `bring_over_commit` (DETAIL = remaining for this user) if `quantity > item.quantity − Σ(others)`. |
| `release_bring_commitments` | after update of `accepted` / after delete on `event_invitation` | When a guest stops attending (`old.accepted` was true and the row now isn't), deletes their commitments for that event. |

### RLS

| Table | select | insert | update | delete |
|-------|--------|--------|--------|--------|
| item | `can_view_event(event_id)` | `author_id = uid and is_event_attendee and is_event_open` | `(author_id = uid or is_event_owner) and is_event_open` | same as update |
| commitment | `can_view_event(event_id)` | `user_id = uid and is_event_attendee(event_id) and is_event_open(event_id)` | same as insert | same as insert |

Both tables are added to `supabase_realtime`.

## Data-layer rows

There are no Supadart rows for these tables yet: generation needs the migration applied and the secret key. For now, `BringListRemoteDataSource` reads and writes plain row maps through `client.from(...)`, keyed by the table and column constants in `BringColumns` (`data/bring_list_mapper.dart`). `BringListMapper` is still the only place that turns rows into domain objects. Contributor profiles use the existing generated `Profile` row.

After `supadart` is re-run, `lib/models/event_bring_item.dart` and `event_bring_commitment.dart` will appear. They must never be hand-edited. Switching the mapper over to them is optional and only touches `data/`.

The commitment upsert leaves out `event_id`, because `bring_commitment_guard` fills it from the item before constraints and RLS are checked.

## Domain (`lib/features/events/domain/`, plain Dart)

```text
BringItem
  id, eventId, authorId, name, quantity, note?, createdAt
  commitments: List<BringCommitment>
  committed  → Σ commitments.quantity
  remaining  → quantity − committed
  isCovered  → remaining == 0
  commitmentOf(userId) → BringCommitment?
  maxFor(userId) → remaining + (commitmentOf(userId)?.quantity ?? 0)

BringCommitment
  id, itemId, userId, quantity
  person: EventPerson   (reused from event_guest.dart; falls back to a generic label)

NewBringItem   { eventId, authorId, name, quantity = 1, note? }
BringItemPatch { name?, quantity?, note?, clearNote = false }

BringItemRules (static)
  nameMaxLength = 60, noteMaxLength = 60, minQuantity = 1, maxQuantity = 999
  validate(name, quantity, note) → BringItemProblem?  (emptyName | nameTooLong | noteTooLong | quantityOutOfRange)
  isDuplicate(name, items) → bool   (trimmed, case-insensitive)

sortForDisplay(items) → still-needed first, then covered; each group oldest first  (FR-003)

BringAccess.forViewer(event, viewerId, viewerAccepted, now)
  isReadOnly   → !event start in future
  canAdd       → !isReadOnly && (viewerId == event.ownerId || viewerAccepted)
  canCommit(item)  → canAdd && (item.remaining > 0 || item.commitmentOf(viewerId) != null)
  canEdit(item)    → !isReadOnly && (item.authorId == viewerId || event.ownerId == viewerId)

BringListException { kind: overCommit | targetBelowCommitted | eventStarted | itemMissing | forbidden, amount? }
  toString() → French UI message, e.g. "Il n'en manque plus que 4."
```

### State transitions (one item)

```text
needed (committed < quantity) ──commit/raise──▶ covered (committed == quantity)
covered ──withdraw / lower commitment / raise target / guest leaves──▶ needed
any ──event starts──▶ read-only (state frozen, still visible)
any ──delete item / delete event──▶ gone (commitments cascade)
```
