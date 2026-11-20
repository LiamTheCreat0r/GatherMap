-- =============================================================================
-- Event bring-list ("qui ramène quoi ?") — issue #69
-- =============================================================================
-- Two tables: the items an event needs, and who commits to bring how much of
-- each. Every rule the client shows is enforced here as well:
--
--   * RLS decides who sees the list (anyone who can see the event) and who
--     writes it (attendees = owner + accepted guests, before the event starts).
--   * Triggers enforce what RLS cannot: the committed total never exceeds an
--     item's target (row lock on the item serialises concurrent commitments),
--     a target is never lowered below what is committed, and a guest who
--     stops attending loses their commitments.
--
-- Error keys raised as P0001 (the client maps them to messages):
--   bring_over_commit              DETAIL = how much this user may still commit
--   bring_target_below_committed   DETAIL = quantity already committed
--   bring_event_started
--
-- Non-destructive and safe to re-run. Apply with `supabase db push` (linked
-- project) or `supabase db reset` (local), then regenerate lib/models/.

-- -----------------------------------------------------------------------------
-- 1. Tables
-- -----------------------------------------------------------------------------

create table if not exists public.event_bring_item (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.event (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  name text not null
    check (char_length(btrim(name)) between 1 and 60),
  quantity integer not null default 1
    check (quantity between 1 and 999),
  note text
    check (note is null or char_length(note) <= 60),
  created_at timestamptz not null default now()
);

comment on table public.event_bring_item is
  'Something an event needs; part of the event bring-list (issue #69).';

create index if not exists event_bring_item_event_idx
  on public.event_bring_item (event_id, created_at);

create table if not exists public.event_bring_commitment (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.event_bring_item (id) on delete cascade,
  -- Copied from the item by bring_commitment_guard; never trusted from the
  -- client. Lets realtime filter both tables on event_id.
  event_id uuid not null references public.event (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  quantity integer not null
    check (quantity between 1 and 999),
  created_at timestamptz not null default now(),
  unique (item_id, user_id)
);

comment on table public.event_bring_commitment is
  'One attendee''s promise to bring a quantity of one bring item.';

create index if not exists event_bring_commitment_event_idx
  on public.event_bring_commitment (event_id);

-- -----------------------------------------------------------------------------
-- 2. Helpers (SECURITY DEFINER to avoid policy recursion, as in
--    20261019090000_profiles_and_rls.sql)
-- -----------------------------------------------------------------------------

-- Same rule as the event_select_visible policy on public.event (last set in
-- 20261206180000_circle_names_and_event_circles.sql): public, owned, invited,
-- or shared with one of the viewer's circles. Keep the two in step.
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
        e.is_public
        or e.owner_id = (select auth.uid())
        or public.is_event_invited(e.id)
        or public.is_event_circle_member(e.id)
      )
  );
$$;

create or replace function public.is_event_attendee(target_event uuid)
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
        or exists (
          select 1
          from public.event_invitation i
          where i.event_id = e.id
            and i.user_id = (select auth.uid())
            and i.accepted is true
        )
      )
  );
$$;

create or replace function public.is_event_open(target_event uuid)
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
      and e.scheduled_at > now()
  );
$$;

-- -----------------------------------------------------------------------------
-- 3. Triggers
-- -----------------------------------------------------------------------------

-- Items: keep ownership columns fixed, never drop the target below what is
-- already committed.
create or replace function public.bring_item_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  committed integer;
begin
  new.event_id := old.event_id;
  new.author_id := old.author_id;
  new.created_at := old.created_at;

  if new.quantity < old.quantity then
    select coalesce(sum(c.quantity), 0)
      into committed
      from public.event_bring_commitment c
      where c.item_id = new.id;

    if new.quantity < committed then
      raise exception using
        errcode = 'P0001',
        message = 'bring_target_below_committed',
        detail = committed::text;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists bring_item_guard on public.event_bring_item;
create trigger bring_item_guard
  before update on public.event_bring_item
  for each row execute function public.bring_item_guard();

-- Commitments: derive event_id from the item, lock the item so concurrent
-- commitments are serialised, and refuse anything beyond the remainder.
create or replace function public.bring_commitment_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  item_event uuid;
  target integer;
  others integer;
begin
  if tg_op = 'UPDATE' then
    new.item_id := old.item_id;
    new.user_id := old.user_id;
    new.created_at := old.created_at;
  end if;

  select i.event_id, i.quantity
    into item_event, target
    from public.event_bring_item i
    where i.id = new.item_id
    for update;

  if item_event is null then
    raise exception using
      errcode = 'P0001',
      message = 'bring_item_missing';
  end if;

  new.event_id := item_event;

  if not exists (
    select 1 from public.event e
    where e.id = item_event and e.scheduled_at > now()
  ) then
    raise exception using
      errcode = 'P0001',
      message = 'bring_event_started';
  end if;

  select coalesce(sum(c.quantity), 0)
    into others
    from public.event_bring_commitment c
    where c.item_id = new.item_id
      and c.user_id <> new.user_id;

  if new.quantity > target - others then
    raise exception using
      errcode = 'P0001',
      message = 'bring_over_commit',
      detail = greatest(target - others, 0)::text;
  end if;

  return new;
end;
$$;

drop trigger if exists bring_commitment_guard on public.event_bring_commitment;
create trigger bring_commitment_guard
  before insert or update on public.event_bring_commitment
  for each row execute function public.bring_commitment_guard();

-- Invitations: a guest who stops attending (accepted true -> anything else,
-- or invitation removed) releases their commitments. Their items stay.
create or replace function public.release_bring_commitments()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.accepted is true
     and (tg_op = 'DELETE' or new.accepted is distinct from true) then
    delete from public.event_bring_commitment c
      where c.event_id = old.event_id
        and c.user_id = old.user_id;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists release_bring_commitments on public.event_invitation;
create trigger release_bring_commitments
  after update of accepted or delete on public.event_invitation
  for each row execute function public.release_bring_commitments();

-- -----------------------------------------------------------------------------
-- 4. Row level security
-- -----------------------------------------------------------------------------

alter table public.event_bring_item enable row level security;
alter table public.event_bring_commitment enable row level security;

-- event_bring_item: visible with the event; attendees add (as themselves);
-- the author or the organiser edit and delete; frozen once the event starts.
drop policy if exists event_bring_item_select on public.event_bring_item;
create policy event_bring_item_select on public.event_bring_item
  for select to authenticated
  using (public.can_view_event(event_id));

drop policy if exists event_bring_item_insert on public.event_bring_item;
create policy event_bring_item_insert on public.event_bring_item
  for insert to authenticated
  with check (
    author_id = (select auth.uid())
    and public.is_event_attendee(event_id)
    and public.is_event_open(event_id)
  );

drop policy if exists event_bring_item_update on public.event_bring_item;
create policy event_bring_item_update on public.event_bring_item
  for update to authenticated
  using (
    (author_id = (select auth.uid()) or public.is_event_owner(event_id))
    and public.is_event_open(event_id)
  )
  with check (
    (author_id = (select auth.uid()) or public.is_event_owner(event_id))
    and public.is_event_open(event_id)
  );

drop policy if exists event_bring_item_delete on public.event_bring_item;
create policy event_bring_item_delete on public.event_bring_item
  for delete to authenticated
  using (
    (author_id = (select auth.uid()) or public.is_event_owner(event_id))
    and public.is_event_open(event_id)
  );

-- event_bring_commitment: visible with the event; attendees manage only their
-- own commitment, before the event starts.
drop policy if exists event_bring_commitment_select on public.event_bring_commitment;
create policy event_bring_commitment_select on public.event_bring_commitment
  for select to authenticated
  using (public.can_view_event(event_id));

drop policy if exists event_bring_commitment_insert on public.event_bring_commitment;
create policy event_bring_commitment_insert on public.event_bring_commitment
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and public.is_event_attendee(event_id)
    and public.is_event_open(event_id)
  );

drop policy if exists event_bring_commitment_update on public.event_bring_commitment;
create policy event_bring_commitment_update on public.event_bring_commitment
  for update to authenticated
  using (
    user_id = (select auth.uid())
    and public.is_event_attendee(event_id)
    and public.is_event_open(event_id)
  )
  with check (
    user_id = (select auth.uid())
    and public.is_event_attendee(event_id)
    and public.is_event_open(event_id)
  );

drop policy if exists event_bring_commitment_delete on public.event_bring_commitment;
create policy event_bring_commitment_delete on public.event_bring_commitment
  for delete to authenticated
  using (
    user_id = (select auth.uid())
    and public.is_event_attendee(event_id)
    and public.is_event_open(event_id)
  );

-- -----------------------------------------------------------------------------
-- 5. Realtime
-- -----------------------------------------------------------------------------

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'event_bring_item'
    ) then
      alter publication supabase_realtime add table public.event_bring_item;
    end if;

    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'event_bring_commitment'
    ) then
      alter publication supabase_realtime add table public.event_bring_commitment;
    end if;
  end if;
end;
$$;
