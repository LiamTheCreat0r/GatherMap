-- =============================================================================
-- Blocking: one row per pair, and a block ends the friendship
-- =============================================================================
-- `blocked_user (blocker_id, blocked_id)` already existed with owner-only RLS
-- (20261019090000_profiles_and_rls.sql) and already stopped the blocked person
-- from sending a request (`is_blocked_by`, 20261206190000_friend_requests.sql).
-- This migration:
--
--   * keeps one row per (blocker, blocked) and refuses blocking oneself;
--   * deletes the `friend` row between the two when a block is inserted —
--     pending or accepted — which also deletes their direct-message chat
--     (`chat.friendship_id` cascades, 20261211090000_circles_and_chat.sql).
--
-- Unblocking (deleting the row) restores nothing: they are no longer friends
-- and either can send a new request.
--
-- Safe to re-run.

delete from public.blocked_user b
using public.blocked_user older
where b.blocker_id = older.blocker_id
  and b.blocked_id = older.blocked_id
  and (b.blocked_at, b.id) > (older.blocked_at, older.id);

create unique index if not exists blocked_user_pair_unique
  on public.blocked_user (blocker_id, blocked_id);

delete from public.blocked_user where blocker_id = blocked_id;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'blocked_user_not_self') then
    alter table public.blocked_user
      add constraint blocked_user_not_self
      check (blocker_id <> blocked_id);
  end if;
end;
$$;

-- SECURITY DEFINER for symmetry with the other triggers; the blocker could
-- delete the row through RLS anyway (either side of a friendship may).
create or replace function public.end_friendship_on_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.friend f
  where (f.user_id_1 = new.blocker_id and f.user_id_2 = new.blocked_id)
     or (f.user_id_1 = new.blocked_id and f.user_id_2 = new.blocker_id);
  return new;
end;
$$;

drop trigger if exists on_user_blocked on public.blocked_user;
create trigger on_user_blocked
  after insert on public.blocked_user
  for each row execute function public.end_friendship_on_block();

-- Existing blocks: end the friendships they should already have ended.
delete from public.friend f
using public.blocked_user b
where (f.user_id_1 = b.blocker_id and f.user_id_2 = b.blocked_id)
   or (f.user_id_1 = b.blocked_id and f.user_id_2 = b.blocker_id);
