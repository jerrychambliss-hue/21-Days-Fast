-- 21 Days Fast: a "Life Group Leader" tier. Leaders can make groups, but do not get the Pastor view.
-- Paste all of this into Supabase > SQL Editor and press Run. Safe to run more than once.

-- Who is a Life Group Leader. Nobody can read or change this table directly from the app.
create table if not exists public.group_leader_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.group_leader_accounts enable row level security;

create or replace function public.can_create_groups() returns boolean
language sql stable security definer set search_path = public as $$
  select public._is_staff() or exists (select 1 from public.group_leader_accounts where user_id = auth.uid());
$$;

-- Pastors and Life Group Leaders can create groups. The creator leads that group.
create or replace function public.group_create(nm text) returns table(id uuid, code text)
language plpgsql security definer set search_path = public as $$
declare c text; gid uuid; alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin
  if not public.can_create_groups() then raise exception 'not allowed'; end if;
  if char_length(btrim(coalesce(nm,''))) < 1 or char_length(btrim(nm)) > 60 then raise exception 'bad name'; end if;
  loop
    c := '';
    for i in 1..6 loop c := c || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1); end loop;
    exit when not exists (select 1 from public.groups g where g.code = c);
  end loop;
  insert into public.groups (name, code, created_by) values (btrim(nm), c, auth.uid()) returning groups.id into gid;
  insert into public.group_members (group_id, user_id, role) values (gid, auth.uid(), 'leader');
  return query select gid, c;
end $$;

-- Only pastors can add, list or remove Life Group Leaders.
create or replace function public.staff_add_group_leader(em text) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid; nm text;
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(btrim(em));
  if uid is null then raise exception 'no such account'; end if;
  insert into public.group_leader_accounts (user_id) values (uid) on conflict do nothing;
  select coalesce(nullif(p.name, ''), btrim(em)) into nm from public.profiles p where p.user_id = uid;
  return coalesce(nm, btrim(em));
end $$;

create or replace function public.staff_group_leader_list()
returns table(uid uuid, name text, email text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  return query
    select l.user_id, coalesce(p.name, '')::text, u.email::text
    from public.group_leader_accounts l
    join auth.users u on u.id = l.user_id
    left join public.profiles p on p.user_id = l.user_id
    order by 2, 3;
end $$;

create or replace function public.staff_remove_group_leader(who uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  delete from public.group_leader_accounts where user_id = who;
end $$;

revoke all on function public.can_create_groups(), public.group_create(text), public.staff_add_group_leader(text),
  public.staff_group_leader_list(), public.staff_remove_group_leader(uuid) from public, anon;
grant execute on function public.can_create_groups(), public.group_create(text), public.staff_add_group_leader(text),
  public.staff_group_leader_list(), public.staff_remove_group_leader(uuid) to authenticated;
-- Pastors find people by name (email is shown so two people with the same name can be told apart).
create or replace function public.staff_search_accounts(q text)
returns table(uid uuid, name text, email text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  if char_length(btrim(coalesce(q,''))) < 2 then return; end if;
  return query
    select p.user_id, p.name::text, u.email::text
    from public.profiles p join auth.users u on u.id = p.user_id
    where strpos(lower(p.name), lower(btrim(q))) > 0
    order by p.name, u.email limit 20;
end $$;

create or replace function public.staff_add_pastor_id(who uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  insert into public.staff (user_id) values (who) on conflict do nothing;
end $$;

create or replace function public.staff_add_group_leader_id(who uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_staff() then raise exception 'not allowed'; end if;
  insert into public.group_leader_accounts (user_id) values (who) on conflict do nothing;
end $$;

revoke all on function public.staff_search_accounts(text), public.staff_add_pastor_id(uuid), public.staff_add_group_leader_id(uuid) from public, anon;
grant execute on function public.staff_search_accounts(text), public.staff_add_pastor_id(uuid), public.staff_add_group_leader_id(uuid) to authenticated;

notify pgrst, 'reload schema';
