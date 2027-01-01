-- 임시 비밀번호: 가입한 이메일로만 보낸다. 실제로 쓰기 전에는 지금 비밀번호가 그대로 남는다.
-- 임시 비밀번호 자체는 저장하지 않고 해시만 10분 동안 둔다. 서버 함수(service_role)만 쓴다.
create table public.petdam_temp_passwords(
  user_id uuid primary key references auth.users(id) on delete cascade,
  hash text, expires_at timestamptz not null, tries int not null default 0,
  sent int not null default 1, since timestamptz not null default now());
alter table public.petdam_temp_passwords enable row level security;
revoke all on public.petdam_temp_passwords from public, anon, authenticated;
grant select, insert, update, delete on public.petdam_temp_passwords to service_role;

-- 보낼 사람의 번호. 회원이 아니거나 한 시간에 3번을 넘으면 null.
create function public.petdam_temp_new(p_email text, p_hash text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid; r uuid;
begin
  select u.id into v from auth.users u where lower(u.email) = lower(trim(p_email)) and public.mem_is_member(u.id);
  if v is null then return null; end if;
  insert into public.petdam_temp_passwords as t(user_id, hash, expires_at) values (v, p_hash, now() + interval '10 minutes')
  on conflict (user_id) do update set hash = excluded.hash, expires_at = excluded.expires_at, tries = 0,
    sent = case when t.since < now() - interval '1 hour' then 1 else t.sent + 1 end,
    since = case when t.since < now() - interval '1 hour' then now() else t.since end
    where t.sent < 3 or t.since < now() - interval '1 hour'
  returning user_id into r;
  return r;
end $$;
-- 맞으면 한 번만 쓸 수 있게 지우고 사람의 번호를 준다. 5번까지만 넣어 볼 수 있다.
create function public.petdam_temp_use(p_email text, p_hash text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid; h text;
begin
  update public.petdam_temp_passwords t set tries = t.tries + 1 from auth.users u
    where u.id = t.user_id and lower(u.email) = lower(trim(p_email)) and t.hash is not null and t.expires_at > now() and t.tries < 5
    returning t.user_id, t.hash into v, h;
  if v is null or h is distinct from p_hash then return null; end if;
  update public.petdam_temp_passwords set hash = null where user_id = v;
  return v;
end $$;
revoke all on function public.petdam_temp_new(text, text), public.petdam_temp_use(text, text) from public, anon, authenticated;
grant execute on function public.petdam_temp_new(text, text), public.petdam_temp_use(text, text) to service_role;
