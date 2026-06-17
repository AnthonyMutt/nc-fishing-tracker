-- ===========================================================================
--  NC Fishing Tracker - ONE-SHOT DATABASE SETUP
--  HOW TO RUN:
--    1. In THIS Notepad window: press Ctrl+A (select all), then Ctrl+C (copy).
--    2. Go to supabase.com -> your project -> SQL Editor -> New query.
--    3. Click the big box, press Ctrl+V (paste), then click RUN.
--  Safe to run as many times as you like. It never deletes data.
--  This creates the missing invite_to_crew function (fixes the invite error).
-- ===========================================================================


-- SECTION 1 - trackers (each user's catches + tackle graveyard)
create table if not exists public.trackers (
  user_id      uuid        primary key references auth.users (id) on delete cascade,
  display_name text,
  caught       jsonb       not null default '{}'::jsonb,
  shame        jsonb       not null default '{"lures": 0, "rods": 0}'::jsonb,
  updated_at   timestamptz not null default now()
);

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trackers_touch_updated_at on public.trackers;
create trigger trackers_touch_updated_at
  before update on public.trackers
  for each row execute function public.touch_updated_at();

alter table public.trackers enable row level security;

drop policy if exists "read own tracker" on public.trackers;
create policy "read own tracker"   on public.trackers for select using (auth.uid() = user_id);
drop policy if exists "insert own tracker" on public.trackers;
create policy "insert own tracker" on public.trackers for insert with check (auth.uid() = user_id);
drop policy if exists "update own tracker" on public.trackers;
create policy "update own tracker" on public.trackers for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "delete own tracker" on public.trackers;
create policy "delete own tracker" on public.trackers for delete using (auth.uid() = user_id);


-- SECTION 2 - profiles + signup trigger (creates BOTH a profile and a tracker)
create table if not exists public.profiles (
  id         uuid        primary key references auth.users (id) on delete cascade,
  username   text,
  email      text,
  phone      text,
  created_at timestamptz not null default now()
);

create unique index if not exists profiles_username_lower_idx
  on public.profiles (lower(username)) where username is not null;

alter table public.profiles enable row level security;

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile"   on public.profiles for select using (auth.uid() = id);
drop policy if exists "insert own profile" on public.profiles;
create policy "insert own profile" on public.profiles for insert with check (auth.uid() = id);
drop policy if exists "update own profile" on public.profiles;
create policy "update own profile" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);

create or replace function public.username_available(name text)
returns boolean language sql security definer set search_path = public as $$
  select not exists (select 1 from public.profiles where lower(username) = lower(name));
$$;
grant execute on function public.username_available(text) to anon, authenticated;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, username, email, phone)
  values (new.id, new.raw_user_meta_data->>'username', new.email, new.raw_user_meta_data->>'phone')
  on conflict (id) do nothing;

  insert into public.trackers (user_id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1)))
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();


-- SECTION 3 - crews + invite_to_crew (the function the site was missing)
create table if not exists public.crews (
  id         uuid        primary key default gen_random_uuid(),
  name       text        not null,
  owner_id   uuid        not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.crew_members (
  crew_id   uuid        not null references public.crews (id) on delete cascade,
  user_id   uuid        not null references auth.users (id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (crew_id, user_id),
  unique (user_id)
);

create or replace function public.in_crew(c uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.crew_members where crew_id = c and user_id = auth.uid());
$$;

create or replace function public.shares_crew(other uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.crew_members a
      join public.crew_members b on a.crew_id = b.crew_id
     where a.user_id = auth.uid() and b.user_id = other
  );
$$;

alter table public.crews        enable row level security;
alter table public.crew_members enable row level security;

drop policy if exists "read my crews" on public.crews;
create policy "read my crews"     on public.crews for select using (public.in_crew(id));
drop policy if exists "create crew" on public.crews;
create policy "create crew"       on public.crews for insert with check (owner_id = auth.uid());
drop policy if exists "owner edits crew" on public.crews;
create policy "owner edits crew"  on public.crews for update using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "owner deletes crew" on public.crews;
create policy "owner deletes crew" on public.crews for delete using (owner_id = auth.uid());

drop policy if exists "read crew members" on public.crew_members;
create policy "read crew members" on public.crew_members for select using (public.in_crew(crew_id));
drop policy if exists "leave crew" on public.crew_members;
create policy "leave crew"        on public.crew_members for delete using (user_id = auth.uid());

drop policy if exists "read crewmates tracker" on public.trackers;
create policy "read crewmates tracker" on public.trackers for select using (public.shares_crew(user_id));

create or replace function public.invite_to_crew(p_username text)
returns text language plpgsql security definer set search_path = public as $$
declare
  my_crew uuid; target uuid; target_name text; my_name text; cnt int;
begin
  select id, username into target, target_name
    from public.profiles where lower(username) = lower(trim(p_username)) limit 1;
  if target is null then
    raise exception 'No angler found with the username "%".', trim(p_username);
  end if;
  if target = auth.uid() then
    raise exception 'That''s your own username!';
  end if;

  select crew_id into my_crew from public.crew_members where user_id = auth.uid() limit 1;
  if my_crew is null then
    select coalesce(nullif(trim(display_name), ''), 'My') into my_name
      from public.trackers where user_id = auth.uid();
    insert into public.crews (name, owner_id)
      values (coalesce(my_name, 'My') || '''s Crew', auth.uid())
      returning id into my_crew;
    insert into public.crew_members (crew_id, user_id) values (my_crew, auth.uid());
  end if;

  if exists (select 1 from public.crew_members where crew_id = my_crew and user_id = target) then
    raise exception '% is already in your crew.', target_name;
  end if;
  if exists (select 1 from public.crew_members where user_id = target) then
    raise exception '% is already in another crew.', target_name;
  end if;
  select count(*) into cnt from public.crew_members where crew_id = my_crew;
  if cnt >= 9 then
    raise exception 'Your crew is full (you + 8 friends max).';
  end if;

  insert into public.crew_members (crew_id, user_id) values (my_crew, target);
  return target_name;
end;
$$;
grant execute on function public.invite_to_crew(text) to authenticated;

create or replace function public.leave_crew()
returns void language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select crew_id into c from public.crew_members where user_id = auth.uid();
  delete from public.crew_members where user_id = auth.uid();
  if c is not null and not exists (select 1 from public.crew_members where crew_id = c) then
    delete from public.crews where id = c;
  end if;
end;
$$;
grant execute on function public.leave_crew() to authenticated;


-- SECTION 4 - refresh the API so the new function is visible right away
notify pgrst, 'reload schema';


-- SECTION 5 - verification (read the two result tables after RUN)
select t.tablename, t.rowsecurity as rls_enabled, count(p.policyname) as policy_count
from pg_tables t
left join pg_policies p on p.schemaname = t.schemaname and p.tablename = t.tablename
where t.schemaname = 'public' and t.tablename in ('trackers','profiles','crews','crew_members')
group by t.tablename, t.rowsecurity
order by t.tablename;

select
  to_regprocedure('public.invite_to_crew(text)') is not null as invite_to_crew_exists,
  to_regprocedure('public.leave_crew()')          is not null as leave_crew_exists;
