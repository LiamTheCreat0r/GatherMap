-- Polls and GIFs in conversations (issue #23).
--
--   * `message.kind` says what a message is: `text` (the default, every
--     existing row), `gif` (a GIPHY URL in `message.image`, no text) or `poll`
--     (the question in `message.content`, the rest in `poll`).
--   * A poll is one `poll` row per poll message, its `poll_option`s (2 to 10)
--     and one `poll_vote` per chosen option and voter. Its author decides at
--     creation whether a person may pick one option or several; everyone may
--     change their answer until the author closes the poll.
--   * Clients never write the poll tables: `create_poll`, `vote_poll` and
--     `close_poll` (security definer) check the rules and raise `P0001` keys
--     (`poll_*`) the app turns into French messages. Every vote and the
--     closing touch `poll.updated_at`, so a conversation only follows `poll`
--     (filtered on its chat) to see counts change.
--   * `chat_summaries` previews a GIF as « GIF » and a poll as « 📊 question ».
--
-- Safe to re-run.

-- -----------------------------------------------------------------------------
-- 1. message.kind
-- -----------------------------------------------------------------------------
alter table public.message
  add column if not exists kind text not null default 'text';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'message_kind_shape') then
    alter table public.message
      add constraint message_kind_shape
      check (
        (kind = 'text' and image is null)
        or (
          kind = 'gif'
          and content is null
          and image ~ '^https://(media[0-9]*|i)\.giphy\.com/'
          and char_length(image) <= 500
        )
        or (kind = 'poll' and image is null and content is not null)
      ) not valid;
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Tables
-- -----------------------------------------------------------------------------
create table if not exists public.poll (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null unique
    references public.message (id) on delete cascade,
  chat_id uuid not null references public.chat (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  question text not null
    constraint poll_question_length
    check (char_length(btrim(question)) between 1 and 200),
  allows_multiple boolean not null default false,
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists poll_chat_id_idx on public.poll (chat_id);

create table if not exists public.poll_option (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.poll (id) on delete cascade,
  chat_id uuid not null references public.chat (id) on delete cascade,
  position smallint not null,
  label text not null
    constraint poll_option_label_length
    check (char_length(btrim(label)) between 1 and 80),
  unique (poll_id, position)
);

create index if not exists poll_option_chat_id_idx on public.poll_option (chat_id);

create table if not exists public.poll_vote (
  option_id uuid not null references public.poll_option (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  poll_id uuid not null references public.poll (id) on delete cascade,
  chat_id uuid not null references public.chat (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (option_id, user_id)
);

create index if not exists poll_vote_chat_id_idx on public.poll_vote (chat_id);
create index if not exists poll_vote_poll_user_idx on public.poll_vote (poll_id, user_id);

comment on table public.poll is
  'A poll posted in a chat; written only through create_poll / vote_poll / close_poll.';

-- -----------------------------------------------------------------------------
-- 3. Row level security: participants read, nobody writes directly
-- -----------------------------------------------------------------------------
alter table public.poll enable row level security;
alter table public.poll_option enable row level security;
alter table public.poll_vote enable row level security;

drop policy if exists poll_select_participant on public.poll;
create policy poll_select_participant on public.poll
  for select to authenticated
  using (public.is_chat_participant(chat_id));

drop policy if exists poll_option_select_participant on public.poll_option;
create policy poll_option_select_participant on public.poll_option
  for select to authenticated
  using (public.is_chat_participant(chat_id));

drop policy if exists poll_vote_select_participant on public.poll_vote;
create policy poll_vote_select_participant on public.poll_vote
  for select to authenticated
  using (public.is_chat_participant(chat_id));

-- -----------------------------------------------------------------------------
-- 4. create_poll(target_chat, question, options, allows_multiple)
-- -----------------------------------------------------------------------------
-- Posts the poll message and its poll in one transaction, so a conversation
-- that receives the message can read the poll at once. Returns the poll id.
create or replace function public.create_poll(
  target_chat uuid,
  question text,
  options text[],
  allows_multiple boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  cleaned text[];
  new_message uuid;
  new_poll uuid;
begin
  if me is null or not public.is_chat_participant(target_chat) then
    raise exception 'poll_not_participant' using errcode = 'P0001';
  end if;

  question := btrim(coalesce(question, ''));
  if char_length(question) not between 1 and 200 then
    raise exception 'poll_invalid_question' using errcode = 'P0001';
  end if;

  select coalesce(array_agg(btrim(o) order by n), '{}')
  into cleaned
  from unnest(coalesce(options, '{}')) with ordinality as t (o, n)
  where btrim(coalesce(o, '')) <> '';

  if cardinality(cleaned) not between 2 and 10 then
    raise exception 'poll_invalid_options' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(cleaned) o where char_length(o) > 80)
    or (select count(distinct lower(o)) from unnest(cleaned) o) <> cardinality(cleaned)
  then
    raise exception 'poll_invalid_options' using errcode = 'P0001';
  end if;

  insert into public.message (chat_id, sender_id, content, kind)
  values (target_chat, me, question, 'poll')
  returning id into new_message;

  insert into public.poll (message_id, chat_id, author_id, question, allows_multiple)
  values (new_message, target_chat, me, question, coalesce(allows_multiple, false))
  returning id into new_poll;

  insert into public.poll_option (poll_id, chat_id, position, label)
  select new_poll, target_chat, (n - 1)::smallint, o
  from unnest(cleaned) with ordinality as t (o, n);

  return new_poll;
end;
$$;

revoke all on function public.create_poll(uuid, text, text[], boolean) from public, anon;
grant execute on function public.create_poll(uuid, text, text[], boolean) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. vote_poll(target_poll, choices): replaces the caller's answer
-- -----------------------------------------------------------------------------
-- An empty array withdraws the answer.
create or replace function public.vote_poll(target_poll uuid, choices uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  target public.poll%rowtype;
  picked uuid[];
begin
  select * into target from public.poll where id = target_poll for update;
  if not found or me is null or not public.is_chat_participant(target.chat_id) then
    raise exception 'poll_not_participant' using errcode = 'P0001';
  end if;
  if target.closed_at is not null then
    raise exception 'poll_closed' using errcode = 'P0001';
  end if;

  select coalesce(array_agg(distinct c), '{}')
  into picked
  from unnest(coalesce(choices, '{}')) c
  where c is not null;

  if not target.allows_multiple and cardinality(picked) > 1 then
    raise exception 'poll_single_choice' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from unnest(picked) c
    where not exists (
      select 1 from public.poll_option o where o.id = c and o.poll_id = target.id
    )
  ) then
    raise exception 'poll_invalid_choice' using errcode = 'P0001';
  end if;

  delete from public.poll_vote where poll_id = target.id and user_id = me;

  insert into public.poll_vote (option_id, user_id, poll_id, chat_id)
  select c, me, target.id, target.chat_id from unnest(picked) c;

  update public.poll set updated_at = now() where id = target.id;
end;
$$;

revoke all on function public.vote_poll(uuid, uuid[]) from public, anon;
grant execute on function public.vote_poll(uuid, uuid[]) to authenticated;

-- -----------------------------------------------------------------------------
-- 6. close_poll(target_poll): the author stops the votes
-- -----------------------------------------------------------------------------
create or replace function public.close_poll(target_poll uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  target public.poll%rowtype;
begin
  select * into target from public.poll where id = target_poll for update;
  if not found or me is null or not public.is_chat_participant(target.chat_id) then
    raise exception 'poll_not_participant' using errcode = 'P0001';
  end if;
  if target.author_id <> me then
    raise exception 'poll_not_author' using errcode = 'P0001';
  end if;
  if target.closed_at is null then
    update public.poll
    set closed_at = now(), updated_at = now()
    where id = target.id;
  end if;
end;
$$;

revoke all on function public.close_poll(uuid) from public, anon;
grant execute on function public.close_poll(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 7. chat_summaries: previews for GIFs and polls
-- -----------------------------------------------------------------------------
-- Same function as in 20261211090000_circles_and_chat.sql, but the last
-- message reads « GIF » or « 📊 question » instead of its raw content.
create or replace function public.chat_summaries(event_since timestamptz default null)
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
    case lm.kind
      when 'gif' then 'GIF'
      when 'poll' then '📊 ' || lm.content
      else lm.content
    end,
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
    select m.content, m.kind, m.sender_id, m.created_at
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
-- 8. Realtime: an open conversation follows its polls
-- -----------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
    and not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'poll'
    )
  then
    alter publication supabase_realtime add table public.poll;
  end if;
end;
$$;
