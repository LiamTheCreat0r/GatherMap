-- GIFs now come from KLIPY instead of GIPHY.
--
--   * A new `gif` message must carry a KLIPY media URL
--     (`https://static.klipy.com/…`); `GifRules.isAllowedUrl` mirrors it.
--   * The constraint stays `NOT VALID`: GIPHY messages already sent are not
--     re-checked, and the app still shows them (`GifRules.isDisplayableUrl`).
--
-- Safe to re-run.

alter table public.message drop constraint if exists message_kind_shape;

alter table public.message
  add constraint message_kind_shape
  check (
    (kind = 'text' and image is null)
    or (
      kind = 'gif'
      and content is null
      and image ~ '^https://static\.klipy\.com/'
      and char_length(image) <= 500
    )
    or (kind = 'poll' and image is null and content is not null)
  ) not valid;
