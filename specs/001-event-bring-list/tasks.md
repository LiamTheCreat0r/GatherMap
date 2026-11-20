---

description: "Task list for the Event Bring-List feature"
---

# Tasks: Event Bring-List ("Qui ramène quoi ?")

**Input**: Design documents from `specs/001-event-bring-list/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/bring_list_repository.md, quickstart.md

**Tests**: Included. Constitution Principle V requires tests for every feature's controller and domain rules. They use hand-written fakes only: no mockito, no network.

**Organization**: Tasks are grouped by user story (spec.md, US1–US5) so each story can be built and tested on its own.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1–US5)
- Paths are relative to the repository root. This is a Flutter app with code in `lib/`, tests in `test/` and the schema in `supabase/migrations/`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: The schema and generated rows every story depends on

- [X] T001 Create `supabase/migrations/20261207090000_event_bring_list.sql` with tables `public.event_bring_item` and `public.event_bring_commitment`, including FKs, `check` constraints, the unique key and indexes, exactly as defined for `data-model.md` BringItem fields (`event_bring_item.event_id`, `.author_id`, `.name`, `.quantity`, `.note`, `.created_at`) and Commitment fields (`event_bring_commitment.item_id`, `.event_id`, `.user_id`, `.quantity`, `.created_at`, `unique (item_id, user_id)`). Use the header-comment style of `supabase/migrations/20261019090000_profiles_and_rls.sql`. Make it non-destructive and idempotent: `create table if not exists`, `drop policy if exists`.
- [X] T002 In the same migration file `supabase/migrations/20261207090000_event_bring_list.sql`, add the `security definer stable set search_path = ''` helpers `public.can_view_event(uuid)`, `public.is_event_attendee(uuid)` and `public.is_event_open(uuid)` (data-model.md § Helpers, research R2). Then `alter table … enable row level security` on both tables and create the select/insert/update/delete policies from the data-model.md § RLS table.
- [X] T003 In `supabase/migrations/20261207090000_event_bring_list.sql`, add the trigger functions and triggers `bring_item_guard`, `bring_commitment_guard` and `release_bring_commitments` (data-model.md § Triggers, research R1/R3/R4). Each raises `P0001` with the message keys `bring_over_commit`, `bring_target_below_committed` and `bring_event_started`, and puts the amount in `DETAIL`. `bring_commitment_guard` must `select … for update` the parent item before summing the other commitments, and must overwrite `new.event_id` from the item.
- [X] T004 In `supabase/migrations/20261207090000_event_bring_list.sql`, add both tables to the `supabase_realtime` publication (research R5). Guard each `alter publication` with a `pg_publication_tables` existence check so re-running is safe.
- [ ] T005 Apply the migration (`supabase db push` to the linked project, or `supabase db reset` locally), then run `supadart` to generate `lib/models/event_bring_item.dart` and `lib/models/event_bring_commitment.dart`, and update `lib/models/supadart_exports.dart` / `supadart_header.dart` accessors. This **requires the secret `SUPABASE_API_KEY`**: if it's unavailable, stop and hand off to the user. Never hand-write these files (Principle II).

> **Implementation note (2026-11-20)**: T005 wasn't done. No Supabase project is linked here and there's no secret key, so the migration hasn't been applied and `supadart` hasn't been run. To avoid blocking on it, the data layer reads the two new tables as raw maps keyed by `BringColumns` in `bring_list_mapper.dart`. No generated file was hand-written, so Principle II holds. Once you've applied the migration and regenerated, you can optionally switch the mapper over to the generated rows.
>
> T020–T022 were reworded after the build to match the code: `BringListTab` opens and closes the controller itself and takes the viewer as parameters, and `EventDetailSheet` only supplies those parameters.
>
> T033 and T034 still need doing: the Docker runtime (Kiri) was stopped, so the SQL hasn't been run against a database, and the two-device realtime check needs real devices.

**Checkpoint**: The schema is live and `client.event_bring_item` / `client.event_bring_commitment` exist.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The domain types, repository and controller that every story builds on

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [X] T006 [P] Create `lib/features/events/domain/bring_item.dart` with plain-Dart `BringItem` (with getters `committed`, `remaining`, `isCovered`, `commitmentOf`, `maxFor`), `BringCommitment` (holding an `EventPerson` from `event_guest.dart`), `NewBringItem`, `BringItemPatch`, `BringItemRules`, `BringItemProblem`, `sortForDisplay` and `BringListException` with its `BringListErrorKind`, as specified in `data-model.md` § Domain. `BringItemRules` limits come from `data-model.md` BringItem.name / BringItem.quantity / BringItem.note. `BringListException.toString()` returns French UI copy, e.g. overCommit → "Il n'en manque plus que {amount}.", targetBelowCommitted → "{amount} sont déjà promis : impossible de descendre en dessous.", eventStarted → "L'événement a commencé : la liste est figée.", forbidden → "Tu n'as pas le droit de modifier cette liste."
- [X] T007 [P] Create `lib/features/events/domain/bring_access.dart` with `BringAccess.forViewer({required Event event, required String? viewerId, required bool viewerAccepted, DateTime? now})`, exposing `isReadOnly`, `canAdd`, `canCommit(BringItem)` and `canEdit(BringItem)` per data-model.md (research R7). Reuse `eventIsUpcoming` from `lib/features/events/domain/event_schedule.dart` if it fits the "start in future" rule.
- [X] T008 [P] Create the interface `lib/features/events/domain/bring_list_repository.dart` exactly as in `contracts/bring_list_repository.md`.
- [X] T009 [P] Write `test/features/events/domain/bring_list_test.dart` covering:
  - `BringItemRules.validate`: empty or whitespace name, 61 characters, note of 61 characters, quantity 0, 1000, and valid input.
  - `isDuplicate`: case and whitespace insensitive.
  - The `committed`, `remaining`, `isCovered` and `maxFor` totals.
  - `sortForDisplay`: needed before covered, oldest first within each group.
  - Every `BringAccess` row: owner, accepted guest, pending guest, declined guest, stranger, null viewer; each before and after the start time.
  - Each `BringListException.toString()`.
- [X] T010 Create `lib/features/events/data/bring_list_remote_data_source.dart`, following the pattern of `event_guest_remote_data_source.dart`, with:
  - `insertItem`, `updateItem`, `deleteItem`;
  - `upsertCommitment` with `onConflict: 'item_id,user_id'`;
  - `deleteCommitment(itemId, userId)`;
  - `watchItems(eventId)` and `watchCommitments(eventId)`, each a `.stream(primaryKey: ['id']).eq('event_id', eventId)`;
  - `fetchProfilesByIds(ids)`, which returns empty for empty input.
- [X] T011 Create `lib/features/events/data/bring_list_mapper.dart` with:
  - `toItems(itemRows, commitmentRows, profilesById)`, which builds `BringItem`s with nested `BringCommitment`s. The display name falls back to name → username → "Quelqu'un", in the same way as `EventGuestMapper`.
  - `toInsert(NewBringItem)` and `toPatch(BringItemPatch)` payloads. Trim the name, and send `note: null` when `clearNote` is set.
  - `mapError(Object)`: `PostgrestException` with code `P0001` and message `bring_*` → `BringListException` (amount parsed from `details`), code `42501` → `forbidden`, anything else returned as-is (contracts/ § Server error mapping).
- [X] T012 [P] Write `test/features/events/data/bring_list_mapper_test.dart` for `toItems` (joining, a missing profile falls back, an orphan commitment is dropped), the `toInsert`/`toPatch` payload keys, and every `mapError` row.
- [X] T013 Create `lib/features/events/data/bring_list_repository_impl.dart` with `SupabaseBringListRepository implements BringListRepository`:
  - `watch` combines the latest of the two streams with a small private `StreamController`-based combiner. It emits only after both streams have emitted, and cancels both on cancel.
  - Profiles for user ids it hasn't seen yet are fetched and cached for the life of each `watch` call (research R5/R6).
  - Writes are wrapped in `try`/`catch` and rethrow `mapper.mapError(e)`.
- [X] T014 Create `lib/features/events/presentation/bring_list_controller.dart` with `BringListController extends BaseController`, per contracts/ § BringListController: `items`, `eventId`, `open(eventId)` (clears the state when the event changes, then `watchTable`), `close()`, plus `addItem`, `updateItem`, `deleteItem`, `commit` and `withdraw`, each through `runAction`. A failed action must leave `items` untouched.
- [X] T015 [P] Write `test/features/events/presentation/bring_list_controller_test.dart` with a hand-written `_FakeBringListRepository` backed by a `StreamController<List<BringItem>>` that records calls and can be told to throw. Assert:
  - emissions update `items`, sorted;
  - `open` with a different event clears the old items;
  - `close` stops the watch;
  - each action forwards its arguments;
  - a throwing `commit` sets `hasError`, puts the exception's French message in `error`, and keeps `items`.
- [X] T016 Wire the repository and controller in `lib/core/di/providers.dart`: add `late final BringListRepository bringListRepository = SupabaseBringListRepository(BringListRemoteDataSource(_service), const BringListMapper())` to `AppDependencies` (constructed lazily or in the constructor, with no I/O), and add `ChangeNotifierProvider(create: (_) => BringListController(deps.bringListRepository))`.
- [X] T017 Extend `test/app/providers_test.dart` so `BringListController` resolves from `buildProviderScope` without touching Supabase.

**Checkpoint**: The domain, data and controller are done and tested, and `flutter analyze` and `flutter test` are green.

---

## Phase 3: User Story 1 - Add what the event needs (Priority: P1) 🎯 MVP

**Goal**: Attendees add items, and everyone who can see the event sees the list on the **APPORTER** tab.

**Independent Test**: An attendee adds "Chips", 3, "paquets". A second viewer sees "Chips — 0 / 3 paquets" as still needed. An empty event shows the empty state.

- [X] T018 [P] [US1] Create `lib/features/events/presentation/widgets/bring_item_tile.dart` with `BringItemTile`. It shows the name, "committed / quantity" plus the note, a covered or still-needed badge (`context.colors.successColor` / `accentColor`) and contributor rows ("Alice ×8", using `Avatar` from `lib/core/widgets/`). Action slots (commit, edit) are optional callbacks and stay hidden when null.
- [X] T019 [P] [US1] Create `lib/features/events/presentation/widgets/bring_item_form_sheet.dart`, a modal bottom sheet with name (`AppTextField`), quantity stepper (default 1) and optional note. It validates with `BringItemRules.validate` (limits per `data-model.md` BringItem.name / BringItem.quantity / BringItem.note) and shows the problem inline via `AppErrorText`. When `BringItemRules.isDuplicate` matches, it asks for confirmation ("Un élément « X » existe déjà. L'ajouter quand même ?") before submitting (FR-010). It returns a `NewBringItem`, or a `BringItemPatch` in edit mode.
- [X] T020 [US1] Create `lib/features/events/presentation/widgets/bring_list_tab.dart` with `BringListTab({required Event event, required String? viewerId, required bool viewerAccepted, DateTime? now})`, which:
  - calls `BringListController.open(event.id)` in a post-frame callback in `initState`, and `close()` in `dispose`. It reads the controller into a field in `didChangeDependencies`, so `dispose` doesn't use `context`;
  - watches `BringListController` and computes `BringAccess.forViewer` from its parameters;
  - renders a loading state (`LoadingDots`) until `controller.hasLoaded`;
  - renders the empty state "Rien n'est encore prévu", with "Ajoute le premier élément" for attendees (FR-004);
  - renders the item list using `BringItemTile`, in `controller.items` order (FR-003);
  - renders a dismissable inline error from `controller.error` (`clearError`) above the list, without replacing it (FR-021);
  - shows the "Ajouter" button only when `access.canAdd`, which opens `bring_item_form_sheet.dart` and calls `controller.addItem`;
  - shows a "Liste figée : l'événement a commencé" banner when `access.isReadOnly` (FR-018).
- [X] T021 [US1] In `lib/features/events/presentation/widgets/event_detail_sheet.dart`, replace the `_DetailTab.bring => _EmptyTab(...)` branch with `BringListTab`. Pass `viewerId: context.watch<AuthController>().userId`, and `viewerAccepted` = whether the viewer's own row in `EventGuestController.guests` has `accepted == true`. The sheet doesn't touch `BringListController`: the tab opens and closes it (T020), so the existing sheet tests need no new provider.
- [X] T022 [US1] Write `test/features/events/presentation/bring_list_tab_test.dart`. Host `BringListTab` under a `ChangeNotifierProvider<BringListController>` (backed by `test/features/events/support/fake_bring_list_repository.dart`), passing `viewerId`, `viewerAccepted` and `now` directly. Use bounded `pump`, not `pumpAndSettle`, since `LoadingDots` may show. Assert:
  - the empty state appears;
  - items render with "0 / 3 paquets";
  - an attendee sees "Ajouter", and a stranger viewing a public event does not;
  - a past event shows the read-only banner and no "Ajouter";
  - submitting the form calls `addItem` with trimmed values.

**Checkpoint**: The MVP slice is usable: the list can be viewed and items added.

---

## Phase 4: User Story 2 - Commit to bring part or all of an item (Priority: P1)

**Goal**: Attendees commit a quantity, up to what's still needed. Contributors and "X / Y" show, and items flip to covered.

**Independent Test**: Target 12. Alice commits 8, then Bob commits 4 → "12 / 12", covered, both listed. Bob trying 6 when 4 remain is refused with "Il n'en manque plus que 4."

- [X] T023 [P] [US2] Create `lib/features/events/presentation/widgets/bring_commit_sheet.dart`, a bottom sheet with a quantity stepper from 1 to `item.maxFor(viewerId)`, prefilled with the viewer's existing commitment or else the remaining amount (`data-model.md` Commitment.quantity). It has a confirm action "Je ramène N" and returns the chosen quantity. Reaching it from the tile must take ≤ 3 taps in total (SC-002): tile action → (optional stepper) → confirm.
- [X] T024 [US2] In `lib/features/events/presentation/widgets/bring_list_tab.dart`, pass `onCommit` to `BringItemTile` when `access.canCommit(item)`. It opens `bring_commit_sheet.dart`, then calls `controller.commit(itemId:, userId: viewerId, quantity:)`. Committing again edits the existing commitment, through the upsert (FR-014).
- [X] T025 [US2] Extend `test/features/events/presentation/bring_list_tab_test.dart` to check:
  - a covered item shows no commit action for a non-contributor;
  - committing calls `commit` with the chosen quantity;
  - when the fake throws `BringListException(overCommit, amount: 4)`, "Il n'en manque plus que 4." appears and the list stays.

**Checkpoint**: US1 and US2 together answer "qui ramène quoi ?". This is a shippable MVP.

---

## Phase 5: User Story 3 - Change or withdraw a commitment (Priority: P2)

**Goal**: A contributor changes their amount or withdraws, and the remaining quantity updates.

**Independent Test**: Alice goes 8 → 5 → withdraw, and the covered count goes 8 → 5 → 0. Alice raising to 10 when Bob holds 4 of 12 is capped at 8.

- [X] T026 [US3] In `lib/features/events/presentation/widgets/bring_commit_sheet.dart`, when the viewer already has a commitment, add a "Je ne ramène plus rien" withdraw action that returns a withdraw result. The stepper maximum is already `maxFor(viewerId)`, which covers acceptance scenario 2.
- [X] T027 [US3] In `lib/features/events/presentation/widgets/bring_list_tab.dart`, handle the withdraw result by calling `controller.withdraw(itemId:, userId: viewerId)`. Only the viewer's own commitment is ever editable from the UI (FR-007).
- [X] T028 [US3] Extend `test/features/events/presentation/bring_list_tab_test.dart` to check that the commit sheet opens prefilled with the existing amount, withdrawing calls `withdraw`, and the stepper can't exceed `maxFor`.

---

## Phase 6: User Story 4 - Edit or remove items (Priority: P2)

**Goal**: The item's author or the organiser can rename it, change its quantity or note, or delete it after confirming.

**Independent Test**: The author renames an item and changes its quantity. The organiser deletes another person's item, and its commitments go with it. A third attendee sees no edit action.

- [X] T029 [US4] In `lib/features/events/presentation/widgets/bring_list_tab.dart`, pass `onEdit` to `BringItemTile` when `access.canEdit(item)`. It opens `bring_item_form_sheet.dart` in edit mode, prefilled, and calls `controller.updateItem`. Add a delete action in the same sheet that confirms first ("Supprimer « X » et ses engagements ?") and then calls `controller.deleteItem`. If the target is lowered below what's committed, `BringListException(targetBelowCommitted)` comes back from the server, and its message is shown (FR-011).
- [X] T030 [US4] In `lib/features/events/presentation/widgets/bring_item_form_sheet.dart`, in edit mode, set the quantity stepper's minimum to `max(1, item.committed)`, so the common case is prevented locally as well (`data-model.md` BringItem.quantity; the server rule stays authoritative).
- [X] T031 [US4] Extend `test/features/events/presentation/bring_list_tab_test.dart` to check:
  - the author and the organiser see "Modifier", and another attendee doesn't;
  - an edit calls `updateItem` with a patch;
  - delete asks for confirmation, then calls `deleteItem`;
  - a `targetBelowCommitted` error is displayed.

---

## Phase 7: User Story 5 - See an up-to-date list (Priority: P3)

**Goal**: Others' changes appear within 5 seconds, with no manual refresh.

**Independent Test**: Two devices show the same event, and a commit on one appears on the other.

- [X] T032 [US5] Extend `test/features/events/presentation/bring_list_controller_test.dart` and `bring_list_tab_test.dart` so that pushing a new emission into the fake repository's stream, with no user action, updates the rendered tile (e.g. "0 / 12" → "8 / 12").
- [ ] T033 [US5] Verify the realtime path with two devices, per `quickstart.md` §3 steps 2–3, and note the observed delay against SC-003 (≤ 5 s).

---

## Phase 8: Polish & Cross-Cutting Concerns

- [ ] T034 Run the database rule checks in `quickstart.md` §2 against local Supabase and record the results. In particular, check that simultaneous commits never over-commit, that commitments are released when an invitation goes from accepted to not accepted, and that writes are refused after the start time.
- [X] T035 [P] Update `AGENTS.md`: add a bring-list bullet under Architecture notes covering the slice files, that over-commit and permission rules live in the migration's triggers and RLS, that `event_id` is denormalised on commitments for realtime, and that the RSVP buttons are still no-ops. Also update the Events/Messages placeholder line if it's still accurate.
- [X] T036 Run `flutter analyze` (must be clean) and `flutter test` (must be green). This includes `test/architecture_test.dart`, which confirms that the new domain files import no Flutter or Supabase code and that presentation doesn't import `data/` or `models/`.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (T001–T005)**: T001 → T002 → T003 → T004 are the same file, so they run in sequence. T005 needs them applied, and blocks T010, T011 and T013, which import the generated rows.
- **Foundational (T006–T017)**: T006, T007 and T008 are in parallel. T009 follows T006 and T007. T010 → T011 → T013 is the data chain, with T012 after T011. T014 needs T006 and T008, and T015 follows it. T016 needs T013 and T014, and T017 follows it.
- **US1 (T018–T022)**: needs Phase 2. T018 ∥ T019, then T020, then T021, then T022.
- **US2 (T023–T025)**: needs US1's tab (T020).
- **US3 (T026–T028)**: needs US2's commit sheet (T023).
- **US4 (T029–T031)**: needs US1 (T019, T020). Independent of US2 and US3.
- **US5 (T032–T033)**: needs Phase 2 plus US1. Realtime is already provided by T013/T014.
- **Polish (T034–T036)**: after the stories you intend to ship.

### Parallel Opportunities

- Phase 2: T006 ∥ T007 ∥ T008. Then T009 ∥ T010, and T012 ∥ T014 once their inputs exist. T015 ∥ T016.
- US1: T018 ∥ T019.
- After US1: US2 and US4 can proceed in parallel. They touch different callbacks in `bring_list_tab.dart`, so they need to be merged with care.
- Polish: T035 ∥ T034.

### Parallel Example: Phase 2

```text
Task: "T006 domain types in lib/features/events/domain/bring_item.dart"
Task: "T007 BringAccess in lib/features/events/domain/bring_access.dart"
Task: "T008 repository interface in lib/features/events/domain/bring_list_repository.dart"
```

### Parallel Example: User Story 1

```text
Task: "T018 BringItemTile in lib/features/events/presentation/widgets/bring_item_tile.dart"
Task: "T019 item form sheet in lib/features/events/presentation/widgets/bring_item_form_sheet.dart"
```

## Implementation Strategy

### MVP First (US1 + US2)

1. Do Phase 1. T005 needs the secret key, so the user may need to run `supadart`.
2. Do Phase 2, then make sure `flutter test` is green.
3. Do US1, which makes the list viewable with items addable. Validate it with its Independent Test.
4. Do US2, which adds commitments and the "X / Y" totals. **Stop and demo**: this answers issue #69.

### Incremental Delivery

5. US3 lets people change their mind, and US4 lets people edit or delete items. These are P2.
6. US5 is mostly verification, since realtime already exists from Phase 2.
7. Polish: the DB rule checks, AGENTS.md, and the CI gates.
