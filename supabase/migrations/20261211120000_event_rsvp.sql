-- =============================================================================
-- Event RSVP: guests answer « Je viens » / « Absent »
-- =============================================================================
-- `event_invitation.accepted` is the answer: true = coming, false = not
-- coming, null = no answer yet. The app writes it through one function,
-- `respond_to_event(target_event, attending)`, which:
--
--   * refuses the organiser (they always count as coming),
--   * refuses anyone who cannot see the event (`can_view_event`),
--   * refuses once the event has started (the bring-list freezes then too),
--   * updates the caller's invitation, or creates it for a member of a circle
--     the event is shared with (circle members have no invitation row until
--     they answer, so this is how they join the guest list).
--
-- Failures raise P0001 with a key the app maps to French:
-- `rsvp_not_signed_in`, `rsvp_event_missing`, `rsvp_organizer`,
-- `rsvp_not_invited`, `rsvp_event_started`.
--
-- Answering « Absent » after « Je viens » releases the guest's bring-list
-- commitments (`release_bring_commitments`, 20261207090000_event_bring_list.sql).
--
-- It also closes two gaps in the original event_invitation policies
-- (20261019090000_profiles_and_rls.sql): anyone could insert an invitation for
-- themselves into any event whose id they knew (and so see it), and a guest
-- could update every column of their row, moving it to another event.
--
-- Safe to re-run.

-- -----------------------------------------------------------------------------
-- 1. One invitation per person and event
-- -----------------------------------------------------------------------------
-- Keep the oldest row of any duplicate, preferring one that holds an answer.
delete from public.event_invitation i
using public.event_invitation keeper
where i.event_id = keeper.event_id
  and i.user_id = keeper.user_id
  and i.id <> keeper.id
  and (
    (keeper.accepted is not null and i.accepted is null)
    or (
      (keeper.accepted is null) = (i.accepted is null)
      and (keeper.created_at, keeper.id) < (i.created_at, i.id)
    )
  );

create unique index if not exists event_invitation_event_user_unique
  on public.event_invitation (event_id, user_id);

-- -----------------------------------------------------------------------------
-- 2. Row level security
-- -----------------------------------------------------------------------------
-- Only the organiser invites people; a guest joins through respond_to_event.
drop policy if exists event_invitation_insert on public.event_invitation;
create policy event_invitation_insert on public.event_invitation
  for insert to authenticated
  with check (public.is_event_owner(event_id));

-- A guest edits only their own answer. The organiser no longer answers for
-- their guests.
drop policy if exists event_invitation_update on public.event_invitation;
create policy event_invitation_update on public.event_invitation
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke update on public.event_invitation from anon, authenticated;
grant update (accepted) on public.event_invitation to authenticated;

-- -----------------------------------------------------------------------------
-- 3. respond_to_event
-- -----------------------------------------------------------------------------
-- SECURITY DEFINER: a circle member's first answer inserts their invitation,
-- which the insert policy above keeps for the organiser.
create or replace function public.respond_to_event(
  target_event uuid,
  attending boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  target record;
begin
  if caller is null then
    raise exception 'rsvp_not_signed_in';
  end if;

  select e.id, e.owner_id, e.scheduled_at
    into target
    from public.event e
    where e.id = target_event;

  if not found then
    raise exception 'rsvp_event_missing';
  end if;

  if target.owner_id = caller then
    raise exception 'rsvp_organizer';
  end if;

  if not public.can_view_event(target_event) then
    raise exception 'rsvp_not_invited';
  end if;

  if target.scheduled_at is not null and target.scheduled_at <= now() then
    raise exception 'rsvp_event_started';
  end if;

  insert into public.event_invitation (event_id, user_id, accepted)
  values (target_event, caller, attending)
  on conflict (event_id, user_id)
  do update set accepted = excluded.accepted
  where public.event_invitation.accepted is distinct from excluded.accepted;
end;
$$;

revoke all on function public.respond_to_event(uuid, boolean) from public, anon;
grant execute on function public.respond_to_event(uuid, boolean) to authenticated;
