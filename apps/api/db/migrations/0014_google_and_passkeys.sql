-- Signing in with Google and with passkeys (fingerprint, face, device PIN).
-- Accounts made that way have no password, so an account needs an email but no longer a password.
do $$
declare c text;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'users'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%password_hash%'
  loop
    execute format('alter table users drop constraint %I', c);
  end loop;
end $$;
alter table users add constraint users_account_has_email check (is_guest or email is not null);

-- Google's id for the person ("sub" in its sign-in token): stays the same if they change their email.
alter table users add column google_sub text unique;

-- WebAuthn credentials. id: the credential id (base64url); public_key: COSE-encoded.
create table passkeys (
  id            text primary key,
  user_id       uuid not null references users (id) on delete cascade,
  public_key    bytea not null,
  counter       bigint not null default 0,
  transports    text[] not null default '{}',
  created_at    timestamptz not null default now(),
  last_used_at  timestamptz
);
create index passkeys_user on passkeys (user_id);

-- A passkey ceremony in progress: the challenge the browser must sign, used once, for 5 minutes.
-- user_id: adding a passkey to that account; email: making a new account with a passkey.
create table auth_challenges (
  id            text primary key,
  challenge     text not null,
  purpose       text not null check (purpose in ('register', 'login')),
  user_id       uuid references users (id) on delete cascade,
  email         citext,
  display_name  text,
  expires_at    timestamptz not null
);
create index auth_challenges_expiry on auth_challenges (expires_at);
