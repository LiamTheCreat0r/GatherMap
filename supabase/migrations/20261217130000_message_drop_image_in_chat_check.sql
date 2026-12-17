-- =============================================================================
-- Messages: drop the image-path check that refuses every GIF
-- =============================================================================
-- The hosted table carried `message_image_in_chat:
-- CHECK (image IS NULL OR image LIKE chat_id || '/%')`, which no migration in
-- this repo creates. It expected `message.image` to be a Storage path under
-- the chat's folder, for uploaded pictures the app never offered.
--
-- Since 20261216120000_chat_polls_and_gifs, `image` holds a GIF's provider URL
-- (KLIPY since 20261217120000_klipy_gifs), which can never start with the chat
-- id, so the check refused every GIF (reported by the app as a length error).
-- What `image` may hold is now `message_kind_shape`'s job.
--
-- Safe to re-run.

alter table public.message drop constraint if exists message_image_in_chat;
