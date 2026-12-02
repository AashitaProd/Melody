-- Whose recording it is: space is limited per user (src/storage/pg.ts), and recordings go when their user is deleted.
alter table stored_audio add column user_id uuid references users (id) on delete cascade;
create index stored_audio_user_idx on stored_audio (user_id);

update stored_audio s set user_id = t.user_id from takes t
 where s.key like 'takes/%' and right(t.audio_url, char_length(s.key) + 1) = '/' || s.key;
update stored_audio s set user_id = u.id from users u
 where s.key like 'consent/%' and left(s.key, 45) = 'consent/' || u.id || '-';
