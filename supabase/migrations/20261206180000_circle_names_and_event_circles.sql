-- =============================================================================
-- Circle names, and events shared with whole circles
-- =============================================================================
-- After creating an event, the organiser invites friends one by one (an
-- event_invitation row each, as before) and/or whole circles. Sharing with a
-- circle is a live link, not a copy of its roster: everyone in the circle sees
-- the event, including people who join it later, and someone who leaves the
-- circle stops seeing it.
--
-- Apply with `supabase db push`, then regenerate lib/models/ with Supadart so
-- `Circle.name` and the `EventCircle` row class exist.

-- -----------------------------------------------------------------------------
-- 1. Circles get a display name
-- -----------------------------------------------------------------------------
-- Not null with an empty default so existing circles stay valid; the app shows
-- an unnamed circle by its members' names instead.
alter table public.circle
  add column if not exists name text not null default '';

-- -----------------------------------------------------------------------------
-- 2. event_circle: an event shared with a circle
-- -----------------------------------------------------------------------------
create table if not exists public.event_circle (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  event_id uuid not null references public.event (id) on delete cascade,
  circle_id uuid not null references public.circle (id) on delete cascade,
  unique (event_id, circle_id)
);

comment on table public.event_circle is
  'An event shared with a circle: every current member of the circle, and its '
  'owner, can see the event.';

create index if not exists event_circle_circle_id_idx
  on public.event_circle (circle_id);

-- -----------------------------------------------------------------------------
-- 3. Membership helper
-- -----------------------------------------------------------------------------
-- SECURITY DEFINER for the same reason as the helpers in
-- 20261019090000_profiles_and_rls.sql: the event policy below reads
-- event_circle and circle_member, whose own policies read back into event
-- ownership, and a plain subquery would recurse.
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

-- -----------------------------------------------------------------------------
-- 4. Row level security
-- -----------------------------------------------------------------------------

-- event: add "shared with one of my circles" to who can see an event.
drop policy if exists event_select_visible on public.event;
create policy event_select_visible on public.event
  for select to authenticated
  using (
    is_public
    or owner_id = (select auth.uid())
    or public.is_event_invited(id)
    or public.is_event_circle_member(id)
  );

-- event_circle: the organiser shares their event with circles they own or
-- belong to, and can unshare it. The circle's people can see the link.
alter table public.event_circle enable row level security;

drop policy if exists event_circle_select on public.event_circle;
create policy event_circle_select on public.event_circle
  for select to authenticated
  using (
    public.is_event_owner(event_id)
    or public.is_circle_owner(circle_id)
    or public.is_circle_member(circle_id)
  );

drop policy if exists event_circle_insert on public.event_circle;
create policy event_circle_insert on public.event_circle
  for insert to authenticated
  with check (
    public.is_event_owner(event_id)
    and (
      public.is_circle_owner(circle_id) or public.is_circle_member(circle_id)
    )
  );

drop policy if exists event_circle_delete on public.event_circle;
create policy event_circle_delete on public.event_circle
  for delete to authenticated
  using (public.is_event_owner(event_id));

-- circle_member: the circle's owner can also read its roster. Until now only
-- members could, so an owner who is not a member of their own circle could
-- not list it (the invite page shows an unnamed circle by its members).
drop policy if exists circle_member_select on public.circle_member;
create policy circle_member_select on public.circle_member
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or public.is_circle_member(circle_id)
    or public.is_circle_owner(circle_id)
  );
