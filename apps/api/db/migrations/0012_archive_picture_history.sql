-- Archiving songs (shayari keep their archived flag and draft/final status inside shayari.data),
-- the song picture's design draft, and the history of what the AI wrote for each person.

alter table songs add column archived boolean not null default false;
-- The song picture's design: the client's own shape, at most 16 KB. Photos stay on the device.
-- json, not jsonb, like shayari.data: jsonb refuses some text people can type.
alter table songs add column picture json;

-- Every successful lyric / shayari suggestion: what was asked and what came back.
create table generations (
  user_id     uuid not null references users (id) on delete cascade,
  id          uuid not null,
  kind        text not null check (kind in ('lyrics', 'shayari')),
  prompt      json not null,                    -- the validated request body
  output      json not null,                    -- exactly what the suggest endpoint returned
  song_id     text,                             -- the song it was for, if any; may have been deleted since
  archived    boolean not null default false,
  created_at  timestamptz not null default now(),
  primary key (user_id, id)
);
create index generations_user_created_idx on generations (user_id, created_at desc);
