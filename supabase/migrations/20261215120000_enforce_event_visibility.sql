-- =============================================================================
-- Enforce invitation-only event visibility
-- =============================================================================
-- An event is visible only to its owner, the people invited to it
-- (`event_invitation`), and members of a circle it is shared with
-- (`event_circle`). No public events exist.
--
-- Earlier migrations created the visibility policy by name, but a database
-- that predates them (or was changed from the dashboard) can still carry a
-- more permissive SELECT policy. Postgres ORs permissive policies together,
-- so one stale "public read" policy is enough to leak every event. This
-- migration drops every policy on the event tables except the canonical set
-- below, then recreates those policies from scratch.
--
-- Safe to re-run.

-- -----------------------------------------------------------------------------
-- 1. Helpers (SECURITY DEFINER to avoid policy recursion)
-- -----------------------------------------------------------------------------
create or replace function public.is_event_owner(target_event uuid)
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
      and e.owner_id = (select auth.uid())
  );
$$;

create or replace function public.is_event_invited(target_event uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.event_invitation i
    where i.event_id = target_event
      and i.user_id = (select auth.uid())
  );
$$;

create or replace function public.is_event_circle_member(target_event uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.event_circle ec
    join public.circle c on c.id = ec.circle_id
    where ec.event_id = target_event
      and (
        c.owner_id = (select auth.uid())
        or exists (
          select 1
          from public.circle_member m
          where m.circle_id = c.id
            and m.user_id = (select auth.uid())
        )
      )
  );
$$;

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
-- 2. Drop every policy on the event tables, including stale permissive ones
-- -----------------------------------------------------------------------------
do $$
declare
  target record;
begin
  for target in
    select tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and tablename in ('event', 'event_invitation', 'event_circle')
  loop
    execute format(
      'drop policy if exists %I on public.%I',
      target.policyname,
      target.tablename
    );
  end loop;
end;
$$;

alter table public.event enable row level security;
alter table public.event_invitation enable row level security;
alter table public.event_circle enable row level security;

-- -----------------------------------------------------------------------------
-- 3. Canonical policies
-- -----------------------------------------------------------------------------

-- event: owner, invitee, or member of a circle the event is shared with.
create policy event_select_visible on public.event
  for select to authenticated
  using (
    owner_id = (select auth.uid())
    or public.is_event_invited(id)
    or public.is_event_circle_member(id)
  );

create policy event_insert_own on public.event
  for insert to authenticated
  with check (owner_id = (select auth.uid()));

create policy event_update_own on public.event
  for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create policy event_delete_own on public.event
  for delete to authenticated
  using (owner_id = (select auth.uid()));

-- event_invitation: the organiser manages the guest list; a guest sees and
-- answers their own invitation, and only the `accepted` column.
create policy event_invitation_select on public.event_invitation
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_event_owner(event_id));

create policy event_invitation_insert on public.event_invitation
  for insert to authenticated
  with check (public.is_event_owner(event_id));

create policy event_invitation_update on public.event_invitation
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy event_invitation_delete on public.event_invitation
  for delete to authenticated
  using (user_id = (select auth.uid()) or public.is_event_owner(event_id));

-- event_circle: the organiser shares their event with circles they own or
-- belong to, and can unshare it. The circle's people can see the link.
create policy event_circle_select on public.event_circle
  for select to authenticated
  using (
    public.is_event_owner(event_id)
    or public.is_circle_owner(circle_id)
    or public.is_circle_member(circle_id)
  );

create policy event_circle_insert on public.event_circle
  for insert to authenticated
  with check (
    public.is_event_owner(event_id)
    and (
      public.is_circle_owner(circle_id) or public.is_circle_member(circle_id)
    )
  );

create policy event_circle_delete on public.event_circle
  for delete to authenticated
  using (public.is_event_owner(event_id));
