-- =============================================================================
-- Email-first sign-in: which sign-in methods an address already has
-- =============================================================================
-- The login screen asks for an email first, then either the password (the
-- address has an account), the account-creation steps (it has none), or the
-- provider the account was made with (Google/Apple only, so no password to
-- type). GoTrue never says whether an address is registered, so this function
-- does.
--
-- Trade-off, accepted on purpose: anyone holding the publishable key can learn
-- whether an address has a Gathermap account, the way identifier-first logins
-- (Google, Notion, …) work. Nothing else is exposed — no id, no name, only the
-- provider names.
--
-- Returns the distinct `auth.identities.provider` values of the account
-- (`email` for a password, `google`, `apple`), sorted, or an empty array when
-- no account uses the address. The match ignores case and surrounding spaces,
-- like GoTrue's own lookup.

create or replace function public.email_account_status(target_email text)
returns text[]
language sql
security definer
stable
set search_path = ''
as $$
  select coalesce(
    array_agg(distinct i.provider order by i.provider),
    '{}'::text[]
  )
  from auth.users u
  join auth.identities i on i.user_id = u.id
  where lower(u.email) = lower(trim(target_email))
    and u.deleted_at is null;
$$;

-- Called before there is a session, so `anon` needs it; nobody else does.
revoke all on function public.email_account_status(text) from public;
grant execute on function public.email_account_status(text) to anon, authenticated;
