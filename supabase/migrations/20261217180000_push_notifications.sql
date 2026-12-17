-- Push notifications (issue #98).
--
-- Supabase decides who is notified and when; Firebase Cloud Messaging only
-- delivers. The flow:
--
--   event_invitation / event_circle / friend change
--     → trigger inserts a public.notification row (one per recipient)
--     → trigger on notification posts it to the `send-push` Edge Function
--       through pg_net (sent only once the transaction commits)
--     → the function sends it to every device_token of the recipient via FCM.
--
-- Clients never write either table: device tokens go through
-- register_device_token / unregister_device_token, notifications are only
-- ever created by the triggers below.
--
-- Sending needs two Vault secrets (see the README, "Push notifications"):
--   push_function_url  https://<project-ref>.supabase.co/functions/v1/send-push
--   push_secret        the same value as the function's PUSH_SECRET secret
-- Without them notifications are still recorded but never sent, so this
-- migration is safe to apply before the Firebase setup is done.

create extension if not exists pg_net;

-- -----------------------------------------------------------------------------
-- 1. Device tokens
-- -----------------------------------------------------------------------------

create table if not exists public.device_token (
  token text primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  platform text not null check (platform in ('android', 'ios', 'web')),
  updated_at timestamptz not null default now()
);

comment on table public.device_token is
  'FCM registration tokens, one row per app install. A token belongs to the '
  'account last signed in on that device.';

create index if not exists device_token_user_id_idx
  on public.device_token (user_id);

alter table public.device_token enable row level security;

drop policy if exists device_token_select_own on public.device_token;
create policy device_token_select_own on public.device_token
  for select to authenticated
  using (user_id = (select auth.uid()));

revoke insert, update, delete on public.device_token from anon, authenticated;

-- SECURITY DEFINER: a token moves to whoever signs in on the device, and the
-- row may still belong to the previous account, which RLS would hide.
create or replace function public.register_device_token(
  target_token text,
  target_platform text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
begin
  if caller is null then
    raise exception 'push_not_signed_in';
  end if;
  if coalesce(length(trim(target_token)), 0) = 0 then
    raise exception 'push_token_missing';
  end if;

  insert into public.device_token (token, user_id, platform, updated_at)
  values (target_token, caller, target_platform, now())
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = excluded.updated_at;
end;
$$;

revoke all on function public.register_device_token(text, text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;

-- Called before signing out, so the device stops receiving the account's
-- notifications. Only the owner's row goes.
create or replace function public.unregister_device_token(target_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.device_token d
  where d.token = target_token
    and d.user_id = (select auth.uid());
$$;

revoke all on function public.unregister_device_token(text) from public, anon;
grant execute on function public.unregister_device_token(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 2. Notifications
-- -----------------------------------------------------------------------------

create table if not exists public.notification (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  recipient_id uuid not null references auth.users (id) on delete cascade,
  sender_id uuid references auth.users (id) on delete set null,
  kind text not null
    check (kind in ('event_invitation', 'friend_request', 'friend_accepted')),
  title text not null,
  body text not null,
  -- String values only: FCM data payloads are string maps. Always carries
  -- `type` (= kind) and `recipient_id`; `event_id` for event invitations.
  data jsonb not null default '{}'::jsonb,
  -- One notification per recipient and subject: being invited directly and
  -- through a circle notifies once.
  dedupe_key text not null,
  sent_at timestamptz
);

comment on table public.notification is
  'Push notifications, created by triggers and sent by the send-push Edge '
  'Function. Clients only read their own.';

create unique index if not exists notification_dedupe
  on public.notification (recipient_id, dedupe_key);

alter table public.notification enable row level security;

drop policy if exists notification_select_own on public.notification;
create policy notification_select_own on public.notification
  for select to authenticated
  using (recipient_id = (select auth.uid()));

revoke insert, update, delete on public.notification from anon, authenticated;

-- How a person is named in a notification: first name, then handle.
create or replace function public.push_display_name(person uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select coalesce(
        nullif(trim(p.name), ''),
        '@' || nullif(trim(p.username), '')
      )
      from public.profiles p
      where p.id = person
    ),
    'Quelqu’un'
  );
$$;

revoke all on function public.push_display_name(uuid) from public, anon, authenticated;

-- The single entry point of the triggers below. Skips notifying oneself and
-- anyone who blocked the sender; a second notification for the same subject
-- is dropped.
create or replace function public.queue_push(
  recipient uuid,
  sender uuid,
  push_kind text,
  push_title text,
  push_body text,
  push_key text,
  extra jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if recipient is null or recipient = sender then
    return;
  end if;

  if sender is not null and exists (
    select 1
    from public.blocked_user b
    where b.blocker_id = recipient
      and b.blocked_id = sender
  ) then
    return;
  end if;

  insert into public.notification
    (recipient_id, sender_id, kind, title, body, data, dedupe_key)
  values (
    recipient,
    sender,
    push_kind,
    push_title,
    push_body,
    extra || jsonb_build_object(
      'type', push_kind,
      'recipient_id', recipient::text
    ),
    push_key
  )
  on conflict (recipient_id, dedupe_key) do nothing;
end;
$$;

revoke all on function public.queue_push(uuid, uuid, text, text, text, text, jsonb)
  from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3. Triggers that create notifications
-- -----------------------------------------------------------------------------

-- An organiser inviting someone. respond_to_event also inserts here (a circle
-- member's first answer), but then the guest is the caller: no notification.
create or replace function public.push_event_invitation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target record;
begin
  if new.user_id = (select auth.uid()) then
    return new;
  end if;

  select e.id, e.owner_id, e.name, e.scheduled_at
    into target
    from public.event e
    where e.id = new.event_id;

  if not found or target.scheduled_at <= now() then
    return new;
  end if;

  perform public.queue_push(
    new.user_id,
    target.owner_id,
    'event_invitation',
    'Nouvelle invitation',
    public.push_display_name(target.owner_id)
      || ' vous invite à « ' || target.name || ' »',
    'event:' || target.id::text,
    jsonb_build_object('event_id', target.id::text)
  );
  return new;
end;
$$;

drop trigger if exists on_event_invitation_push on public.event_invitation;
create trigger on_event_invitation_push
  after insert on public.event_invitation
  for each row execute function public.push_event_invitation();

-- An event shared with a circle: every member but the organiser.
create or replace function public.push_event_circle()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target record;
  member uuid;
begin
  select e.id, e.owner_id, e.name, e.scheduled_at
    into target
    from public.event e
    where e.id = new.event_id;

  if not found or target.scheduled_at <= now() then
    return new;
  end if;

  for member in
    select m.user_id
    from public.circle_member m
    where m.circle_id = new.circle_id
      and m.user_id <> target.owner_id
  loop
    perform public.queue_push(
      member,
      target.owner_id,
      'event_invitation',
      'Nouvelle invitation',
      public.push_display_name(target.owner_id)
        || ' vous invite à « ' || target.name || ' »',
      'event:' || target.id::text,
      jsonb_build_object('event_id', target.id::text)
    );
  end loop;
  return new;
end;
$$;

drop trigger if exists on_event_circle_push on public.event_circle;
create trigger on_event_circle_push
  after insert on public.event_circle
  for each row execute function public.push_event_circle();

-- A friend request (to user_id_2), and its acceptance (back to user_id_1).
create or replace function public.push_friend()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' and new.status = 'pending' then
    perform public.queue_push(
      new.user_id_2,
      new.user_id_1,
      'friend_request',
      'Demande d’ami',
      public.push_display_name(new.user_id_1) || ' veut vous ajouter en ami',
      'friend_request:' || new.id::text
    );
  elsif tg_op = 'UPDATE'
    and new.status = 'accepted'
    and old.status is distinct from 'accepted' then
    perform public.queue_push(
      new.user_id_1,
      new.user_id_2,
      'friend_accepted',
      'Demande acceptée',
      public.push_display_name(new.user_id_2) || ' a accepté votre demande d’ami',
      'friend_accepted:' || new.id::text
    );
  end if;
  return new;
end;
$$;

drop trigger if exists on_friend_push on public.friend;
create trigger on_friend_push
  after insert or update of status on public.friend
  for each row execute function public.push_friend();

-- -----------------------------------------------------------------------------
-- 4. Sending: notification → send-push Edge Function
-- -----------------------------------------------------------------------------

-- Posts the row the way a Database Webhook would ({ type, table, record }),
-- with the shared secret in `x-push-secret`. pg_net queues the request and
-- only sends it once the transaction commits. Any failure here is logged and
-- swallowed: a notification must never block an invitation or a request.
create or replace function public.send_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  function_url text;
  secret text;
begin
  select s.decrypted_secret into function_url
    from vault.decrypted_secrets s
    where s.name = 'push_function_url';
  select s.decrypted_secret into secret
    from vault.decrypted_secrets s
    where s.name = 'push_secret';

  if function_url is null or secret is null then
    raise log 'send_push: Vault secrets push_function_url / push_secret missing';
    return new;
  end if;

  perform net.http_post(
    url := function_url,
    body := jsonb_build_object(
      'type', 'INSERT',
      'table', 'notification',
      'record', to_jsonb(new)
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', secret
    ),
    timeout_milliseconds := 5000
  );
  return new;
exception when others then
  raise log 'send_push failed: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists on_notification_send on public.notification;
create trigger on_notification_send
  after insert on public.notification
  for each row execute function public.send_push();
