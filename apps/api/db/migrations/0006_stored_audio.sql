-- Uploaded recordings kept in Postgres (src/storage/pg.ts), for hosts without a disk or a bucket (Vercel).
create table stored_audio (
  key           text primary key check (char_length(key) between 1 and 512),
  content_type  text not null,
  bytes         bytea not null,
  created_at    timestamptz not null default now()
);
