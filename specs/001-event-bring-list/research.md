# Research: Event Bring-List

There were no `NEEDS CLARIFICATION` items in the Technical Context. Each section below records one design decision, why it was chosen, and the alternatives considered.

## R1. Where the over-commit rule is enforced (FR-015, SC-004)

- **Decision**: A `BEFORE INSERT OR UPDATE` trigger on `event_bring_commitment` locks the parent item row (`SELECT … FOR UPDATE`), adds up the *other* commitments, and raises `bring_over_commit` (with the remaining quantity in `DETAIL`) if the new quantity doesn't fit. A matching trigger on `event_bring_item` refuses a `quantity` lower than what's already committed (`bring_target_below_committed`).
- **Rationale**: RLS can't see sibling rows' totals, and a client-side check loses races. Locking the item row serialises concurrent commitments to the same item, so the first one wins and the second sees the true remainder (spec edge case "Simultaneous commitments").
- **Alternatives**:
  - A `CHECK` constraint: it can't aggregate.
  - A stored `committed` counter column: a second source of truth.
  - A `SECURITY DEFINER` RPC for every write: it would duplicate RLS, and plain PostgREST insert/upsert plus triggers is enough.

## R2. Permission model (FR-005 to FR-008, FR-018)

- **Decision**: Add three `SECURITY DEFINER` helpers next to the existing `is_event_owner` / `is_event_invited`:
  - `can_view_event(e)`: public, owner, or invited. This mirrors `event_select_visible`.
  - `is_event_attendee(e)`: owner, or an invitation with `accepted = true`.
  - `is_event_open(e)`: `scheduled_at > now()`.

  The policies:
  - **select**: `can_view_event`.
  - **item insert**: `author_id = auth.uid() and is_event_attendee and is_event_open`.
  - **item update/delete**: `(author_id = auth.uid() or is_event_owner) and is_event_open`.
  - **commitment insert/update/delete**: `user_id = auth.uid() and is_event_attendee and is_event_open`.
- **Rationale**: This follows the pattern the RLS migration already set up. The definer functions avoid the "infinite recursion in policy" problem, and every rule is enforced server-side, as FR-008 requires.
- **Alternatives**: Plain subqueries in the policies were rejected because they cause the recursion that file already documents.

## R3. Releasing commitments when a guest stops attending (FR-017)

- **Decision**: An `AFTER UPDATE OF accepted OR DELETE` trigger on `event_invitation` (`SECURITY DEFINER`). When a row goes from `accepted = true` to anything else, or is deleted, it deletes that user's commitments for that event. Items the guest authored are kept.
- **Rationale**: It works however the invitation changes, whether from the (not yet wired) RSVP buttons, the organiser removing a guest, or another client. It needs definer rights because the organiser can't delete other people's commitments through RLS.
- **Alternatives**: Client-side cleanup in the controller was rejected: other clients would skip it, and it would race.

## R4. `event_id` on the commitment row

- **Decision**: `event_bring_commitment` keeps its own `event_id`, set by the trigger from the parent item and never trusted from the client.
- **Rationale**: Supabase realtime `.stream()` accepts one `eq` filter, so both tables can then be streamed with `event_id=eq.<id>`. It also makes the R3 cleanup and the RLS checks single-table lookups.
- **Alternatives**:
  - Streaming every commitment and filtering on the client: this leaks volume and costs bandwidth.
  - A view: views can't be streamed over realtime.

## R5. Realtime shape (FR-020, SC-003)

- **Decision**: The data source exposes two filtered streams, items and commitments. `SupabaseBringListRepository.watch(eventId)` combines the latest value of each into one `Stream<List<BringItem>>`. A small hand-written `combineLatest` avoids adding a dependency. Contributor profiles are fetched by id the first time an id appears, then cached for the life of the stream. Both tables are added to the `supabase_realtime` publication.
- **Rationale**: `BaseController.watchTable` holds one subscription, so the controller should see a single stream of domain objects. Realtime postgres-changes respects RLS, so viewers only receive rows they can select.
- **Alternatives**:
  - Adding `rxdart` for `combineLatest`: a new dependency for one function.
  - Polling: fails the 5-second target, or costs more.

## R6. Contributor names

- **Decision**: Resolve names from `profiles` by id inside the data layer, using the existing `EventGuestRemoteDataSource.fetchProfilesByIds` logic as a pattern. Results are mapped to the existing domain `EventPerson`.
- **Rationale**: `event_invitation_select` only lets a guest see *their own* invitation, so the sheet's `EventGuestBook` doesn't hold other guests' names when the viewer is a guest. `profiles` is readable by every signed-in user.
- **Alternatives**: Reusing `EventGuestController`'s book: it's incomplete for guests.

## R7. Which actions the viewer sees (UI side of FR-005 to FR-007, FR-018)

- **Decision**: A pure domain function, `BringAccess.forViewer(event, viewerId, viewerAccepted, now)`, decides which controls to show. `viewerAccepted` comes from the viewer's own invitation, which they can always read, already loaded by `EventGuestController`.
- **Rationale**: It's testable without Flutter and mirrors the server rules. The server stays authoritative, and a stale UI still gets refused with a clear message.

## R8. Error surface (FR-021)

- **Decision**: The triggers raise `P0001` with stable message keys (`bring_over_commit`, `bring_target_below_committed`, `bring_event_started`). The data layer maps these to a domain `BringListException` with a `kind` and an optional number. Its `toString()` returns the French UI message, so the existing `describeError` fallback renders it unchanged. RLS denials (`42501`) map to `kind: forbidden`.
- **Rationale**: This doesn't touch `lib/core/error/`, and messages are worded in one place.

## R9. Duplicate-name warning (FR-010)

- **Decision**: The check runs client-side only, comparing case-insensitive, trimmed names against the items already loaded. It shows a confirm dialog and doesn't block.
- **Rationale**: It's a non-blocking hint, so there's no need for a server rule.

## R10. Where the UI goes

- **Decision**: Replace the `_DetailTab.bring` (`APPORTER`) placeholder in `event_detail_sheet.dart` with a `BringListTab` widget in `features/events/presentation/widgets/bring_list_tab.dart`, plus a small add/edit item sheet and a quantity stepper sheet for committing.
- **Rationale**: The tab already exists with the right label and icon, and the spec assumes the list lives on the detail view. Splitting it out keeps the 1,200-line sheet from growing.

## Out of scope / noted dependency

- The RSVP buttons in `_RsvpActionBar` are currently no-ops (`onAttend: () {}`). Until they're wired (a separate issue), only the organiser and guests accepted by other means can contribute. Viewing works for everyone allowed to see the event.
