-- =============================================================================
-- Friend requests: drop the ordered-pair check
-- =============================================================================
-- The hosted table carried `friend_check: CHECK (user_id_1 < user_id_2)`, which
-- no migration in this repo creates. It stored each pair in a canonical order
-- so the same two people could not appear twice.
--
-- Since 20261206190000_friend_requests, user_id_1 is the person who sent the
-- request, so the order carries meaning and the check would refuse every
-- request sent to someone whose id sorts lower. Duplicates in either direction
-- are already refused by the friend_pair_unique index.

alter table public.friend drop constraint if exists friend_check;
