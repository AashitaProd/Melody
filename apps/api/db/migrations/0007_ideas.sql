-- What people write on the Create screen, kept as they type so nothing is lost.
-- id and the times come from the client (it also keeps a copy); form is the client's own form:
-- the thought, the settings, the lyric suggestions and typed lyrics. Guests share one account, so
-- theirs stay in the browser and never come here.
-- form is json, not jsonb: jsonb refuses some text people can type (half an emoji, a NUL).
create table ideas (
  user_id     uuid not null references users (id) on delete cascade,
  id          uuid not null,
  form        json not null,
  song_id     text,                             -- the song made from it; may have been deleted since
  created_at  timestamptz not null,
  updated_at  timestamptz not null,
  primary key (user_id, id)
);
create index ideas_user_updated_idx on ideas (user_id, updated_at desc);
