-- 라떼 페이지 웹 푸시. 서버 함수(service_role)만 읽고 쓴다. 기존 표는 바꾸지 않는다.
create table if not exists public.latte_push_subscriptions(
  endpoint text primary key check (length(endpoint) <= 2000),
  user_id uuid not null references auth.users(id) on delete cascade,
  p256dh text not null check (length(p256dh) <= 200),
  auth text not null check (length(auth) <= 100),
  created_at timestamptz not null default now()
);
create index if not exists latte_push_subscriptions_user on public.latte_push_subscriptions(user_id);
create table if not exists public.latte_push_state(
  owner_id uuid primary key references auth.users(id) on delete cascade,
  last_at timestamptz not null default now()
);
alter table public.latte_push_subscriptions enable row level security;
alter table public.latte_push_state enable row level security;
revoke all on public.latte_push_subscriptions, public.latte_push_state from anon, authenticated;
grant select, insert, update, delete on public.latte_push_subscriptions, public.latte_push_state to service_role;
