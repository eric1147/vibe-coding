-- 회원가입. 새 회원은 mem.accounts에만 넣는다. latte_photo_members에 넣으면 라떼 공간까지 열리므로 쓰지 않는다.
create table public.mem_settings(
  one boolean primary key default true check (one),
  signup_open boolean not null default false, mail_ready boolean not null default false,
  contact text not null default '' check (char_length(contact) <= 100),
  quota_mb int not null default 100 check (quota_mb between 10 and 100000));
insert into public.mem_settings default values;
alter table public.mem_settings enable row level security;
revoke all on public.mem_settings from anon, authenticated;
grant select on public.mem_settings to anon, authenticated;
grant all on public.mem_settings to service_role;
create policy s on public.mem_settings for select to anon, authenticated using (true);

create table mem.accounts(user_id uuid primary key references auth.users(id) on delete cascade, agreed_at timestamptz not null default now());
create table mem.find_log(at timestamptz not null default now(), ip text not null);
create index on mem.find_log(at);
alter table mem.accounts enable row level security;
alter table mem.find_log enable row level security;

create function mem.is_family(u uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.latte_photo_members m where m.user_id = u) $$;
create or replace function mem.approved() returns boolean language sql stable security definer set search_path = '' as
$$ select mem.is_family(mem.uid()) or exists(select 1 from mem.accounts a where a.user_id = mem.uid()) $$;
create function mem.used_bytes(u uuid) returns bigint language sql stable security definer set search_path = '' as
$$ select coalesce(sum((o.metadata->>'size')::bigint), 0)::bigint from storage.objects o where o.bucket_id = 'memory-media' and o.owner_id = u::text $$;
-- 기존 가족은 용량을 제한하지 않는다.
create function mem.has_room() returns boolean language sql stable security definer set search_path = '' as
$$ select mem.is_family(mem.uid()) or mem.used_bytes(mem.uid()) < (select s.quota_mb from public.mem_settings s) * 1048576::bigint $$;
alter policy "mem upload" on storage.objects with check (bucket_id = 'memory-media' and mem.can_write(mem.folder_pet(name)) and mem.has_room());

-- 로그인한 사람의 상태
create function public.mem_me() returns jsonb language sql stable security definer set search_path = '' as
$$ select jsonb_build_object('ok', mem.approved(), 'admin', mem.is_admin(), 'family', mem.is_family(mem.uid()), 'used', mem.used_bytes(mem.uid())) $$;
-- 메일을 확인한 새 회원의 가입을 마친다.
create function public.mem_signup(p_name text, p_agree boolean) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := mem.uid(); v_name text := trim(coalesce(p_name, ''));
begin
  if v is null or not exists(select 1 from auth.users u where u.id = v and u.email_confirmed_at is not null) then raise exception 'not confirmed'; end if;
  if mem.approved() then return; end if;
  if not (select s.signup_open from public.mem_settings s) then raise exception 'closed'; end if;
  if p_agree is not true then raise exception 'agree'; end if;
  if char_length(v_name) not between 1 and 20 then raise exception 'name'; end if;
  insert into public.mem_profiles(user_id, name) values (v, v_name) on conflict (user_id) do update set name = excluded.name;
  insert into mem.accounts(user_id) values (v);
end $$;
-- 아이디 찾기: 이름과 반려동물 이름이 모두 맞으면 가린 이메일만 돌려준다. 마구 찾지 못하게 횟수를 제한한다.
create function public.mem_find_id(p_name text, p_pet text) returns setof text language plpgsql security definer set search_path = '' as $$
declare v_ip text := left(coalesce(split_part(nullif(current_setting('request.headers', true), '')::json->>'x-forwarded-for', ',', 1), '?'), 60);
begin
  delete from mem.find_log where at < now() - interval '1 hour';
  if (select count(*) from mem.find_log l where l.ip = v_ip) >= 10 or (select count(*) from mem.find_log) >= 300 then raise exception 'too many'; end if;
  insert into mem.find_log(ip) values (v_ip);
  return query select distinct left(split_part(u.email, '@', 1), least(2, greatest(1, char_length(split_part(u.email, '@', 1)) - 2))) || '****@' || split_part(u.email, '@', 2)
    from public.mem_profiles p join auth.users u on u.id = p.user_id
    where lower(p.name) = lower(trim(p_name)) and exists(select 1 from public.mem_pets t where lower(t.name) = lower(trim(p_pet))
      and (t.owner_id = p.user_id or exists(select 1 from public.mem_members m where m.pet_id = t.id and m.user_id = p.user_id))) limit 5;
end $$;
-- 관리자: 가입 열고 닫기. 메일과 문의처가 준비되지 않으면 열 수 없다.
create function public.mem_set_signup(p_open boolean, p_contact text, p_quota int) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not mem.is_admin() then raise exception 'not allowed'; end if;
  if p_open and (not (select s.mail_ready from public.mem_settings s) or trim(coalesce(p_contact, '')) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then raise exception 'not ready'; end if;
  update public.mem_settings set signup_open = p_open, contact = trim(coalesce(p_contact, '')), quota_mb = p_quota where one;
end $$;
-- 탈퇴: 새 회원만. 사진 파일은 화면이 먼저 지우고, 자기 공간이 남아 있으면 멈춘다.
create function public.mem_quit() returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := mem.uid();
begin
  if v is null or mem.is_family(v) or not mem.approved() then raise exception 'not allowed'; end if;
  if exists(select 1 from public.mem_pets t where t.owner_id = v) or mem.used_bytes(v) > 0 then raise exception 'files left'; end if;
  delete from auth.users where id = v;
end $$;
-- 알림 함수(서비스 키)만 쓴다.
create function public.mem_is_member(p_user uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select mem.is_family(p_user) or exists(select 1 from mem.accounts a where a.user_id = p_user) $$;
revoke all on function mem.is_family(uuid), mem.used_bytes(uuid), mem.has_room() from public;
grant execute on function mem.has_room() to anon, authenticated, service_role;
revoke all on function public.mem_me(), public.mem_signup(text, boolean), public.mem_find_id(text, text), public.mem_set_signup(boolean, text, int), public.mem_quit(), public.mem_is_member(uuid) from public, anon, authenticated;
grant execute on function public.mem_me(), public.mem_signup(text, boolean), public.mem_set_signup(boolean, text, int), public.mem_quit() to authenticated;
grant execute on function public.mem_find_id(text, text) to anon, authenticated;
grant execute on function public.mem_is_member(uuid) to service_role;
