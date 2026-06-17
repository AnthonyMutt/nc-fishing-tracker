-- ============================================================================
--  NC Fishing Tracker — CREWS (invite friends, see each other's catches)
--  Run this in the Supabase SQL Editor (Dashboard → SQL Editor → New query).
--  Safe to run more than once.
--
--  Model: each angler still keeps their OWN catch list (the `trackers` table).
--  A crew just links up to 9 anglers (you + 8 friends) so you can view each
--  other's lists. Nobody can edit anyone else's catches.
-- ============================================================================


-- ----------------------------------------------------------------------------
--  1. Tables
-- ----------------------------------------------------------------------------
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
  unique (user_id)                       -- each angler is in at most one crew
);


-- ----------------------------------------------------------------------------
--  2. Helper functions (SECURITY DEFINER so they can peek past RLS safely
--     without causing the dreaded "infinite recursion in policy" error).
-- ----------------------------------------------------------------------------
-- Am I (the logged-in user) a member of crew `c`?
create or replace function public.in_crew(c uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.crew_members where crew_id = c and user_id = auth.uid()
  );
$$;

-- Do I share a crew with `other`?  (used to let crew-mates read each other.)
create or replace function public.shares_crew(other uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1
      from public.crew_members a
      join public.crew_members b on a.crew_id = b.crew_id
     where a.user_id = auth.uid() and b.user_id = other
  );
$$;


-- ----------------------------------------------------------------------------
--  3. Row Level Security
-- ----------------------------------------------------------------------------
alter table public.crews        enable row level security;
alter table public.crew_members enable row level security;

-- crews: you can see / manage a crew you belong to
drop policy if exists "read my crews" on public.crews;
create policy "read my crews"   on public.crews for select using (public.in_crew(id));
drop policy if exists "create crew" on public.crews;
create policy "create crew"     on public.crews for insert with check (owner_id = auth.uid());
drop policy if exists "owner edits crew" on public.crews;
create policy "owner edits crew" on public.crews for update using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "owner deletes crew" on public.crews;
create policy "owner deletes crew" on public.crews for delete using (owner_id = auth.uid());

-- crew_members: you can see everyone in crews you're in, and remove yourself.
-- (Adding members happens only through invite_to_crew() below.)
drop policy if exists "read crew members" on public.crew_members;
create policy "read crew members" on public.crew_members for select using (public.in_crew(crew_id));
drop policy if exists "leave crew" on public.crew_members;
create policy "leave crew" on public.crew_members for delete using (user_id = auth.uid());

-- trackers: in addition to reading your OWN row (from schema.sql), you may now
-- READ the rows of anyone who shares a crew with you — so you can view their
-- catches. They still can't be edited (no insert/update/delete granted here).
drop policy if exists "read crewmates tracker" on public.trackers;
create policy "read crewmates tracker" on public.trackers for select using (public.shares_crew(user_id));


-- ----------------------------------------------------------------------------
--  4. Invite a friend by username.
--     Creates your crew on the first invite, then adds the friend.
--     Returns the friend's username on success, or a friendly error.
-- ----------------------------------------------------------------------------
create or replace function public.invite_to_crew(p_username text)
returns text language plpgsql security definer set search_path = public as $$
declare
  my_crew     uuid;
  target      uuid;
  target_name text;
  my_name     text;
  cnt         int;
begin
  -- find the friend by username (case-insensitive)
  select id, username into target, target_name
    from public.profiles
   where lower(username) = lower(trim(p_username))
   limit 1;
  if target is null then
    raise exception 'No angler found with the username "%".', trim(p_username);
  end if;
  if target = auth.uid() then
    raise exception 'That''s your own username!';
  end if;

  -- find the crew I'm already in; if none, create one and add myself
  select crew_id into my_crew from public.crew_members where user_id = auth.uid() limit 1;
  if my_crew is null then
    select coalesce(nullif(trim(display_name), ''), 'My') into my_name
      from public.trackers where user_id = auth.uid();
    insert into public.crews (name, owner_id)
      values (coalesce(my_name, 'My') || '''s Crew', auth.uid())
      returning id into my_crew;
    insert into public.crew_members (crew_id, user_id) values (my_crew, auth.uid());
  end if;

  -- guard rails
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


-- ----------------------------------------------------------------------------
--  5. Leave your crew (removes you; if the crew is then empty, delete it).
-- ----------------------------------------------------------------------------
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

-- ============================================================================
--  Done. Crews are ready. Run the matching site update next.
-- ============================================================================
