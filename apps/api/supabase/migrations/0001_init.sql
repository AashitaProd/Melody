-- SongMate initial schema (Supabase / Postgres).
-- Not wired yet: the API runs on the in-memory Repo (src/repo.ts). A SupabaseRepo will
-- implement the same interface against these tables.
--
-- Every user-owned table has user_id → auth.users and RLS so a signed-in user can only
-- see and change their own rows. The API server uses the service-role key (bypasses RLS)
-- and must always filter by the caller's user_id itself.
--
-- Shapes follow @songmate/shared types. Ids are text so the API's ids ("song-<uuid>",
-- "song-<uuid>-l3", "take-<uuid>", "job-<uuid>") work unchanged.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- profiles: one row per auth user
-- ---------------------------------------------------------------------------
create table public.profiles (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  display_name  text,
  plan          text not null default 'free' check (plan in ('free', 'pro')),
  song_credits  integer not null default 3 check (song_credits >= 0),
  streak_days   integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- voice_profiles: shared VoiceProfile (one current profile per user)
-- ---------------------------------------------------------------------------
create table public.voice_profiles (
  user_id            uuid primary key references auth.users (id) on delete cascade,
  lowest_midi        smallint not null check (lowest_midi between 0 and 127),
  highest_midi       smallint not null check (highest_midi between 0 and 127),
  comfort_low_midi   smallint not null check (comfort_low_midi between 0 and 127),
  comfort_high_midi  smallint not null check (comfort_high_midi between 0 and 127),
  voice_type         text not null check (voice_type in ('bass', 'baritone', 'tenor', 'alto', 'mezzo', 'soprano')),
  stability          smallint not null default 0 check (stability between 0 and 100),
  accuracy           smallint not null default 0 check (accuracy between 0 and 100),
  consent_verified   boolean not null default false,
  consent_audio_path text,            -- storage path of the consent phrase recording (bucket "audio")
  updated_at         timestamptz not null default now(),
  check (lowest_midi <= highest_midi and comfort_low_midi <= comfort_high_midi)
);

-- ---------------------------------------------------------------------------
-- songs + song_lines: shared Song / LyricLine
-- ---------------------------------------------------------------------------
create table public.songs (
  id              text primary key,
  user_id         uuid not null references auth.users (id) on delete cascade,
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
  -- Storage paths (bucket "audio"), not public URLs; the API signs URLs on read.
  audio_instrumental  text,
  audio_male_vocal    text,
  audio_female_vocal  text,
  audio_full          text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index songs_user_created_idx on public.songs (user_id, created_at desc);

create table public.song_lines (
  id        text primary key,          -- "<songId>-l<index>"
  song_id   text not null references public.songs (id) on delete cascade,
  user_id   uuid not null references auth.users (id) on delete cascade,  -- denormalised for RLS
  position  smallint not null,
  section   text not null check (section in ('intro', 'verse', 'prechorus', 'chorus', 'bridge', 'outro')),
  text      text not null check (char_length(text) between 1 and 200),
  part      text not null check (part in ('male', 'female', 'both')),
  start_ms  integer not null,
  end_ms    integer not null,
  notes     jsonb not null default '[]'::jsonb,   -- MelodyNote[]: [{ midi, startMs, durMs }]
  unique (song_id, position),
  check (end_ms >= start_ms)
);
create index song_lines_song_idx on public.song_lines (song_id, position);

-- ---------------------------------------------------------------------------
-- takes: shared Take (+ TakeScore as jsonb; headline numbers as columns for charts)
-- ---------------------------------------------------------------------------
create table public.takes (
  id           text primary key,
  user_id      uuid not null references auth.users (id) on delete cascade,
  song_id      text not null references public.songs (id) on delete cascade,
  choice       text not null check (choice in ('male', 'female', 'both', 'solo')),
  transpose    smallint not null default 0 check (transpose between -12 and 12),
  duration_ms  integer not null default 0,
  overall      smallint,
  pitch        smallint,
  timing       smallint,
  stability    smallint,
  score        jsonb,                -- full TakeScore: { lines, trickySpots, tips, ... }
  audio_path   text,                 -- storage path of the user's recorded vocal (bucket "audio")
  created_at   timestamptz not null default now()
);
create index takes_user_created_idx on public.takes (user_id, created_at desc);
create index takes_song_idx on public.takes (song_id, created_at desc);

-- ---------------------------------------------------------------------------
-- exercises: shared Exercise, grouped by the day's plan
-- ---------------------------------------------------------------------------
create table public.exercises (
  id           text primary key,
  user_id      uuid not null references auth.users (id) on delete cascade,
  plan_date    date not null default current_date,
  position     smallint not null default 0,
  kind         text not null check (kind in ('warmup', 'range', 'pitch', 'breath', 'tricky-spot')),
  title        text not null,
  description  text not null,
  minutes      smallint not null check (minutes between 1 and 60),
  notes        jsonb,                -- MelodyNote[]
  song_id      text references public.songs (id) on delete set null,
  line_id      text references public.song_lines (id) on delete set null,
  done         boolean not null default false,
  created_at   timestamptz not null default now()
);
create index exercises_user_date_idx on public.exercises (user_id, plan_date desc, position);

-- ---------------------------------------------------------------------------
-- jobs: long-running work (song generation). Written by the server only.
-- ---------------------------------------------------------------------------
create table public.jobs (
  id          text primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  kind        text not null default 'generate_song' check (kind in ('generate_song')),
  song_id     text not null references public.songs (id) on delete cascade,
  status      text not null default 'queued' check (status in ('queued', 'running', 'done', 'failed')),
  progress    smallint not null default 0 check (progress between 0 and 100),
  step        text not null default 'composing' check (step in ('composing', 'recording_voices', 'splitting_parts', 'done')),
  error       text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
-- At most one active generation per song (the API joins the running job instead of starting another).
create unique index jobs_one_active_per_song on public.jobs (song_id) where status in ('queued', 'running');

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------
create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

create trigger profiles_touch before update on public.profiles for each row execute function public.touch_updated_at();
create trigger voice_profiles_touch before update on public.voice_profiles for each row execute function public.touch_updated_at();
create trigger songs_touch before update on public.songs for each row execute function public.touch_updated_at();
create trigger jobs_touch before update on public.jobs for each row execute function public.touch_updated_at();

-- Create a profile row when a user signs up.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (user_id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'name', split_part(new.email, '@', 1)))
  on conflict (user_id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Row level security: users see only their own rows
-- ---------------------------------------------------------------------------
alter table public.profiles       enable row level security;
alter table public.voice_profiles enable row level security;
alter table public.songs          enable row level security;
alter table public.song_lines     enable row level security;
alter table public.takes          enable row level security;
alter table public.exercises      enable row level security;
alter table public.jobs           enable row level security;

create policy "own profile" on public.profiles
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own voice profile" on public.voice_profiles
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own songs" on public.songs
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own song lines" on public.song_lines
  for all using (auth.uid() = user_id)
  with check (auth.uid() = user_id and exists (select 1 from public.songs s where s.id = song_id and s.user_id = auth.uid()));
create policy "own takes" on public.takes
  for all using (auth.uid() = user_id)
  with check (auth.uid() = user_id and exists (select 1 from public.songs s where s.id = song_id and s.user_id = auth.uid()));
create policy "own exercises" on public.exercises
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
-- Jobs are read-only for users; only the server (service role, bypasses RLS) writes them.
create policy "read own jobs" on public.jobs
  for select using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- Storage: private bucket "audio"
-- ---------------------------------------------------------------------------
-- Layout (first folder = owner's user id, so the policies below can check it):
--   audio/<user_id>/songs/<song_id>/{instrumental,full,male,female}.mp3   generated by the server
--   audio/<user_id>/takes/<take_id>.webm                                  uploaded by the client
--   audio/<user_id>/voice/consent.webm                                    voice consent phrase
-- The bucket is private; the API returns short-lived signed URLs. Voice recordings are
-- personal data (PLAN.md "Safety & legal"): deleting the account cascades the rows, and the
-- server must also delete audio/<user_id>/ ("delete my voice").
insert into storage.buckets (id, name, public)
values ('audio', 'audio', false)
on conflict (id) do nothing;

create policy "read own audio" on storage.objects
  for select using (bucket_id = 'audio' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "upload own audio" on storage.objects
  for insert with check (bucket_id = 'audio' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "update own audio" on storage.objects
  for update using (bucket_id = 'audio' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "delete own audio" on storage.objects
  for delete using (bucket_id = 'audio' and (storage.foldername(name))[1] = auth.uid()::text);
