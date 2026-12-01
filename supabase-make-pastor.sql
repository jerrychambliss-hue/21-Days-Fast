-- 21 Days Fast: let pastors make other pastors from inside the app.
-- Paste all of this into Supabase > SQL Editor and press Run. Safe to run more than once.
-- Only someone who is already a pastor can use these. The person must first create an account in the app.

create or replace function public.staff_add_pastor(em text) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid; nm text;
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(btrim(em));
  if uid is null then raise exception 'no such account'; end if;
  insert into public.staff (user_id) values (uid) on conflict do nothing;
  select coalesce(nullif(p.name, ''), btrim(em)) into nm from public.profiles p where p.user_id = uid;
  return coalesce(nm, btrim(em));
end $$;

create or replace function public.staff_list()
returns table(name text, email text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  return query
    select coalesce(p.name, '')::text, u.email::text
    from public.staff s
    join auth.users u on u.id = s.user_id
    left join public.profiles p on p.user_id = s.user_id
    order by 1, 2;
end $$;

revoke all on function public.staff_add_pastor(text), public.staff_list() from public, anon;
grant execute on function public.staff_add_pastor(text), public.staff_list() to authenticated;
notify pgrst, 'reload schema';
