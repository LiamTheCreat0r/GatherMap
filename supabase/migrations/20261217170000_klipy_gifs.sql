-- =============================================================================
-- GIFs now come from KLIPY instead of GIPHY
-- =============================================================================
-- Same rules as 20261217160000_chat_message_kinds_and_photos.sql, with KLIPY's
-- media host in place of GIPHY's:
--
--   * a new `gif` message must carry a KLIPY URL
--     (`https://static.klipy.com/…`); `GifRules.isAllowedUrl` mirrors it;
--   * a photo is a `text` message whose `image` is a path in its own chat's
--     folder (`message_image_in_chat`, which does not look at GIFs).
--
-- Both are recreated, so this also repairs a database where an earlier
-- version of this change dropped `message_image_in_chat` or made
-- `message_kind_shape` refuse photos. Both stay NOT VALID: GIPHY GIFs already
-- sent are not re-checked, and the app still shows them
-- (`GifRules.isDisplayableUrl`).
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
      and image ~ '^https://static\.klipy\.com/'
      and char_length(image) <= 500
    )
    or (kind = 'poll' and image is null and content is not null)
  ) not valid;

alter table public.message drop constraint if exists message_image_in_chat;
alter table public.message
  add constraint message_image_in_chat
  check (image is null or kind = 'gif' or image like chat_id::text || '/%')
  not valid;
