-- 비밀번호 힌트: 본인이 정한 질문에 맞게 답하면 본인이 적어 둔 힌트만 보여 준다. 로그인이나 비밀번호 변경은 되지 않는다.
-- 답은 비밀번호처럼 암호(bcrypt)로만 저장한다.
create table public.petdam_hints(
  user_id uuid primary key references auth.users(id) on delete cascade,
  question text not null check (char_length(question) between 2 and 60), answer text not null,
  hint text not null check (char_length(hint) between 1 and 60),
  tries int not null default 0, since timestamptz not null default now());
alter table public.petdam_hints enable row level security;
revoke all on public.petdam_hints from public, anon, authenticated;
grant select, insert, update, delete on public.petdam_hints to service_role;

-- 띄어쓰기·기호·대소문자를 무시하고, 학교 질문은 ‘○○고등학교’와 ‘○○고’와 ‘○○’을 같게 본다.
create function mem.hint_norm(q text, a text) returns text language sql immutable set search_path = '' as $$
  select case when q like '%학교%' then coalesce(nullif(regexp_replace(x, '(초등학교|중학교|고등학교|대학교|학교|초등|고등|초|중|고|대)$', ''), ''), x) else x end
  from (select regexp_replace(lower(normalize(coalesce(a, ''), NFC)), '[[:space:][:punct:]]', '', 'g') x) t $$;

create function public.petdam_hint_mine() returns jsonb language sql stable security definer set search_path = '' as
$$ select jsonb_build_object('question', h.question, 'hint', h.hint) from public.petdam_hints h where h.user_id = mem.uid() and mem.approved() $$;

-- 질문을 비우면 지운다. 힌트에 지금 비밀번호가 그대로 들어 있으면 저장하지 않는다.
create function public.petdam_hint_set(p_question text, p_answer text, p_hint text) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := mem.uid(); q text := trim(coalesce(p_question, '')); h text := trim(coalesce(p_hint, '')); a text; w text; enc text;
begin
  if v is null or not mem.approved() then raise exception 'not allowed'; end if;
  if q = '' then delete from public.petdam_hints where user_id = v; return; end if;
  a := mem.hint_norm(q, p_answer);
  if char_length(q) not between 2 and 60 or char_length(h) not between 1 and 60 or char_length(a) not between 1 and 40 then raise exception 'empty'; end if;
  select u.encrypted_password into enc from auth.users u where u.id = v;
  foreach w in array (array[h] || (regexp_split_to_array(h, '[[:space:]]+'))[1:12]) loop
    if coalesce(enc, '') <> '' and char_length(w) >= 6 and extensions.crypt(w, enc) = enc then raise exception 'password'; end if;
  end loop;
  insert into public.petdam_hints as t(user_id, question, answer, hint) values (v, q, extensions.crypt(a, extensions.gen_salt('bf', 8)), h)
  on conflict (user_id) do update set question = excluded.question, answer = excluded.answer, hint = excluded.hint, tries = 0, since = now();
end $$;

-- 로그인 전에 쓴다.
create function public.petdam_hint_question(p_email text) returns text language sql stable security definer set search_path = '' as
$$ select h.question from public.petdam_hints h join auth.users u on u.id = h.user_id where lower(u.email) = lower(trim(p_email)) $$;
-- 한 시간에 5번까지 답할 수 있다.
create function public.petdam_hint_answer(p_email text, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.petdam_hints;
begin
  update public.petdam_hints h set tries = case when h.since < now() - interval '1 hour' then 1 else h.tries + 1 end,
    since = case when h.since < now() - interval '1 hour' then now() else h.since end
    from auth.users u where u.id = h.user_id and lower(u.email) = lower(trim(p_email)) and (h.tries < 5 or h.since < now() - interval '1 hour')
    returning h.* into r;
  if r.user_id is null then return jsonb_build_object('left', 0); end if;
  if extensions.crypt(mem.hint_norm(r.question, left(p_answer, 100)), r.answer) = r.answer then
    update public.petdam_hints set tries = 0 where user_id = r.user_id;
    return jsonb_build_object('hint', r.hint);
  end if;
  return jsonb_build_object('left', 5 - r.tries);
end $$;
revoke all on function mem.hint_norm(text, text), public.petdam_hint_mine(), public.petdam_hint_set(text, text, text), public.petdam_hint_question(text), public.petdam_hint_answer(text, text) from public, anon, authenticated;
grant execute on function public.petdam_hint_mine(), public.petdam_hint_set(text, text, text) to authenticated;
grant execute on function public.petdam_hint_question(text), public.petdam_hint_answer(text, text) to anon, authenticated;
