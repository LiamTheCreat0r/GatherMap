-- =============================================================================
-- Delete one's own account
-- =============================================================================
-- `delete_own_account()` removes the signed-in user from `auth.users`. The
-- client cannot do that itself (only the service role reaches auth.users), so
-- this SECURITY DEFINER function does it for the caller and for no one else.
--
-- Everything else follows through the cascades set up in
-- 20261019090000_profiles_and_rls.sql and later migrations:
--   auth.users → profiles → events they organise (with their invitations,
--   chats, circle links and bring-lists), circles they own (with members and
--   chat), their memberships, invitations, friendships (and direct-message
--   chats), blocks, messages, bring-list items and commitments, read markers.
--
-- The app signs out right after; GoTrue answers the logout of a deleted user
-- with 403/404, which supabase_auth ignores.

create or replace function public.delete_own_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
begin
  if caller is null then
    raise exception 'account_not_signed_in';
  end if;

  delete from auth.users where id = caller;
end;
$$;

revoke all on function public.delete_own_account() from public, anon;
grant execute on function public.delete_own_account() to authenticated;
