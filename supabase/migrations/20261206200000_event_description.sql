-- Free-text description of an event, shown in the « À propos » section of the
-- event sheet and edited there by the organiser.
--
-- Not null with an empty default, so existing events stay valid and read as
-- "no description yet". The existing event_update_own policy already limits
-- writes to the organiser.
alter table public.event
  add column if not exists description text not null default '';
