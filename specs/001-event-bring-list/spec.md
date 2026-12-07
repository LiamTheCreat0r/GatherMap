# Feature Specification: Event Bring-List ("Qui ramène quoi ?")

**Feature Branch**: `create-event-bring-list`

**Created**: 2026-11-20

**Status**: Draft

**Input**: User description: "https://github.com/LiamTheCreat0r/GatherMap/issues/69 — Gérer qui ramène quoi?" (Manage who brings what). The issue has no description. Scope decisions confirmed with the requester:
- The organiser and accepted guests can both add items.
- An item has a target quantity that several people can share.
- Anyone who can see the event can read the list; only attendees can add items or commit to them.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add what the event needs (Priority: P1)

An attendee opens an event and adds things the group needs to the event's bring-list. An attendee is the organiser or a guest who accepted the invitation. Each item has a name (e.g. "Bières"), a target quantity (e.g. 12) and an optional unit or note (e.g. "bouteilles"). Everyone who can see the event sees the item appear on the list.

**Why this priority**: Without items there is nothing to coordinate. This is the foundation of the feature, and even on its own it beats coordinating in chat.

**Independent Test**: An attendee adds an item to an event, then a second attendee opens the same event and sees that item with its name, target quantity and note.

**Acceptance Scenarios**:

1. **Given** an attendee viewing an upcoming event, **When** they add an item named "Chips" with quantity 3 and note "paquets", **Then** the item appears on the list as "Chips — 0 / 3 paquets" and shows as still needed.
2. **Given** an attendee adding an item, **When** they leave the quantity untouched, **Then** the item is created with a target quantity of 1.
3. **Given** an attendee adding an item, **When** they submit an empty name, **Then** the item is not created and they are told that a name is required.
4. **Given** an event with no items, **When** anyone views its bring-list, **Then** an empty state explains that nothing has been listed yet, and attendees are invited to add the first item.

---

### User Story 2 - Commit to bring part or all of an item (Priority: P1)

An attendee picks an item and commits to bringing some or all of the remaining quantity. The item shows each contributor with their amount and how much is covered ("8 / 12"). Once the full target is committed, the item shows as covered.

**Why this priority**: This is the core question in the issue: who brings what. Together with Story 1, it makes a usable MVP.

**Independent Test**: With an item of target 12, one attendee commits 8 and another commits 4. Each viewer sees both contributors and their amounts, and sees the item as covered.

**Acceptance Scenarios**:

1. **Given** an item "Bières" with target 12 and nothing committed, **When** Alice commits 8, **Then** the item shows "8 / 12" with Alice ×8, and still shows as needed.
2. **Given** "Bières" at 8 / 12, **When** Bob commits 4, **Then** the item shows "12 / 12" with Alice ×8 and Bob ×4, and shows as covered.
3. **Given** "Bières" at 8 / 12, **When** Bob tries to commit 6, **Then** the commitment is refused and Bob is told that only 4 are still needed.
4. **Given** an item that is fully covered, **When** an attendee who has not committed views it, **Then** they cannot commit to it.
5. **Given** Alice already committed to an item, **When** she commits to it again, **Then** her existing commitment is changed rather than a second one being added.

---

### User Story 3 - Change or withdraw a commitment (Priority: P2)

A contributor changes how much they will bring or withdraws entirely, and the remaining quantity updates for everyone.

**Why this priority**: Plans change. Without this, the list goes stale and loses trust, but the MVP works without it.

**Independent Test**: A contributor lowers their amount from 8 to 5, then withdraws. The covered count goes 8 → 5 → 0.

**Acceptance Scenarios**:

1. **Given** Alice committed 8 of 12, **When** she changes it to 5, **Then** the item shows "5 / 12".
2. **Given** Alice committed 8 of 12 and Bob committed 4, **When** Alice tries to raise hers to 10, **Then** the change is refused because only 8 can be hers (12 − 4).
3. **Given** Alice committed 8, **When** she withdraws, **Then** she no longer appears on the item and its covered count drops by 8.
4. **Given** Alice committed to an item, **When** another attendee views it, **Then** they cannot change or withdraw Alice's commitment.

---

### User Story 4 - Edit or remove items (Priority: P2)

The person who added an item, or the event organiser, can rename it, change its target quantity or note, or delete it.

**Why this priority**: This fixes typos and changing needs. It's less frequent than committing.

**Independent Test**: The item's author renames it and changes its quantity, and the organiser deletes an item someone else added. Both changes are visible to other viewers.

**Acceptance Scenarios**:

1. **Given** Bob added "Chips", **When** Bob renames it to "Chips & dips", **Then** everyone sees the new name.
2. **Given** an item at 8 / 12 committed, **When** its author tries to lower the target to 6, **Then** the change is refused and they are told that 8 are already committed.
3. **Given** an item with commitments, **When** the organiser deletes it, **Then** the item and all its commitments disappear, after the organiser confirms.
4. **Given** Bob added an item, **When** Carol (an attendee who is neither Bob nor the organiser) views it, **Then** she cannot edit or delete it.

---

### User Story 5 - See an up-to-date list (Priority: P3)

While someone has the event open, changes others make to the bring-list show up without a manual refresh.

**Why this priority**: This avoids two people buying the same thing. It's still valuable without it, because reopening the event shows current data.

**Independent Test**: Two devices show the same event, and a commitment made on one appears on the other without any action.

**Acceptance Scenarios**:

1. **Given** Alice and Bob are both viewing the event, **When** Bob commits to an item, **Then** Alice's list reflects it within 5 seconds.

---

### Edge Cases

- **Simultaneous commitments**: two attendees commit to the last remaining units at the same moment. The first to land succeeds, and the second is refused with the up-to-date remaining quantity. The covered quantity never exceeds the target.
- **Target below what's committed**: lowering an item's target below the quantity already committed is refused.
- **Guest stops attending**: when a guest declines after accepting, or is removed from the event, their commitments are released. Their items stay on the list.
- **Event has started**: once the event's start time has passed, the bring-list is read-only for everyone. It stays visible.
- **Non-attending viewer**: someone who can see the event but isn't attending sees the list with no add, commit, edit or delete controls.
- **Invalid input**: item names must be 1–60 characters after trimming whitespace, and notes at most 60 characters. Quantities must be whole numbers from 1 to 999.
- **Duplicate names**: a duplicate item name in the same event is allowed, but the user is warned before creating it.
- **Failures**: if the list can't load or a change fails (e.g. offline), the user sees an understandable error message, and the list keeps showing its last known state.
- **Organiser leaves**: the organiser can never be removed from their own event, so they always have rights over the list.

## Requirements *(mandatory)*

### Functional Requirements

**Viewing**

- **FR-001**: Every event MUST have a bring-list, shown on the event's detail view, that is visible to anyone allowed to see the event.
- **FR-002**: For each item, the list MUST show its name, its note (if any), how much is committed against the target ("X / Y"), whether it is covered or still needed, and each contributor with their committed amount.
- **FR-003**: The list MUST show still-needed items before covered ones, so a viewer can tell what's missing at a glance.
- **FR-004**: An event with no items MUST show an empty state.

**Who may act**

- **FR-005**: Only attendees MAY add items, commit, or change or withdraw their own commitments. Attendees are the event organiser plus guests whose invitation is accepted.
- **FR-006**: Only an item's author or the event organiser MAY edit or delete that item.
- **FR-007**: A user MUST only be able to change or withdraw their own commitments.
- **FR-008**: Every permission rule in this list MUST be enforced by the system itself, not only by hiding controls. A forbidden request must be refused even if it bypasses the interface.

**Items**

- **FR-009**: Attendees MUST be able to add an item with a name (1–60 characters, trimmed), a target quantity (whole number 1–999, default 1) and an optional note (≤ 60 characters).
- **FR-010**: The system MUST warn, without blocking, when an item name duplicates an existing item in the same event (case-insensitive).
- **FR-011**: The author or organiser MUST be able to edit an item's name, target quantity and note. A new target lower than the quantity already committed MUST be refused.
- **FR-012**: The author or organiser MUST be able to delete an item after confirming. Deleting it removes all its commitments.

**Commitments**

- **FR-013**: An attendee MUST be able to commit a whole-number quantity of at least 1 to an item that is not fully covered.
- **FR-014**: Each attendee MUST have at most one commitment per item. Committing again changes the existing one.
- **FR-015**: The total committed to an item MUST never exceed its target quantity, even when commitments arrive simultaneously. A refused commitment MUST tell the user how much is still needed.
- **FR-016**: A contributor MUST be able to change their commitment (within the remaining quantity plus their own share) or withdraw it.

**Lifecycle**

- **FR-017**: When a guest stops attending (declines or is removed), the system MUST release their commitments. Items they added MUST stay.
- **FR-018**: Once the event's start time has passed, the bring-list MUST become read-only for everyone.
- **FR-019**: Deleting an event MUST delete its bring-list.

**Freshness & errors**

- **FR-020**: Changes made by others MUST show up for a viewer with the event open within 5 seconds, without a manual refresh.
- **FR-021**: Load and save failures MUST show an understandable message. A failed change MUST leave the displayed list unchanged.

### Key Entities

- **Bring item**: something an event needs. It belongs to one event, has a name, a target quantity, an optional note, and the person who added it (its author). Whether it is covered comes from its commitments.
- **Commitment**: one attendee's promise to bring a quantity of one bring item. It belongs to one item and one person, with at most one per person per item.
- **Attendee** (existing concept): the event organiser, or a guest whose invitation to the event is accepted.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: An attendee can add an item to an event's bring-list in under 20 seconds.
- **SC-002**: An attendee can commit to an item in 3 taps or fewer from the event's detail view.
- **SC-003**: Within 5 seconds of a change, every viewer with the event open sees it.
- **SC-004**: In acceptance testing, 100% of attempts to over-commit, act without permission or edit after the event starts are refused.
- **SC-005**: In a usability check, 9 out of 10 testers can say what is still missing for an event within 5 seconds of opening the event.

## Assumptions

- The bring-list lives on the existing event detail view. No separate screen or tab is added.
- "Can see the event" follows the app's existing event visibility rules, with nothing new defined here.
- Quantities are counts. Units are free text in the note and aren't converted.
- Out of scope for this version: notifications and reminders, costs or splitting expenses, item categories or templates, suggesting items, reordering items by hand, and comments on items.
- A guest whose invitation is still pending (no answer yet) can view the list but can't act until they accept.
- Items and commitments are kept for as long as the event exists.
