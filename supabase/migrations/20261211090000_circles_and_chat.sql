-- =============================================================================
-- Circles and chat
-- =============================================================================
-- Turns the `chat` / `message` tables into working conversations:
--
--   * a chat belongs to exactly one thing: an event, a circle, or an accepted
--     friendship (direct messages). `chat.friend_id` held a single person, so
--     a direct message could never name both sides; it is replaced by
--     `chat.friendship_id`, and deleting the friendship (unfriend) deletes
--     the conversation with it.
--   * chats are created by triggers, never by clients: one per circle, one
--     per event, one per accepted friendship. Unique indexes make that "one".
--   * a circle's owner is a member of their own circle, so every "is member"
--     rule (chat, events shared with the circle) covers them too.
--   * only the owner adds people to a circle, and only their accepted friends.
--     The owner can remove anyone else, members can leave, the owner can only
--     delete the circle.
--   * who can read and write an event's chat is who can see the event
--     (`can_view_event`), circle-shared members included.
--   * `chat_read` keeps, per person and chat, when they last read it; the
--     unread badges of the Messages list count the messages after that.
--   * `chat_summaries(event_since)` returns one row per visible conversation
--     with everything the Messages list shows.
--
-- DEV DATA: the old direct-message chats (`friend_id`) are deleted with their
-- messages, and duplicate circle/event chats are merged into one.
--
-- Safe to re-run. Apply with `supabase db push`, then regenerate lib/models/
-- with Supadart (`Chat` loses `friendId`, gains `friendshipId`; `ChatRead` is
-- new) and run `dart fix --apply lib/models`.

-- -----------------------------------------------------------------------------
-- 1. Column defaults the triggers below rely on
-- -----------------------------------------------------------------------------
-- These tables predate the migrations folder; set the defaults only where
-- they are missing and the column has the expected type.
do $$
declare
  target record;
begin
  for target in
    select *
    from (values
      ('chat', 'id', 'uuid', 'gen_random_uuid()'),
      ('message', 'id', 'uuid', 'gen_random_uuid()'),
      ('message', 'created_at', 'timestamp with time zone', 'now()'),
      ('circle_member', 'id', 'uuid', 'gen_random_uuid()'),
      ('circle_member', 'created_at', 'timestamp with time zone', 'now()')
    ) as wanted (table_name, column_name, data_type, default_value)
  loop
    if exists (
      select 1
      from information_schema.columns c
      where c.table_schema = 'public'
        and c.table_name = target.table_name
        and c.column_name = target.column_name
        and c.data_type = target.data_type
        and c.column_default is null
    ) then
      execute format(
        'alter table public.%I alter column %I set default %s',
        target.table_name,
        target.column_name,
        target.default_value
      );
    end if;
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Policies and helpers that read chat.friend_id go first
-- -----------------------------------------------------------------------------
-- The column cannot be dropped while a policy references it.
drop policy if exists chat_select_participant on public.chat;
drop policy if exists chat_insert_participant on public.chat;

-- -----------------------------------------------------------------------------
-- 3. Foreign keys that cascade
-- -----------------------------------------------------------------------------
-- Whatever foreign keys these columns had (if any) are replaced by named ones
-- that cascade, so deleting a circle or an event takes its chat, its
-- messages and its members with it.
do $$
declare
  existing record;
begin
  for existing in
    select distinct con.conname, rel.relname
    from pg_constraint con
    join pg_class rel on rel.oid = con.conrelid
    join pg_namespace ns on ns.oid = rel.relnamespace
    join pg_attribute att
      on att.attrelid = con.conrelid and att.attnum = any (con.conkey)
    where ns.nspname = 'public'
      and con.contype = 'f'
      and (
        (rel.relname = 'chat' and att.attname in ('circle_id', 'event_id'))
        or (rel.relname = 'message' and att.attname = 'chat_id')
        or (rel.relname = 'circle_member' and att.attname = 'circle_id')
      )
  loop
    execute format(
      'alter table public.%I drop constraint %I',
      existing.relname,
      existing.conname
    );
  end loop;
end;
$$;

-- Rows pointing at nothing would refuse the constraints. Children first.
delete from public.chat c
where (c.circle_id is not null
       and not exists (select 1 from public.circle ci where ci.id = c.circle_id))
   or (c.event_id is not null
       and not exists (select 1 from public.event e where e.id = c.event_id));

delete from public.message m
where not exists (select 1 from public.chat c where c.id = m.chat_id);

delete from public.circle_member m
where not exists (select 1 from public.circle c where c.id = m.circle_id);

alter table public.chat
  add constraint chat_circle_id_fkey
  foreign key (circle_id) references public.circle (id) on delete cascade;

alter table public.chat
  add constraint chat_event_id_fkey
  foreign key (event_id) references public.event (id) on delete cascade;

alter table public.message
  add constraint message_chat_id_fkey
  foreign key (chat_id) references public.chat (id) on delete cascade;

alter table public.circle_member
  add constraint circle_member_circle_id_fkey
  foreign key (circle_id) references public.circle (id) on delete cascade;

-- -----------------------------------------------------------------------------
-- 4. Direct messages hang off the friendship
-- -----------------------------------------------------------------------------
alter table public.chat
  add column if not exists friendship_id uuid
  references public.friend (id) on delete cascade;

do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'chat'
      and column_name = 'friend_id'
  ) then
    -- A chat with one person in it was never usable. Its messages go with it
    -- (message_chat_id_fkey cascades).
    delete from public.chat where friend_id is not null;
    -- CASCADE: any policy still reading the column (one created on the
    -- hosted project outside these migrations, say) is obsolete with it.
    alter table public.chat drop column friend_id cascade;
  end if;
end;
$$;

-- A chat is attached to exactly one thing.
delete from public.chat
where num_nonnulls(circle_id, event_id, friendship_id) <> 1;

-- Merge duplicate chats of a circle or an event into the oldest id: their
-- messages move over, then the duplicates go.
with ranked as (
  select
    id,
    first_value(id) over (
      partition by circle_id, event_id, friendship_id order by id
    ) as keeper
  from public.chat
)
update public.message m
set chat_id = r.keeper
from ranked r
where m.chat_id = r.id
  and r.id <> r.keeper;

with ranked as (
  select
    id,
    first_value(id) over (
      partition by circle_id, event_id, friendship_id order by id
    ) as keeper
  from public.chat
)
delete from public.chat c
using ranked r
where c.id = r.id
  and r.id <> r.keeper;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'chat_one_target') then
    alter table public.chat
      add constraint chat_one_target
      check (num_nonnulls(circle_id, event_id, friendship_id) = 1);
  end if;
end;
$$;

create unique index if not exists chat_circle_id_unique
  on public.chat (circle_id);
create unique index if not exists chat_event_id_unique
  on public.chat (event_id);
create unique index if not exists chat_friendship_id_unique
  on public.chat (friendship_id);

-- -----------------------------------------------------------------------------
-- 5. Circles: one membership per person, and a name
-- -----------------------------------------------------------------------------
delete from public.circle_member m
using public.circle_member older
where m.circle_id = older.circle_id
  and m.user_id = older.user_id
  and m.id > older.id;

create unique index if not exists circle_member_circle_user_unique
  on public.circle_member (circle_id, user_id);

-- New and renamed circles need a name; circles created before this stay valid
-- (NOT VALID skips the existing rows) and show their members' names instead.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'circle_name_length') then
    alter table public.circle
      add constraint circle_name_length
      check (char_length(btrim(name)) between 1 and 60) not valid;
  end if;
end;
$$;

-- Text messages: 1 to 2000 characters once trimmed. An image-only message
-- (not offered by the app yet) carries no text.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'message_content_length') then
    alter table public.message
      add constraint message_content_length
      check (
        (content is not null and char_length(btrim(content)) between 1 and 2000)
        or (content is null and image is not null)
      ) not valid;
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- 6. Triggers: chats and owner memberships are created server-side
-- -----------------------------------------------------------------------------
-- SECURITY DEFINER so the inserts skip RLS: clients have no insert right on
-- chat, and the owner's own membership is not "adding a friend".

create or replace function public.handle_new_circle()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.circle_member (circle_id, user_id)
  values (new.id, new.owner_id)
  on conflict (circle_id, user_id) do nothing;

  insert into public.chat (circle_id)
  values (new.id)
  on conflict (circle_id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_circle_created on public.circle;
create trigger on_circle_created
  after insert on public.circle
  for each row execute function public.handle_new_circle();

create or replace function public.handle_new_event_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.chat (event_id)
  values (new.id)
  on conflict (event_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_event_created_chat on public.event;
create trigger on_event_created_chat
  after insert on public.event
  for each row execute function public.handle_new_event_chat();

create or replace function public.handle_friendship_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.chat (friendship_id)
  values (new.id)
  on conflict (friendship_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_friendship_accepted_chat on public.friend;
create trigger on_friendship_accepted_chat
  after insert or update of status on public.friend
  for each row
  when (new.status = 'accepted')
  execute function public.handle_friendship_chat();

-- Backfill what the triggers would have created.
insert into public.circle_member (circle_id, user_id)
select c.id, c.owner_id
from public.circle c
on conflict (circle_id, user_id) do nothing;

insert into public.chat (circle_id)
select id from public.circle
on conflict (circle_id) do nothing;

insert into public.chat (event_id)
select id from public.event
on conflict (event_id) do nothing;

insert into public.chat (friendship_id)
select id from public.friend where status = 'accepted'
on conflict (friendship_id) do nothing;

-- -----------------------------------------------------------------------------
-- 7. Membership helpers
-- -----------------------------------------------------------------------------
-- SECURITY DEFINER for the same reason as the helpers in
-- 20261019090000_profiles_and_rls.sql: the policies below would otherwise
-- read tables whose own policies read back, and recurse.

-- True when the signed-in user and [target_user] are friends (accepted).
create or replace function public.is_accepted_friend(target_user uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.friend f
    where f.status = 'accepted'
      and (
        (f.user_id_1 = (select auth.uid()) and f.user_id_2 = target_user)
        or (f.user_id_2 = (select auth.uid()) and f.user_id_1 = target_user)
      )
  );
$$;

-- True when the signed-in user is one side of the accepted friendship.
create or replace function public.is_friendship_member(target_friendship uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.friend f
    where f.id = target_friendship
      and f.status = 'accepted'
      and (select auth.uid()) in (f.user_id_1, f.user_id_2)
  );
$$;

-- Who takes part in a chat: the two friends of a direct message, the members
-- of a circle (its owner included, see the trigger above), and everyone who
-- can see an event.
create or replace function public.is_chat_participant(target_chat uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.chat c
    where c.id = target_chat
      and (
        (c.friendship_id is not null
          and public.is_friendship_member(c.friendship_id))
        or (c.circle_id is not null and public.is_circle_member(c.circle_id))
        or (c.event_id is not null and public.can_view_event(c.event_id))
      )
  );
$$;

-- -----------------------------------------------------------------------------
-- 8. Row level security
-- -----------------------------------------------------------------------------

-- chat: participants read it; nobody writes it from the client (triggers do).
create policy chat_select_participant on public.chat
  for select to authenticated
  using (public.is_chat_participant(id));

-- message: a sender may not move their message into another conversation.
drop policy if exists message_update_own on public.message;
create policy message_update_own on public.message
  for update to authenticated
  using (sender_id = (select auth.uid()))
  with check (
    sender_id = (select auth.uid()) and public.is_chat_participant(chat_id)
  );

-- circle_member: the owner adds their accepted friends. Joining a circle on
-- one's own is no longer possible.
drop policy if exists circle_member_insert on public.circle_member;
create policy circle_member_insert on public.circle_member
  for insert to authenticated
  with check (
    public.is_circle_owner(circle_id) and public.is_accepted_friend(user_id)
  );

-- A membership row is never edited: moving it to another circle would be a
-- way in. `user_nickname` is not used by the app.
drop policy if exists circle_member_update on public.circle_member;

-- Members leave; the owner removes anyone but themselves (they delete the
-- circle instead).
drop policy if exists circle_member_delete on public.circle_member;
create policy circle_member_delete on public.circle_member
  for delete to authenticated
  using (
    (user_id = (select auth.uid()) and not public.is_circle_owner(circle_id))
    or (public.is_circle_owner(circle_id) and user_id <> (select auth.uid()))
  );

-- -----------------------------------------------------------------------------
-- 9. chat_read: when each person last read each chat
-- -----------------------------------------------------------------------------
create table if not exists public.chat_read (
  chat_id uuid not null references public.chat (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  last_read_at timestamptz not null default now(),
  primary key (chat_id, user_id)
);

comment on table public.chat_read is
  'When a person last read a chat; messages from others after it are unread.';

alter table public.chat_read enable row level security;

drop policy if exists chat_read_select_own on public.chat_read;
create policy chat_read_select_own on public.chat_read
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists chat_read_insert_own on public.chat_read;
create policy chat_read_insert_own on public.chat_read
  for insert to authenticated
  with check (
    user_id = (select auth.uid()) and public.is_chat_participant(chat_id)
  );

drop policy if exists chat_read_update_own on public.chat_read;
create policy chat_read_update_own on public.chat_read
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- -----------------------------------------------------------------------------
-- 10. The Messages list in one call
-- -----------------------------------------------------------------------------
-- SECURITY INVOKER: every table is read through the caller's RLS, so only
-- their conversations come back. Event chats whose event started before
-- [event_since] are left out (the app passes now - 12 h); pass null for all.
drop function if exists public.chat_summaries(timestamptz);
create function public.chat_summaries(event_since timestamptz default null)
returns table (
  chat_id uuid,
  kind text,
  target_id uuid,
  title text,
  emoji text,
  scheduled_at timestamptz,
  friend_id uuid,
  friend_name text,
  friend_surname text,
  friend_username text,
  member_names text[],
  last_message text,
  last_sender_id uuid,
  last_sender_name text,
  last_message_at timestamptz,
  unread_count integer
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    c.id,
    case
      when c.event_id is not null then 'event'
      when c.circle_id is not null then 'circle'
      else 'friend'
    end,
    coalesce(c.event_id, c.circle_id, c.friendship_id),
    coalesce(e.name, ci.name, ''),
    coalesce(e.emoji_icon, ''),
    e.scheduled_at,
    fp.id,
    fp.name,
    fp.surname,
    fp.username,
    coalesce(members.names, '{}'::text[]),
    lm.content,
    lm.sender_id,
    coalesce(nullif(btrim(sp.name), ''), sp.username),
    lm.created_at,
    coalesce(unread.n, 0)::integer
  from public.chat c
  left join public.event e on e.id = c.event_id
  left join public.circle ci on ci.id = c.circle_id
  left join public.friend f on f.id = c.friendship_id
  left join public.profiles fp
    on fp.id = case
      when f.user_id_1 = (select auth.uid()) then f.user_id_2
      else f.user_id_1
    end
  left join lateral (
    select array_agg(
      coalesce(nullif(btrim(p.name), ''), p.username, 'Membre')
      order by p.name, p.username
    ) as names
    from public.circle_member m
    join public.profiles p on p.id = m.user_id
    where m.circle_id = c.circle_id
      and m.user_id <> (select auth.uid())
  ) members on c.circle_id is not null
  left join lateral (
    select m.content, m.sender_id, m.created_at
    from public.message m
    where m.chat_id = c.id
    order by m.created_at desc
    limit 1
  ) lm on true
  left join public.profiles sp on sp.id = lm.sender_id
  left join public.chat_read r
    on r.chat_id = c.id and r.user_id = (select auth.uid())
  left join lateral (
    select count(*) as n
    from public.message m
    where m.chat_id = c.id
      and m.sender_id <> (select auth.uid())
      and (r.last_read_at is null or m.created_at > r.last_read_at)
  ) unread on true
  where (c.friendship_id is null or f.status = 'accepted')
    and (c.event_id is null or e.id is not null)
    and (c.circle_id is null or ci.id is not null)
    and (
      c.event_id is null
      or event_since is null
      or e.scheduled_at > event_since
    );
$$;

revoke all on function public.chat_summaries(timestamptz) from public, anon;
grant execute on function public.chat_summaries(timestamptz) to authenticated;

-- -----------------------------------------------------------------------------
-- 11. Realtime
-- -----------------------------------------------------------------------------
-- The Messages list refetches its summaries on these, and a conversation
-- streams its messages.
do $$
declare
  table_name text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach table_name in array array['message', 'chat', 'circle_member', 'circle']
    loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = table_name
      ) then
        execute format(
          'alter publication supabase_realtime add table public.%I',
          table_name
        );
      end if;
    end loop;
  end if;
end;
$$;
