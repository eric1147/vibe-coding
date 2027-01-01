-- 펫담 아이폰 앱 알림 기기. 서버 함수(service_role)만 읽고 쓴다. 기존 표는 바꾸지 않는다.
create table if not exists public.petdam_push_devices(
  token text primary key check (token ~ '^[0-9a-f]{64,200}$'),
  user_id uuid not null references auth.users(id) on delete cascade,
  env text not null check (env in ('production','sandbox')),
  created_at timestamptz not null default now()
);
create index if not exists petdam_push_devices_user on public.petdam_push_devices(user_id);
alter table public.petdam_push_devices enable row level security;
revoke all on public.petdam_push_devices from anon, authenticated;
grant select, insert, update, delete on public.petdam_push_devices to service_role;
