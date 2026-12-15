-- =============================================================================
-- Guest lists are visible to everyone who can see the event
-- =============================================================================
-- 20261215130000_enforce_event_visibility.sql dropped the leftover dev policy
-- "dev: anon may read event_invitation" (`true`, for anon and authenticated),
-- which the event sheet's « INVITÉS » tab and the Events tab silently relied
-- on: they read every invitation of an event. With only the canonical policy
-- left, a guest saw just their own row, so their guest list and the
-- présents / absents counts were wrong.
--
-- Anyone who can see an event (owner, invitee, member of a shared circle —
-- `can_view_event`, which already covers the organiser) may now read its
-- invitations. `can_view_event` is SECURITY DEFINER, so the policy does not
-- recurse into event_invitation's own RLS.
--
-- Safe to re-run.

drop policy if exists event_invitation_select on public.event_invitation;
create policy event_invitation_select on public.event_invitation
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or public.can_view_event(event_id)
  );
