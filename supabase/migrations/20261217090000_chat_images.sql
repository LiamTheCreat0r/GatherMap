-- =============================================================================
-- Photos in conversations
-- =============================================================================
-- `message.image` (text, unused until now) holds the storage path of a photo
-- in the private `chat-images` bucket, laid out as `<chat_id>/<file name>`.
-- The folder is what the storage policies check, so a photo is readable by
-- exactly the people who can read its conversation (`is_chat_participant`,
-- 20261211090000_circles_and_chat.sql), and the app shows it through a
-- short-lived signed URL.
--
--   * the bucket is private, takes images only, 5 MB at most per file;
--   * a participant uploads into their chat's folder; participants read it;
--     the uploader may delete their own file (the app does when the message
--     insert fails after the upload);
--   * `message_image_in_chat`: a message's photo lives in its own chat's
--     folder, so no message can point at another conversation's photo.
--
-- `message_content_length` already accepts a photo without text (content
-- null, image set) and a photo with a caption.
--
-- Leaving a conversation, unfriending or deleting a chat does not delete its
-- files: storage objects are not removed from SQL.
--
-- Safe to re-run.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'chat-images',
  'chat-images',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- The chat a `chat-images` object belongs to: its first folder when the name
-- is exactly `<uuid>/<file>`, null otherwise (null is never a participant).
-- plpgsql so the cast only runs once the shape is checked.
create or replace function public.chat_image_chat_id(object_name text)
returns uuid
language plpgsql
immutable
set search_path = ''
as $$
begin
  if object_name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[^/]+$' then
    return split_part(object_name, '/', 1)::uuid;
  end if;
  return null;
end;
$$;

drop policy if exists chat_images_select on storage.objects;
create policy chat_images_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'chat-images'
    and public.is_chat_participant(public.chat_image_chat_id(name))
  );

drop policy if exists chat_images_insert on storage.objects;
create policy chat_images_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'chat-images'
    and public.is_chat_participant(public.chat_image_chat_id(name))
  );

drop policy if exists chat_images_delete_own on storage.objects;
create policy chat_images_delete_own on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'chat-images'
    and owner_id = (select auth.uid())::text
  );

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'message_image_in_chat') then
    alter table public.message
      add constraint message_image_in_chat
      check (image is null or image like chat_id::text || '/%') not valid;
  end if;
end;
$$;
