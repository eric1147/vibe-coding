-- 시험용 서버(petdam-test)에만 쓴다. 운영 서버의 옛 기본 표를 같은 모양으로 만든다. 자료는 없다.
create table public.latte_photo_members(
  user_id uuid not null,
  granted_at timestamp with time zone not null default now(),
  is_admin boolean not null default false,
  PRIMARY KEY (user_id),
  FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE);
alter table public.latte_photo_members enable row level security;
grant all on public.latte_photo_members to service_role;
grant select, insert, update, delete on public.latte_photo_members to authenticated;
create table public.latte_shared_photos(
  id uuid not null default gen_random_uuid(),
  owner_id uuid not null default auth.uid(),
  object_path text not null,
  caption text not null default ''::text,
  category text not null default '일상'::text,
  photo_date date not null default CURRENT_DATE,
  created_at timestamp with time zone not null default now(),
  CHECK (((length(object_path) >= 73) AND (length(object_path) <= 96))),
  CHECK ((char_length(caption) <= 160)),
  CHECK ((category = ANY (ARRAY['일상'::text, '특별한 날'::text, '산책'::text, '앨범'::text]))),
  PRIMARY KEY (id),
  UNIQUE (object_path),
  FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE);
alter table public.latte_shared_photos enable row level security;
grant all on public.latte_shared_photos to service_role;
grant select, insert, update, delete on public.latte_shared_photos to authenticated;
create table public.latte_family_records(
  owner_id uuid not null default auth.uid(),
  record_key text not null,
  kind text not null,
  record_date date not null,
  payload jsonb not null default '{}'::jsonb,
  photo_paths text[] not null default '{}'::text[],
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  CHECK (((length(record_key) >= 1) AND (length(record_key) <= 128))),
  CHECK ((kind = ANY (ARRAY['daily'::text, 'special'::text, 'walk'::text, 'letter'::text, 'profile'::text, 'like'::text]))),
  CHECK (((jsonb_typeof(payload) = 'object'::text) AND (octet_length((payload)::text) <= 24000))),
  CHECK ((cardinality(photo_paths) <= 10)),
  PRIMARY KEY (owner_id, record_key),
  FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE);
alter table public.latte_family_records enable row level security;
grant all on public.latte_family_records to service_role;
grant select, insert, update, delete on public.latte_family_records to authenticated;
create policy "Latte signed-in member upload" on storage.objects for INSERT to authenticated with check (((bucket_id = 'latte-public-photos'::text) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid)))) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (array_length(storage.foldername(name), 1) = 1) AND (storage.filename(name) ~ '^[0-9a-f-]{36}\.jpg$'::text)));
create policy "Latte member list own files for removal" on storage.objects for SELECT to authenticated using (((bucket_id = 'latte-public-photos'::text) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Latte member delete own files" on storage.objects for DELETE to authenticated using (((bucket_id = 'latte-public-photos'::text) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Members can check own permission" on public.latte_photo_members for SELECT to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy "Signed-in members add their own photos" on public.latte_shared_photos for INSERT to authenticated with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid)))) AND (split_part(object_path, '/'::text, 1) = (( SELECT auth.uid() AS uid))::text) AND (split_part(object_path, '/'::text, 2) ~ '^[0-9a-f-]{36}\.jpg$'::text) AND (array_length(string_to_array(object_path, '/'::text), 1) = 2)));
create policy "Latte admin can delete public photo records" on public.latte_shared_photos for DELETE to authenticated using (((NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE ((m.user_id = ( SELECT auth.uid() AS uid)) AND m.is_admin)))));
create policy "Latte admin may select album files" on storage.objects for SELECT to authenticated using (((bucket_id = 'latte-public-photos'::text) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE ((m.user_id = ( SELECT auth.uid() AS uid)) AND m.is_admin)))));
create policy "Latte admin may delete album files" on storage.objects for DELETE to authenticated using (((bucket_id = 'latte-public-photos'::text) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE ((m.user_id = ( SELECT auth.uid() AS uid)) AND m.is_admin)))));
create policy "Signed-in accounts can view Latte photos" on public.latte_shared_photos for SELECT to authenticated using (((NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Signed-in accounts can view Latte album files" on storage.objects for SELECT to authenticated using (((bucket_id = 'latte-public-photos'::text) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Members delete only their own records" on public.latte_shared_photos for DELETE to authenticated using (((owner_id = ( SELECT auth.uid() AS uid)) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Approved family read records" on public.latte_family_records for SELECT to authenticated using (((NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Approved family create own records" on public.latte_family_records for INSERT to authenticated with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Approved family edit own records" on public.latte_family_records for UPDATE to authenticated using (((owner_id = ( SELECT auth.uid() AS uid)) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid)))))) with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Approved family delete own records" on public.latte_family_records for DELETE to authenticated using (((owner_id = ( SELECT auth.uid() AS uid)) AND (NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE (m.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Approved administrator edits family records" on public.latte_family_records for UPDATE to authenticated using (((NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE ((m.user_id = ( SELECT auth.uid() AS uid)) AND m.is_admin))))) with check (((NOT COALESCE(( SELECT ((auth.jwt() ->> 'is_anonymous'::text))::boolean AS bool), false)) AND (EXISTS ( SELECT 1
   FROM latte_photo_members m
  WHERE ((m.user_id = ( SELECT auth.uid() AS uid)) AND m.is_admin)))));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values ('latte-public-photos','latte-public-photos',false,4194304,array['image/jpeg']);
