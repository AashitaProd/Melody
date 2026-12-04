-- Web push: the browsers that asked to be told when a song is ready (src/push.ts).
-- One row per browser: the endpoint is unique to it, and moves to whoever signs in there.
create table push_subscriptions (
  endpoint    text primary key,
  user_id     uuid not null references users (id) on delete cascade,
  p256dh      text not null,
  auth        text not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index push_subscriptions_user_idx on push_subscriptions (user_id, updated_at desc);

-- Settings the server makes for itself, such as the VAPID keys push messages are signed with.
create table app_settings (
  name   text primary key,
  value  json not null
);
