-- =============================================================================
-- Photos, GIFs and polls side by side in `message`
-- =============================================================================
-- Photos (20261217090000_chat_images.sql) and GIFs
-- (20261216120000_chat_polls_and_gifs.sql) both live in `message.image`, and
-- each migration's check refused the other's messages:
--
--   * `message_kind_shape` wanted `image is null` on a `text` message, which
--     refused every photo;
--   * `message_image_in_chat` wanted the image inside the chat's storage
--     folder, which refused every GIF (a GIPHY address).
--
-- The rule is now: a photo is a `text` message whose `image` is a path in its
-- own chat's folder (`message_image_in_chat`, which no longer looks at GIFs);
-- a GIF's `image` is a GIPHY address and a poll has none
-- (`message_kind_shape`). Both stay NOT VALID, as before, so old rows are not
-- re-checked.
--
-- Safe to re-run.

alter table public.message drop constraint if exists message_kind_shape;
alter table public.message
  add constraint message_kind_shape
  check (
    kind = 'text'
    or (
      kind = 'gif'
      and content is null
      and image ~ '^https://(media[0-9]*|i)\.giphy\.com/'
      and char_length(image) <= 500
    )
    or (kind = 'poll' and image is null and content is not null)
  ) not valid;

alter table public.message drop constraint if exists message_image_in_chat;
alter table public.message
  add constraint message_image_in_chat
  check (image is null or kind = 'gif' or image like chat_id::text || '/%')
  not valid;
