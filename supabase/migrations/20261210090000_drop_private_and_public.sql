-- =============================================================================
-- Drop private profiles and public events
-- =============================================================================
-- The app no longer offers a private account or a public event: an event is
-- seen by its owner, the people invited to it, and the members of the circles
-- it is shared with — nothing else. Events that were public until now fall
-- back to that rule.
--
-- The visibility rule loses its `is_public` branch in both places that hold
-- it: the event_select_visible policy (last set in
-- 20261206180000_circle_names_and_event_circles.sql) and can_view_event (from
-- 20261207090000_event_bring_list.sql). Both are rewritten before the column
-- goes: the policy would block the drop, and the SQL function body is not
-- dependency-tracked, so it would only fail when called.
--
-- Safe to re-run. Apply with `supabase db push` (linked project) or
-- `supabase db reset` (local), then regenerate lib/models/.

-- -----------------------------------------------------------------------------
-- 1. Visibility without public events
-- -----------------------------------------------------------------------------

drop policy if exists event_select_visible on public.event;
create policy event_select_visible on public.event
  for select to authenticated
  using (
    owner_id = (select auth.uid())
    or public.is_event_invited(id)
    or public.is_event_circle_member(id)
  );

-- Same rule as the event_select_visible policy above. Keep the two in step.
create or replace function public.can_view_event(target_event uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.event e
    where e.id = target_event
      and (
        e.owner_id = (select auth.uid())
        or public.is_event_invited(e.id)
        or public.is_event_circle_member(e.id)
      )
  );
$$;

-- -----------------------------------------------------------------------------
-- 2. Columns
-- -----------------------------------------------------------------------------

alter table public.event drop column if exists is_public;
alter table public.profiles drop column if exists private_account;
