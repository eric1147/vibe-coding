-- 관리자 운영 현황. 계정 정보와 숫자만 돌려주며, 다른 회원의 공간 이름·사진·글은 넣지 않는다.
create function public.mem_admin_stats() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not mem.is_admin() then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'at', now(),
    'db', pg_database_size(current_database()),
    'files', (select jsonb_build_object('n', count(*), 'bytes', coalesce(sum((o.metadata->>'size')::bigint), 0), 'videos', count(*) filter (where o.metadata->>'mimetype' like 'video/%')) from storage.objects o),
    'pets', (select jsonb_build_object('all', count(*), 'dog', count(*) filter (where kind = 'dog'), 'cat', count(*) filter (where kind = 'cat'), 'memorial', count(*) filter (where memorial), 'open', count(*) filter (where vis = 'all'), 'hidden', count(*) filter (where hidden)) from public.mem_pets),
    'items', (select coalesce(jsonb_object_agg(x.type, x.n), '{}') from (select type, count(*) n from public.mem_items where trashed_at is null group by type) x),
    'trash', (select count(*) from public.mem_items where trashed_at is not null),
    'comments', (select count(*) from public.mem_comments), 'words', (select count(*) from public.mem_words),
    'waiting', (select count(*) from auth.users u where not exists(select 1 from public.latte_photo_members m where m.user_id = u.id) and not exists(select 1 from mem.accounts a where a.user_id = u.id)),
    'days', (select jsonb_agg(jsonb_build_object('d', d::date, 'items', (select count(*) from public.mem_items i where (i.created_at at time zone 'Asia/Seoul')::date = d::date), 'joins', (select count(*) from mem.accounts a where (a.agreed_at at time zone 'Asia/Seoul')::date = d::date)) order by d)
      from generate_series((now() at time zone 'Asia/Seoul')::date - 13, (now() at time zone 'Asia/Seoul')::date, interval '1 day') d),
    'users', (select coalesce(jsonb_agg(x order by x.role, x.joined), '[]') from (
      select coalesce(p.name, '') as name, u.email, case when m.is_admin then 0 when m.user_id is not null then 1 else 2 end as role, coalesce(m.granted_at, a.agreed_at) as joined, u.last_sign_in_at as login,
        (select count(*) from public.mem_pets t where t.owner_id = u.id) as pets, (select count(*) from public.mem_items i where i.by_id = u.id and i.trashed_at is null) as items,
        (select max(i.created_at) from public.mem_items i where i.by_id = u.id) as last_item,
        (select coalesce(sum((o.metadata->>'size')::bigint), 0) from storage.objects o where o.owner_id = u.id::text) as bytes, (select count(*) from public.latte_push_subscriptions s where s.user_id = u.id) as devices
      from auth.users u left join public.latte_photo_members m on m.user_id = u.id left join mem.accounts a on a.user_id = u.id left join public.mem_profiles p on p.user_id = u.id
      where m.user_id is not null or a.user_id is not null) x));
end $$;
revoke all on function public.mem_admin_stats() from public, anon, authenticated;
grant execute on function public.mem_admin_stats() to authenticated;
