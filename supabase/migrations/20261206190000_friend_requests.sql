-- =============================================================================
-- Friend requests: a friendship now starts as a pending request
-- =============================================================================
-- A `friend` row used to be a finished friendship that either side could
-- create alone. It now carries a status and a direction:
--
--   user_id_1  the person who sent the request
--   user_id_2  the person who received it
--   status     'pending' until user_id_2 accepts, then 'accepted'
--
-- Declining, cancelling and unfriending are all a delete of the row.
--
-- Apply locally with `supabase db reset`, or to the linked project with
-- `supabase db push`, then regenerate lib/models/ with `supadart`.

-- -----------------------------------------------------------------------------
-- 1. Status column
-- -----------------------------------------------------------------------------

-- Rows that predate this migration were complete friendships, so they are
-- backfilled as accepted; the default then switches to pending for new rows.
alter table public.friend
  add column if not exists status text not null default 'accepted';

alter table public.friend
  alter column status set default 'pending';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'friend_status_check') then
    alter table public.friend
      add constraint friend_status_check
      check (status in ('pending', 'accepted'));
  end if;

  if not exists (select 1 from pg_constraint where conname = 'friend_not_self') then
    alter table public.friend
      add constraint friend_not_self
      check (user_id_1 <> user_id_2);
  end if;
end
$$;

-- -----------------------------------------------------------------------------
-- 2. One row per pair, whichever direction it was sent in
-- -----------------------------------------------------------------------------

-- Keep the oldest row of any duplicated pair so the index below can be built.
delete from public.friend f
using public.friend older
where least(f.user_id_1, f.user_id_2) = least(older.user_id_1, older.user_id_2)
  and greatest(f.user_id_1, f.user_id_2) = greatest(older.user_id_1, older.user_id_2)
  and (coalesce(f.friends_since, 'epoch'), f.id)
    > (coalesce(older.friends_since, 'epoch'), older.id);

create unique index if not exists friend_pair_unique
  on public.friend ((least(user_id_1, user_id_2)), (greatest(user_id_1, user_id_2)));

-- -----------------------------------------------------------------------------
-- 3. Blocking
-- -----------------------------------------------------------------------------

-- blocked_user rows are only visible to the blocker, so the insert policy
-- cannot see "has this person blocked me?" through RLS. SECURITY DEFINER reads
-- the table directly and only ever answers yes or no.
create or replace function public.is_blocked_by(target_user uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.blocked_user b
    where b.blocker_id = target_user
      and b.blocked_id = (select auth.uid())
  );
$$;

-- -----------------------------------------------------------------------------
-- 4. Row level security
-- -----------------------------------------------------------------------------

-- Select and delete keep their policies from 20261019090000: either side sees
-- the row, and either side can remove it (decline, cancel or unfriend).

-- Only the sender creates the row, and only as a pending request to someone
-- who has not blocked them.
drop policy if exists friend_insert_own on public.friend;
create policy friend_insert_own on public.friend
  for insert to authenticated
  with check (
    user_id_1 = (select auth.uid())
    and status = 'pending'
    and not public.is_blocked_by(user_id_2)
  );

-- Only the receiver answers, and the only answer that is an update is
-- accepting it.
drop policy if exists friend_update_accept on public.friend;
create policy friend_update_accept on public.friend
  for update to authenticated
  using (user_id_2 = (select auth.uid()) and status = 'pending')
  with check (user_id_2 = (select auth.uid()) and status = 'accepted');

-- RLS checks rows, not columns: without this the receiver could rewrite
-- user_id_1 while accepting and pair the sender's slot with someone else.
-- Clients may only ever touch the status.
revoke update on public.friend from anon, authenticated;
grant update (status) on public.friend to authenticated;

-- -----------------------------------------------------------------------------
-- 5. friends_since is the day the request was accepted
-- -----------------------------------------------------------------------------

create or replace function public.stamp_friend_accepted()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'accepted' and old.status is distinct from 'accepted' then
    new.friends_since := now();
  end if;
  return new;
end;
$$;

drop trigger if exists on_friend_accepted on public.friend;
create trigger on_friend_accepted
  before update on public.friend
  for each row execute function public.stamp_friend_accepted();
