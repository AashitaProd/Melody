-- Whose recording it is: space is limited per user (src/storage/pg.ts), and recordings go when their user is deleted.
alter table stored_audio add column user_id uuid references users (id) on delete cascade;
create index stored_audio_user_idx on stored_audio (user_id);

-- The take's id is in the key: a take may point at someone else's recording.
update stored_audio s set user_id = t.user_id from takes t
 where starts_with(s.key, 'takes/' || t.id || '-');
update stored_audio s set user_id = u.id from users u
 where starts_with(s.key, 'consent/' || u.id || '-');

-- Uncompressed (audio doesn't compress), so a part of a recording can be read without the rest;
-- and vacuumed often, so the space of replaced recordings is used again soon.
alter table stored_audio alter column bytes set storage external;
alter table stored_audio set (autovacuum_vacuum_scale_factor = 0, autovacuum_vacuum_threshold = 10,
  toast.autovacuum_vacuum_scale_factor = 0, toast.autovacuum_vacuum_threshold = 2000);

-- How often something was done lately (sign-ins per address, bytes uploaded per user): see Repo.countUse.
create table usage_counters (
  key text primary key check (char_length(key) <= 200),
  used bigint not null,
  expires_at timestamptz not null
);
create index usage_counters_expires_idx on usage_counters (expires_at);
