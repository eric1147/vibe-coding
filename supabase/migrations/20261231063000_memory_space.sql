-- 추억 공간. 기존 latte_* 표와 파일은 바꾸지 않고, 새 표에 복사해 잇는다.
-- 쓰기는 관리자가 등록한 가족 계정(latte_photo_members)만 할 수 있다.
create schema if not exists mem;
revoke all on schema mem from public;
grant usage on schema mem to anon, authenticated;

create table public.mem_profiles(
  user_id uuid primary key references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  nophoto boolean not null default false, noday boolean not null default false,
  seen_at timestamptz not null default now(), created_at timestamptz not null default now());
create table public.mem_pets(
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind text not null check (kind in ('dog','cat','rabbit','hamster','bird','etc')),
  name text not null check (char_length(name) between 1 and 20),
  born date, met date, gone date, memorial boolean not null default false,
  birthday text not null default 'soft' check (birthday in ('soft','off')),
  intro text not null default '' check (char_length(intro) <= 200),
  likes jsonb not null default '[]' check (jsonb_typeof(likes) = 'array' and octet_length(likes::text) <= 2000),
  cover jsonb check (octet_length(cover::text) <= 500),
  vis text not null default 'family' check (vis in ('me','family','all')),
  hidden boolean not null default false, created_at timestamptz not null default now());
create table public.mem_members(
  pet_id uuid not null references public.mem_pets(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  added_at timestamptz not null default now(), primary key (pet_id, user_id));
create table public.mem_invites(
  pet_id uuid primary key references public.mem_pets(id) on delete cascade,
  code text not null unique check (code ~ '^[A-Z0-9]{10}$'));
create table public.mem_items(
  id uuid primary key default gen_random_uuid(),
  pet_id uuid not null references public.mem_pets(id) on delete cascade,
  by_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  type text not null check (type in ('photo','special','day','letter','walk')),
  date date not null, time text not null default '' check (char_length(time) <= 5),
  title text not null default '' check (char_length(title) <= 160),
  text text not null default '' check (char_length(text) <= 5000),
  place text not null default '' check (char_length(place) <= 60),
  min integer check (min between 0 and 1440), km numeric check (km between 0 and 100),
  path jsonb check (octet_length(path::text) <= 12000),
  media jsonb not null default '[]' check (jsonb_typeof(media) = 'array' and jsonb_array_length(media) <= 40 and octet_length(media::text) <= 12000),
  legacy_key text check (char_length(legacy_key) <= 128),
  trashed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table public.mem_routes(
  item_id uuid primary key references public.mem_items(id) on delete cascade,
  route jsonb not null check (jsonb_typeof(route) = 'array' and octet_length(route::text) <= 16000));
create table public.mem_comments(
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.mem_items(id) on delete cascade,
  by_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  text text not null check (char_length(text) between 1 and 300), created_at timestamptz not null default now());
create table public.mem_words(
  id uuid primary key default gen_random_uuid(),
  pet_id uuid not null references public.mem_pets(id) on delete cascade,
  by_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  text text not null check (char_length(text) between 1 and 200), created_at timestamptz not null default now());
create table public.mem_reports(
  id uuid primary key default gen_random_uuid(),
  pet_id uuid not null references public.mem_pets(id) on delete cascade,
  word_id uuid references public.mem_words(id) on delete cascade,
  by_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  reason text not null check (char_length(reason) between 1 and 100),
  done boolean not null default false, created_at timestamptz not null default now());
create table mem.imported(key text primary key);
create table mem.legacy_files(path text primary key, pet_id uuid not null references public.mem_pets(id) on delete cascade);
create index on public.mem_pets(owner_id);
create index on public.mem_members(user_id);
create index on public.mem_items(pet_id, date);
create index on public.mem_items(by_id);
create index on public.mem_comments(item_id);
create index on public.mem_comments(by_id);
create index on public.mem_words(pet_id);
create index on public.mem_words(by_id);
create index on public.mem_reports(pet_id);

create function mem.uid() returns uuid language sql stable set search_path = '' as
$$ select case when coalesce((auth.jwt()->>'is_anonymous')::boolean, false) then null else auth.uid() end $$;
create function mem.approved() returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.latte_photo_members m where m.user_id = mem.uid()) $$;
create function mem.is_admin() returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.latte_photo_members m where m.user_id = mem.uid() and m.is_admin) $$;
create function mem.owns(p uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.mem_pets t where t.id = p and t.owner_id = mem.uid()) and mem.approved() $$;
create function mem.can_write(p uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select mem.approved() and exists(select 1 from public.mem_pets t where t.id = p and (t.owner_id = mem.uid()
   or (t.vis <> 'me' and exists(select 1 from public.mem_members m where m.pet_id = p and m.user_id = mem.uid())))) $$;
create function mem.can_see(p uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select mem.can_write(p) or exists(select 1 from public.mem_pets t where t.id = p and t.vis = 'all' and (not t.hidden or mem.is_admin())) $$;
create function mem.item_pet(i uuid) returns uuid language sql stable security definer set search_path = '' as
$$ select t.pet_id from public.mem_items t where t.id = i $$;
create function mem.see_item(i uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.mem_items t where t.id = i and mem.can_see(t.pet_id) and (t.trashed_at is null or mem.can_write(t.pet_id))) $$;
create function mem.edit_item(i uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.mem_items t where t.id = i and (mem.owns(t.pet_id) or (t.by_id = mem.uid() and mem.can_write(t.pet_id)))) $$;
create function mem.known(u uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select u = mem.uid() or mem.is_admin()
   or exists(select 1 from public.mem_pets t where t.owner_id = u and mem.can_see(t.id))
   or exists(select 1 from public.mem_members t where t.user_id = u and mem.can_see(t.pet_id))
   or exists(select 1 from public.mem_words t where t.by_id = u and mem.can_see(t.pet_id))
   or exists(select 1 from public.mem_items t where t.by_id = u and mem.can_see(t.pet_id))
   or exists(select 1 from public.mem_comments c join public.mem_items t on t.id = c.item_id where c.by_id = u and mem.can_see(t.pet_id)) $$;
create function mem.word_pet(w uuid) returns uuid language sql stable security definer set search_path = '' as
$$ select t.pet_id from public.mem_words t where t.id = w $$;
create function mem.folder_pet(n text) returns uuid language sql immutable set search_path = '' as
$$ select case when n ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f-]{36}\.(jpg|mp4|webm|mov)$' then split_part(n, '/', 1)::uuid end $$;
create function mem.see_legacy(n text) returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from mem.legacy_files f where f.path = n and mem.can_see(f.pet_id)) $$;

alter table public.mem_profiles enable row level security;
alter table public.mem_pets enable row level security;
alter table public.mem_members enable row level security;
alter table public.mem_invites enable row level security;
alter table public.mem_items enable row level security;
alter table public.mem_routes enable row level security;
alter table public.mem_comments enable row level security;
alter table public.mem_words enable row level security;
alter table public.mem_reports enable row level security;
alter table mem.imported enable row level security;
alter table mem.legacy_files enable row level security;
revoke all on public.mem_profiles, public.mem_pets, public.mem_members, public.mem_invites, public.mem_items, public.mem_routes, public.mem_comments, public.mem_words, public.mem_reports from anon, authenticated;
grant select on public.mem_pets, public.mem_items, public.mem_comments, public.mem_words to anon, authenticated;
grant select (user_id, name) on public.mem_profiles to anon;
grant select on public.mem_profiles, public.mem_members, public.mem_invites, public.mem_routes, public.mem_reports to authenticated;
grant update (name, nophoto, noday, seen_at) on public.mem_profiles to authenticated;
grant insert (id, owner_id, kind, name, born, met, gone, memorial, birthday, intro, likes, cover, vis), delete on public.mem_pets to authenticated;
grant update (kind, name, born, met, gone, memorial, birthday, intro, likes, cover, vis) on public.mem_pets to authenticated;
grant delete on public.mem_members to authenticated;
grant insert, update (code) on public.mem_invites to authenticated;
grant insert, delete on public.mem_items to authenticated;
grant update (date, time, title, text, place, min, km, path, media, trashed_at, updated_at) on public.mem_items to authenticated;
grant insert, delete on public.mem_routes to authenticated;
grant insert (id, item_id, by_id, text), delete on public.mem_comments to authenticated;
grant insert (id, pet_id, by_id, text), delete on public.mem_words to authenticated;
grant insert (id, pet_id, word_id, by_id, reason) on public.mem_reports to authenticated;
grant all on public.mem_profiles, public.mem_pets, public.mem_members, public.mem_invites, public.mem_items, public.mem_routes, public.mem_comments, public.mem_words, public.mem_reports to service_role;

create policy s on public.mem_profiles for select to anon, authenticated using (mem.known(user_id));
create policy u on public.mem_profiles for update to authenticated using (user_id = mem.uid()) with check (user_id = mem.uid());
create policy s on public.mem_pets for select to anon, authenticated using (mem.can_see(id));
create policy i on public.mem_pets for insert to authenticated with check (owner_id = mem.uid() and mem.approved());
create policy u on public.mem_pets for update to authenticated using (mem.owns(id)) with check (owner_id = mem.uid());
create policy d on public.mem_pets for delete to authenticated using (mem.owns(id) and not exists(select 1 from public.mem_members m where m.pet_id = id));
create policy s on public.mem_members for select to authenticated using (mem.can_write(pet_id));
create policy d on public.mem_members for delete to authenticated using (mem.owns(pet_id) or user_id = mem.uid());
create policy s on public.mem_invites for select to authenticated using (mem.owns(pet_id));
create policy i on public.mem_invites for insert to authenticated with check (mem.owns(pet_id));
create policy u on public.mem_invites for update to authenticated using (mem.owns(pet_id)) with check (mem.owns(pet_id));
create policy s on public.mem_items for select to anon, authenticated using (mem.can_see(pet_id) and (trashed_at is null or mem.can_write(pet_id)));
create policy i on public.mem_items for insert to authenticated with check (by_id = mem.uid() and mem.can_write(pet_id));
create policy u on public.mem_items for update to authenticated using (mem.owns(pet_id) or (by_id = mem.uid() and mem.can_write(pet_id))) with check (mem.owns(pet_id) or (by_id = mem.uid() and mem.can_write(pet_id)));
create policy d on public.mem_items for delete to authenticated using (mem.owns(pet_id) or (by_id = mem.uid() and mem.can_write(pet_id)));
create policy s on public.mem_routes for select to authenticated using (mem.can_write(mem.item_pet(item_id)));
create policy i on public.mem_routes for insert to authenticated with check (mem.edit_item(item_id));
create policy d on public.mem_routes for delete to authenticated using (mem.edit_item(item_id));
create policy s on public.mem_comments for select to anon, authenticated using (mem.see_item(item_id));
create policy i on public.mem_comments for insert to authenticated with check (by_id = mem.uid() and mem.can_write(mem.item_pet(item_id)));
create policy d on public.mem_comments for delete to authenticated using (by_id = mem.uid() or mem.owns(mem.item_pet(item_id)));
create policy s on public.mem_words for select to anon, authenticated using (mem.can_see(pet_id));
create policy i on public.mem_words for insert to authenticated with check (by_id = mem.uid() and mem.approved() and mem.can_see(pet_id) and exists(select 1 from public.mem_pets p where p.id = pet_id and p.vis = 'all'));
create policy d on public.mem_words for delete to authenticated using (by_id = mem.uid() or mem.owns(pet_id));
create policy s on public.mem_reports for select to authenticated using (mem.is_admin());
create policy i on public.mem_reports for insert to authenticated with check (by_id = mem.uid() and mem.approved() and mem.can_see(pet_id) and (word_id is null or mem.word_pet(word_id) = pet_id));

create function public.mem_join(p_code text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not mem.approved() then raise exception 'not allowed'; end if;
  select i.pet_id into v from public.mem_invites i join public.mem_pets t on t.id = i.pet_id where i.code = upper(trim(p_code)) and t.vis <> 'me';
  if v is null then return null; end if;
  if not mem.owns(v) then insert into public.mem_members(pet_id, user_id) values (v, mem.uid()) on conflict do nothing; end if;
  return v;
end $$;
create function public.mem_moderate(p_report uuid, p_action text) returns void language plpgsql security definer set search_path = '' as $$
declare r public.mem_reports;
begin
  if not mem.is_admin() then raise exception 'not allowed'; end if;
  select * into r from public.mem_reports where id = p_report;
  if r.id is null then return; end if;
  if p_action = 'hide' then update public.mem_pets set hidden = true where id = r.pet_id; update public.mem_reports set done = true where pet_id = r.pet_id and word_id is null;
  elsif p_action = 'dropword' then delete from public.mem_words where id = r.word_id;
  elsif p_action = 'okay' then update public.mem_reports set done = true where id = r.id;
  else raise exception 'action'; end if;
end $$;
create function public.mem_unhide(p_pet uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not mem.is_admin() then raise exception 'not allowed'; end if;
  update public.mem_pets set hidden = false where id = p_pet;
end $$;
revoke all on function public.mem_join(text), public.mem_moderate(uuid, text), public.mem_unhide(uuid) from public, anon;
grant execute on function public.mem_join(text), public.mem_moderate(uuid, text), public.mem_unhide(uuid) to authenticated;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('memory-media', 'memory-media', false, 52428800, array['image/jpeg','video/mp4','video/webm','video/quicktime']);
create policy "mem view" on storage.objects for select to anon, authenticated using (bucket_id = 'memory-media' and mem.can_see(mem.folder_pet(name)));
create policy "mem upload" on storage.objects for insert to authenticated with check (bucket_id = 'memory-media' and mem.can_write(mem.folder_pet(name)));
create policy "mem delete" on storage.objects for delete to authenticated using (bucket_id = 'memory-media' and (mem.owns(mem.folder_pet(name)) or (owner_id = mem.uid()::text and mem.can_write(mem.folder_pet(name)))));
create policy "mem view legacy" on storage.objects for select to anon, authenticated using (bucket_id = 'latte-public-photos' and mem.see_legacy(name));

-- 기존 라떼 기록을 새 표로 복사한다. 이미 복사한 것은 건너뛰므로 여러 번 실행해도 된다.
create function mem.import_latte() returns text language plpgsql security definer set search_path = '' as $$
declare v_pet constant uuid := '1a77e000-0000-4000-8000-000000000001'; v_owner uuid; r record; v_id uuid; n int := 0;
begin
  insert into public.mem_profiles(user_id, name) select m.user_id, left(coalesce(nullif(split_part(u.email, '@', 1), ''), '가족'), 40) from public.latte_photo_members m join auth.users u on u.id = m.user_id on conflict do nothing;
  if not exists(select 1 from mem.imported where key = 'pet') then
    select user_id into strict v_owner from public.latte_photo_members where is_admin order by granted_at limit 1;
    insert into public.mem_pets(id, owner_id, kind, name, born, met, intro, likes, cover, vis)
    select v_pet, v_owner, 'dog', '라떼',
      (select nullif(payload->>'birth', '')::date from public.latte_family_records where kind = 'profile' order by updated_at desc limit 1),
      (select nullif(payload->>'met', '')::date from public.latte_family_records where kind = 'profile' order by updated_at desc limit 1),
      '', '["동네 산책","테니스공","물놀이"]', '{"id":"asset:latte","k":"img","fit":1}', 'family';
    insert into public.mem_invites values (v_pet, upper(substr(md5(gen_random_uuid()::text), 1, 10)));
    insert into mem.imported values ('pet');
  end if;
  if not exists(select 1 from public.mem_pets where id = v_pet) then return 'no pet'; end if;
  insert into public.mem_members(pet_id, user_id) select v_pet, m.user_id from public.latte_photo_members m
    where not exists(select 1 from public.mem_pets p where p.id = v_pet and p.owner_id = m.user_id) and not exists(select 1 from mem.imported i where i.key = 'm:' || m.user_id);
  insert into mem.imported select 'm:' || user_id from public.latte_photo_members on conflict do nothing;
  insert into mem.legacy_files(path, pet_id) select object_path, v_pet from public.latte_shared_photos on conflict do nothing;
  for r in select f.* from public.latte_family_records f where f.kind in ('daily','special','walk','letter') and not exists(select 1 from mem.imported i where i.key = 'r:' || f.owner_id || ':' || f.record_key) loop
    v_id := md5(r.owner_id || ':' || r.record_key)::uuid;
    insert into public.mem_items(id, pet_id, by_id, type, date, time, title, text, place, min, km, media, legacy_key, created_at, updated_at)
    values (v_id, v_pet, r.owner_id, case r.kind when 'daily' then 'day' else r.kind end, r.record_date, left(coalesce(r.payload->>'time', ''), 5),
      left(coalesce(nullif(r.payload->>'title', ''), r.payload->>'tag', ''), 160), coalesce(r.payload->>'memo', ''), left(coalesce(r.payload->>'place', ''), 60),
      case when r.kind = 'walk' then round(coalesce(nullif(r.payload->>'min', '')::numeric, 0))::int end, case when r.kind = 'walk' then coalesce(nullif(r.payload->>'km', '')::numeric, 0) end,
      coalesce((select jsonb_agg(jsonb_build_object('id', 'old:' || p, 'k', 'img') order by o) from unnest(r.photo_paths) with ordinality x(p, o)), '[]'), r.record_key, r.created_at, r.updated_at);
    if r.kind = 'walk' and jsonb_typeof(r.payload->'route') = 'array' then insert into public.mem_routes values (v_id, r.payload->'route'); end if;
    insert into mem.imported values ('r:' || r.owner_id || ':' || r.record_key);
    insert into mem.imported select 'p:' || p from unnest(r.photo_paths) p on conflict do nothing;
    n := n + 1;
  end loop;
  for r in select f.owner_id, f.created_at, f.photo_date, min(f.caption) caption, bool_or(f.category = '특별한 날') special, array_agg(f.object_path order by right(f.object_path, 5), f.object_path) paths
    from public.latte_shared_photos f where not exists(select 1 from mem.imported i where i.key = 'p:' || f.object_path) group by 1, 2, 3 loop
    insert into public.mem_items(id, pet_id, by_id, type, date, title, media, created_at, updated_at)
    values (md5(r.paths[1])::uuid, v_pet, r.owner_id, case when r.special then 'special' else 'photo' end, r.photo_date, r.caption,
      (select jsonb_agg(jsonb_build_object('id', 'old:' || p, 'k', 'img') order by o) from unnest(r.paths) with ordinality x(p, o)), r.created_at, r.created_at);
    insert into mem.imported select 'p:' || p from unnest(r.paths) p;
    n := n + 1;
  end loop;
  return n || ' imported';
end $$;
-- 관리자가 가족 계정을 새로 등록하면 라떼 공간에도 바로 들어간다.
create function mem.on_member() returns trigger language plpgsql security definer set search_path = '' as $$ begin perform mem.import_latte(); return null; end $$;
create trigger mem_member_added after insert on public.latte_photo_members for each statement execute function mem.on_member();
revoke all on all functions in schema mem from public;
grant execute on function mem.uid(), mem.approved(), mem.is_admin(), mem.owns(uuid), mem.can_write(uuid), mem.can_see(uuid), mem.item_pet(uuid), mem.see_item(uuid), mem.edit_item(uuid), mem.known(uuid), mem.word_pet(uuid), mem.folder_pet(text), mem.see_legacy(text) to anon, authenticated, service_role;
select mem.import_latte();
