-- Realtime for events, guest lists and friends (issue #101).
--
-- The app follows these tables and reloads what it shows when one changes:
--   * the map and the Events tab: `event`, `event_invitation`, `event_circle`
--     and `circle_member` (being invited or added to a circle leaves the
--     `event` row untouched, so `event` alone would miss it);
--   * the guest list of the open event sheet: `event_invitation`;
--   * the account page's friends, requests and blocks: `friend` and
--     `blocked_user`.
--
-- `circle_member` is already published (20261211090000_circles_and_chat.sql).
-- Realtime checks the select policies before sending an insertion or an
-- update, so nobody learns about rows they cannot read; a deletion only
-- carries the primary key and reaches every subscriber, which is why the app
-- reloads instead of applying the payload.

do $$
declare
  table_name text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach table_name in array array[
      'event',
      'event_invitation',
      'event_circle',
      'circle_member',
      'friend',
      'blocked_user'
    ]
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
