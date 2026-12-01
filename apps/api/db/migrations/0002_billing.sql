-- Billing (no payment provider yet): free daily song credits + a ledger of what each song cost.
-- Rules live in src/billing.ts; the atomic spend is PgRepo.createDraftSong.

-- The UTC day the balance was last topped up / spent on. A balance from an earlier day is topped up
-- to the free daily allowance (src/billing.ts FREE_DAILY_CREDITS) before it is read or spent.
alter table users add column credits_day date not null default ((now() at time zone 'utc')::date);

-- One row per drafted song: delta -1 on the free plan, 0 on Pro (kept for usage stats).
-- A song is charged once; editing, section rewrites and (re)generating its music are free.
create table credit_events (
  id               bigint generated always as identity primary key,
  user_id          uuid not null references users (id) on delete cascade,
  song_id          text references songs (id) on delete set null,   -- kept (null) when the song is deleted: no refunds
  delta            integer not null check (delta <= 0),
  reason           text not null check (reason in ('song_draft')),
  idempotency_key  text check (char_length(idempotency_key) between 1 and 200),
  created_at       timestamptz not null default now(),
  -- A retried POST /api/songs/draft with the same Idempotency-Key returns the first song instead of paying twice.
  unique (user_id, idempotency_key)
);
create unique index credit_events_one_charge_per_song on credit_events (song_id) where reason = 'song_draft';
create index credit_events_user_created_idx on credit_events (user_id, created_at desc);
