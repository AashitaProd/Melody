-- A guest account per device (POST /api/auth/guest) instead of one shared guest for everybody.
-- last_seen_at: when the user last made a request (updated at most hourly); guests unseen for
-- long are deleted with their data (accounts.ts).
alter table users add column last_seen_at timestamptz not null default now();
create index users_guests_seen on users (last_seen_at) where is_guest;
