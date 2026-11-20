# Quickstart: validating the Event Bring-List

The schema is in [data-model.md](./data-model.md), and the interfaces are in [contracts/bring_list_repository.md](./contracts/bring_list_repository.md).

## 1. Automated (no network, CI gate)

```bash
flutter analyze
flutter test test/features/events/domain/bring_list_test.dart
flutter test test/features/events/data/bring_list_mapper_test.dart
flutter test test/features/events/presentation/bring_list_controller_test.dart
flutter test test/features/events/presentation/bring_list_tab_test.dart
flutter test test/architecture_test.dart
flutter test
```

Expected results:
- **Domain**: the item rules, the totals (`committed`, `remaining`, `maxFor`), `sortForDisplay`, and every row of `BringAccess` (owner, accepted, pending, declined, stranger; before and after start) pass.
- **Mapper**: rows plus profiles become `BringItem`s, and Postgres errors map to the right `BringListException` kinds.
- **Controller**: with a fake repository on a `StreamController`, emissions update `items`, and a failed `commit` sets `error` without clearing `items`.
- **Widget**: the empty state appears, needed items are listed before covered ones, a non-attendee sees no controls, a started event is read-only, and committing calls the repository.

## 2. Database rules (local Supabase)

```bash
supabase db reset          # applies all migrations incl. 20261207090000_event_bring_list.sql
supadart                   # regenerate lib/models/ (needs SUPABASE_URL + secret SUPABASE_API_KEY)
```

In the SQL editor, impersonate users (`set local role authenticated; set local request.jwt.claims = '{"sub":"<uuid>"}';`) and check:

| Scenario | Expected |
|----------|----------|
| Organiser inserts an item on a future event | ok |
| Accepted guest commits 8 of 12, then a second guest commits 6 | the second fails, `bring_over_commit`, detail `4` |
| Two sessions commit the last 4 at the same time | exactly one succeeds |
| The author lowers the target to 6 while 8 are committed | `bring_target_below_committed`, detail `8` |
| A guest with a pending invitation inserts an item | RLS refusal |
| A third attendee updates someone else's item | 0 rows / refusal |
| The organiser deletes another person's item | ok, commitments gone |
| A guest's invitation goes `accepted` true → false | their commitments are deleted, their items remain |
| Any write after `scheduled_at` has passed | refused |
| A stranger selects the list of a private event | 0 rows; of a public event: rows visible |
| The event is deleted | items and commitments are gone |

## 3. In the app

```bash
flutter run --dart-define-from-file=.env
```

1. As the organiser, open an upcoming event pin, go to the **APPORTER** tab, and add "Bières", 12, "bouteilles". It shows "0 / 12 bouteilles" as needed.
2. On a second device, signed in as an accepted guest with the same event open, the item appears within 5 s. Commit 8 → both devices show 8 / 12 and the guest's name.
3. On the first device, commit 4 → "12 / 12", the item shows as covered and moves below the needed items.
4. On the guest device, try to raise the commitment to 10 → the message says only 8 are possible, and the list doesn't change.
5. Open a public event you're not attending → the list is visible with no add or commit buttons.
