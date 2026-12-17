-- =============================================================================
-- Event photos (issues #20 upload, #21 view)
-- =============================================================================
-- A photo is a file in the private `event-photos` Storage bucket, at
-- `{event_id}/{random}.{ext}`, plus one `event_photos` row pointing at it.
--
--   * seen by anyone who can see the event (`can_view_event`);
--   * posted by the organiser and the guests who answered « Je viens »
--     (`is_event_attendee`), once the event has started, and never after
--     switching to « absent » — but what they posted stays;
--   * deleted by whoever posted it or by the organiser.
--
-- The file is uploaded first, then the row is inserted. Reading a file needs
-- its row (see the `event_photos_files_select` policy), so a file whose row
-- never landed, or whose row went with its event or its author's account
-- (both cascade), can no longer be opened by anyone. Those files are left in
-- the bucket: Supabase refuses SQL deletes on `storage.objects`.
--
-- The hosted project had an earlier `event_photos` table with no migration
-- and no data worth keeping; it is replaced.
--
-- Safe to re-run.

-- -----------------------------------------------------------------------------
-- 1. Table
-- -----------------------------------------------------------------------------
drop table if exists public.event_photos cascade;

create table public.event_photos (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.event (id) on delete cascade,
  profile_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  path text not null unique,
  created_at timestamptz not null default now(),
  -- The Storage policies read the event from the file's folder.
  constraint event_photos_path_in_event
    check (split_part(path, '/', 1) = event_id::text)
);

create index event_photos_event_created_idx
  on public.event_photos (event_id, created_at desc);

-- -----------------------------------------------------------------------------
-- 2. Helpers
-- -----------------------------------------------------------------------------

-- Whether the caller may post a photo to [target_event]: an attendee (the
-- organiser or an accepted guest), once the event has started.
create or replace function public.can_post_event_photo(target_event uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select public.is_event_attendee(target_event)
    and exists (
      select 1
      from public.event e
      where e.id = target_event
        and e.scheduled_at <= now()
    );
$$;

-- The event a Storage object of the `event-photos` bucket belongs to: its
-- first folder, or null when that is not an event id (the policies then
-- refuse instead of failing on the cast).
create or replace function public.event_photo_event_id(object_name text)
returns uuid
language plpgsql
immutable
set search_path = ''
as $$
begin
  return split_part(object_name, '/', 1)::uuid;
exception
  when others then return null;
end;
$$;

grant execute on function public.can_post_event_photo(uuid) to authenticated;
grant execute on function public.event_photo_event_id(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Row policies
-- -----------------------------------------------------------------------------
alter table public.event_photos enable row level security;

create policy event_photos_select_visible
  on public.event_photos
  for select
  to authenticated
  using (public.can_view_event(event_id));

create policy event_photos_insert_attendee
  on public.event_photos
  for insert
  to authenticated
  with check (
    profile_id = (select auth.uid())
    and public.can_post_event_photo(event_id)
  );

-- No update policy: a photo is never edited.
create policy event_photos_delete_author_or_organizer
  on public.event_photos
  for delete
  to authenticated
  using (
    profile_id = (select auth.uid())
    or public.is_event_owner(event_id)
  );

-- -----------------------------------------------------------------------------
-- 4. Storage bucket and policies
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'event-photos',
  'event-photos',
  false,
  10485760, -- 10 MB; the app resizes to 2048 px, a few hundred KB
  array[
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/heic',
    'image/heif',
    'image/gif'
  ]
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists event_photos_files_select on storage.objects;
drop policy if exists event_photos_files_insert on storage.objects;
drop policy if exists event_photos_files_delete on storage.objects;

-- Reading (signed URLs, downloads) needs the event to be visible and the
-- file to still have its row.
create policy event_photos_files_select
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'event-photos'
    and public.can_view_event(public.event_photo_event_id(name))
    and exists (
      select 1 from public.event_photos p where p.path = name
    )
  );

-- Uploads never overwrite (no update policy), so a file can only be added
-- by someone allowed to post to its folder's event.
create policy event_photos_files_insert
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'event-photos'
    and public.can_post_event_photo(public.event_photo_event_id(name))
  );

-- Same rule as the row. The app deletes the file before the row, because the
-- select policy above (which a delete also goes through) needs the row.
create policy event_photos_files_delete
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'event-photos'
    and (
      owner_id = (select auth.uid())::text
      or public.is_event_owner(public.event_photo_event_id(name))
    )
  );

-- -----------------------------------------------------------------------------
-- 5. Realtime: the open sheet's Photos tab reloads on a change
-- -----------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
    and not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'event_photos'
    )
  then
    alter publication supabase_realtime add table public.event_photos;
  end if;
end;
$$;
