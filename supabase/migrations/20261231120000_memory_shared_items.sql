-- 한 기록을 여러 반려동물이 함께 갖게 한다. 볼 수 있는 사람은 지금처럼 pet_id(기준 공간)로만 정하고, also는 함께 나온 아이를 적는 칸이다.
alter table public.mem_items add column also uuid[] not null default '{}';
grant update (also) on public.mem_items to authenticated;
create function mem.openness(p uuid) returns int language sql stable security definer set search_path = '' as
$$ select case t.vis when 'me' then 0 when 'family' then 1 else 2 end from public.mem_pets t where t.id = p $$;
-- 새로 더하는 아이는 쓸 수 있는 공간이어야 하고, 기준 공간보다 좁게 공개한 아이는 더할 수 없다.
create function mem.check_also() returns trigger language plpgsql security definer set search_path = '' as $$
declare v uuid[] := new.also; v_new uuid[];
begin
  if tg_op = 'UPDATE' and new.also = old.also then return new; end if;
  if cardinality(v) > 20 or array_position(v, null) is not null or new.pet_id = any(v)
     or cardinality(v) <> (select count(distinct x) from unnest(v) x) then raise exception 'also'; end if;
  select coalesce(array_agg(x), '{}') into v_new from unnest(v) x where tg_op = 'INSERT' or not x = any(old.also);
  if exists(select 1 from unnest(v_new) x where not mem.can_write(x) or mem.openness(x) < mem.openness(new.pet_id)) then raise exception 'also not allowed'; end if;
  return new;
end $$;
create trigger mem_check_also before insert or update of also on public.mem_items for each row execute function mem.check_also();
-- 함께 나온 아이의 공간을 지워도 다른 아이의 기록은 남긴다.
create function mem.drop_also() returns trigger language plpgsql security definer set search_path = '' as $$
begin update public.mem_items set also = array_remove(also, old.id) where old.id = any(also); return null; end $$;
create trigger mem_drop_also after delete on public.mem_pets for each row execute function mem.drop_also();
revoke all on function mem.openness(uuid), mem.check_also(), mem.drop_also() from public;
