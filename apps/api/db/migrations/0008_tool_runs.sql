-- Studio tool runs: mastering, stems, change singer, extend, remix, replace, MIDI.
-- source, params, outputs and info are the client's shapes (packages/shared/src/tools.ts).
-- json, not jsonb: jsonb refuses some text people can type (half an emoji, a NUL).
create table tool_runs (
  id          text primary key,
  user_id     uuid not null references users (id) on delete cascade,
  tool        text not null,
  source      json not null,
  params      json not null,
  status      text not null default 'queued' check (status in ('queued', 'running', 'done', 'failed')),
  progress    smallint not null default 0 check (progress between 0 and 100),
  step        text not null default '',
  error       text,
  outputs     json not null default '[]',
  info        json,
  song_id     text references songs (id) on delete set null,
  created_at  timestamptz not null default now(),
  -- Set by the API, not a trigger: a running run refreshes it every few seconds, so an old time
  -- means the API stopped and the run is dead.
  updated_at  timestamptz not null default now()
);
create index tool_runs_user_created_idx on tool_runs (user_id, created_at desc);
