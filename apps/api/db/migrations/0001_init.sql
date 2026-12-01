-- SongMate schema for plain Postgres (17+). Applied by `npm run db:migrate -w api`.
--
-- The API is the only client: it authenticates users itself (users + sessions below) and
-- always filters by the caller's user_id. Shapes follow @songmate/shared types. Ids are text
-- so the API's ids ("song-<uuid>", "song-<uuid>-l3", "take-<uuid>", "job-<uuid>") work unchanged.

create extension if not exists citext;

-- ---------------------------------------------------------------------------
-- users + sessions
-- ---------------------------------------------------------------------------
create table users (
  id             uuid primary key default gen_random_uuid(),
  email          citext unique,                 -- null for the guest user
  password_hash  text,                          -- "scrypt$N$r$p$salt$hash"; null for the guest user
  display_name   text not null,
  is_guest       boolean not null default false,
  plan           text not null default 'free' check (plan in ('free', 'pro')),
  song_credits   integer not null default 3 check (song_credits >= 0),
  streak_days    integer not null default 0,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check (is_guest or (email is not null and password_hash is not null))
);

-- Shared guest user: requests without a token act as this user (dev / try-before-sign-up).
insert into users (id, display_name, is_guest)
values ('00000000-0000-0000-0000-000000000000', 'Guest', true);

create table sessions (
  token_hash  text primary key,                 -- sha256 of the bearer token; the token itself is never stored
  user_id     uuid not null references users (id) on delete cascade,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);
create index sessions_user_idx on sessions (user_id);

-- ---------------------------------------------------------------------------
-- voice_profiles: shared VoiceProfile (one current profile per user)
-- ---------------------------------------------------------------------------
create table voice_profiles (
  user_id            uuid primary key references users (id) on delete cascade,
  lowest_midi        smallint not null check (lowest_midi between 0 and 127),
  highest_midi       smallint not null check (highest_midi between 0 and 127),
  comfort_low_midi   smallint not null check (comfort_low_midi between 0 and 127),
  comfort_high_midi  smallint not null check (comfort_high_midi between 0 and 127),
  voice_type         text not null check (voice_type in ('bass', 'baritone', 'tenor', 'alto', 'mezzo', 'soprano')),
  stability          smallint not null default 0 check (stability between 0 and 100),
  accuracy           smallint not null default 0 check (accuracy between 0 and 100),
  consent_verified   boolean not null default false,
  updated_at         timestamptz not null default now(),
  check (lowest_midi <= highest_midi and comfort_low_midi <= comfort_high_midi)
);

-- ---------------------------------------------------------------------------
-- songs + song_lines: shared Song / LyricLine
-- ---------------------------------------------------------------------------
create table songs (
  id              text primary key,
  user_id         uuid not null references users (id) on delete cascade,
  title           text not null,
  thoughts        text not null,
  mood            text not null check (mood in ('happy', 'sad', 'romantic', 'energetic', 'calm', 'nostalgic', 'hopeful')),
  genre           text not null check (genre in ('pop', 'bollywood', 'acoustic', 'rnb', 'rock', 'lofi', 'edm', 'ghazal')),
  language        text not null check (language in ('english', 'hindi', 'hinglish', 'punjabi')),
  bpm             smallint not null check (bpm between 40 and 220),
  key             text not null,
  duration_ms     integer not null default 0,
  is_duet         boolean not null,
  status          text not null default 'draft' check (status in ('draft', 'generating', 'ready')),
  cover_gradient  text[] not null check (array_length(cover_gradient, 1) = 2),
  audio_instrumental  text,                     -- URLs (mock or provider); move to object storage later
  audio_male_vocal    text,
  audio_female_vocal  text,
  audio_full          text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index songs_user_created_idx on songs (user_id, created_at desc);

create table song_lines (
  id        text primary key,                   -- "<songId>-l<index>"
  song_id   text not null references songs (id) on delete cascade,
  position  smallint not null,
  section   text not null check (section in ('intro', 'verse', 'prechorus', 'chorus', 'bridge', 'outro')),
  text      text not null check (char_length(text) between 1 and 200),
  part      text not null check (part in ('male', 'female', 'both')),
  start_ms  integer not null,
  end_ms    integer not null,
  notes     jsonb not null default '[]'::jsonb,  -- MelodyNote[]: [{ midi, startMs, durMs }]
  unique (song_id, position),
  check (end_ms >= start_ms)
);

-- ---------------------------------------------------------------------------
-- takes: shared Take (+ TakeScore as jsonb; headline numbers as columns for charts)
-- ---------------------------------------------------------------------------
create table takes (
  id           text primary key,
  user_id      uuid not null references users (id) on delete cascade,
  song_id      text not null references songs (id) on delete cascade,
  choice       text not null check (choice in ('male', 'female', 'both', 'solo')),
  transpose    smallint not null default 0 check (transpose between -12 and 12),
  duration_ms  integer not null default 0,
  overall      smallint,
  pitch        smallint,
  timing       smallint,
  stability    smallint,
  score        jsonb,                             -- full TakeScore
  audio_url    text,
  created_at   timestamptz not null default now()
);
create index takes_user_created_idx on takes (user_id, created_at desc);
create index takes_song_idx on takes (song_id, created_at desc);

-- ---------------------------------------------------------------------------
-- exercises: shared Exercise, grouped by the day's plan
-- song_id / line_id are plain references: lines are rewritten on every song edit.
-- ---------------------------------------------------------------------------
create table exercises (
  id           text primary key,
  user_id      uuid not null references users (id) on delete cascade,
  plan_date    date not null default current_date,
  position     smallint not null default 0,
  kind         text not null check (kind in ('warmup', 'range', 'pitch', 'breath', 'tricky-spot')),
  title        text not null,
  description  text not null,
  minutes      smallint not null check (minutes between 1 and 60),
  notes        jsonb,                             -- MelodyNote[]
  song_id      text,
  line_id      text,
  done         boolean not null default false,
  created_at   timestamptz not null default now()
);
create index exercises_user_date_idx on exercises (user_id, plan_date desc, position);

-- ---------------------------------------------------------------------------
-- jobs: long-running work (song generation)
-- ---------------------------------------------------------------------------
create table jobs (
  id          text primary key,
  user_id     uuid not null references users (id) on delete cascade,
  kind        text not null default 'generate_song' check (kind in ('generate_song')),
  song_id     text not null references songs (id) on delete cascade,
  status      text not null default 'queued' check (status in ('queued', 'running', 'done', 'failed')),
  progress    smallint not null default 0 check (progress between 0 and 100),
  step        text not null default 'composing' check (step in ('composing', 'recording_voices', 'splitting_parts', 'done')),
  error       text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
-- At most one active generation per song (the API joins the running job instead of starting another).
create unique index jobs_one_active_per_song on jobs (song_id) where status in ('queued', 'running');

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------
create function touch_updated_at() returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

create trigger users_touch before update on users for each row execute function touch_updated_at();
create trigger songs_touch before update on songs for each row execute function touch_updated_at();
create trigger jobs_touch before update on jobs for each row execute function touch_updated_at();
