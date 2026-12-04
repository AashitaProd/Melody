-- Shayari people write (or have written for them) and the card they made of it.
-- id comes from the client. data holds the words and settings (title, lines, glossary, thoughts, theme,
-- style, language, ghazal, pen name) and the card design. Photos used on a card stay on the device.
-- data is json, not jsonb: jsonb refuses some text people can type (half an emoji, a NUL).
create table shayari (
  user_id     uuid not null references users (id) on delete cascade,
  id          uuid not null,
  data        json not null,
  song_id     text,                             -- a song that plays with it; may have been deleted since
  created_at  timestamptz not null,
  updated_at  timestamptz not null,
  primary key (user_id, id)
);
create index shayari_user_updated_idx on shayari (user_id, updated_at desc);
