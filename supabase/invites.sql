-- ===========================================================================
--  NC Fishing Tracker - ACCEPT / DECLINE INVITES
--  HOW TO RUN:
--    1. In THIS Notepad window: press Ctrl+A (select all), then Ctrl+C (copy).
--    2. Go to supabase.com -> your project -> SQL Editor -> New query.
--    3. Click the box, press Ctrl+V (paste), then click RUN.
--  Safe to run as many times as you like. It never deletes catch data.
--
--  This upgrades invites so a friend gets a PENDING invite in their mailbox
--  and must ACCEPT before they join your crew (was: instantly force-added).
-- ===========================================================================

-- 1. Pending invites: one row per (crew, invited person).
create table if not exists public.crew_invites (
  id         uuid        primary key default gen_random_uuid(),
  crew_id    uuid        not null references public.crews (id) on delete cascade,
  inviter_id uuid        not null references auth.users (id) on delete cascade,
  invitee_id uuid        not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (crew_id, invitee_id)
);

alter table public.crew_invites enable row level security;

-- You can see invites you sent or received. (Accept/decline go through the
-- SECURITY DEFINER functions below, so no insert/delete policy is needed.)
drop policy if exists "see my invites" on public.crew_invites;
create policy "see my invites" on public.crew_invites for select
  using (invitee_id = auth.uid() or inviter_id = auth.uid());


-- 2. Invite a friend by username -> creates a PENDING invite (no longer adds
--    them straight away). Creates your crew on the first invite.
create or replace function public.invite_to_crew(p_username text)
returns text language plpgsql security definer set search_path = public as $$
declare my_crew uuid; target uuid; target_name text; my_name text; cnt int;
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
  if exists (select 1 from public.crew_invites where crew_id = my_crew and invitee_id = target) then
    raise exception 'You already invited % - waiting on them to accept.', target_name;
  end if;

  -- cap counts members + people already invited
  select (select count(*) from public.crew_members where crew_id = my_crew)
       + (select count(*) from public.crew_invites where crew_id = my_crew) into cnt;
  if cnt >= 9 then
    raise exception 'Your crew is full (you + 8 friends max, including pending invites).';
  end if;

  insert into public.crew_invites (crew_id, inviter_id, invitee_id)
    values (my_crew, auth.uid(), target);
  return target_name;
end;
$$;
grant execute on function public.invite_to_crew(text) to authenticated;


-- 3. The invites waiting in MY mailbox (with crew + inviter names).
--    SECURITY DEFINER so it can read the inviter's name past RLS.
create or replace function public.my_invites()
returns table (invite_id uuid, crew_id uuid, crew_name text, inviter_name text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select i.id, i.crew_id, c.name,
         coalesce(nullif(trim(t.display_name), ''), p.username, 'an angler'),
         i.created_at
    from public.crew_invites i
    join public.crews c on c.id = i.crew_id
    left join public.trackers t on t.user_id = i.inviter_id
    left join public.profiles p on p.id = i.inviter_id
   where i.invitee_id = auth.uid()
   order by i.created_at desc;
$$;
grant execute on function public.my_invites() to authenticated;


-- 4. Accept an invite -> join that crew, then clear my pending invites.
create or replace function public.accept_invite(p_invite uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_crew uuid; v_name text; cnt int;
begin
  select crew_id into v_crew from public.crew_invites
    where id = p_invite and invitee_id = auth.uid();
  if v_crew is null then
    raise exception 'That invite is no longer available.';
  end if;
  if exists (select 1 from public.crew_members where user_id = auth.uid()) then
    raise exception 'You''re already in a crew. Leave it first to join another.';
  end if;
  select count(*) into cnt from public.crew_members where crew_id = v_crew;
  if cnt >= 9 then
    raise exception 'That crew is full now.';
  end if;

  insert into public.crew_members (crew_id, user_id) values (v_crew, auth.uid())
    on conflict do nothing;
  delete from public.crew_invites where invitee_id = auth.uid();  -- consume all my invites
  select name into v_name from public.crews where id = v_crew;
  return v_name;
end;
$$;
grant execute on function public.accept_invite(uuid) to authenticated;


-- 5. Decline a single invite.
create or replace function public.decline_invite(p_invite uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.crew_invites where id = p_invite and invitee_id = auth.uid();
end;
$$;
grant execute on function public.decline_invite(uuid) to authenticated;


-- 6. Refresh the API so the new functions are visible right away.
notify pgrst, 'reload schema';

-- 7. Verify the new pieces exist.
select
  to_regprocedure('public.my_invites()')        is not null as my_invites_exists,
  to_regprocedure('public.accept_invite(uuid)')  is not null as accept_invite_exists,
  to_regprocedure('public.decline_invite(uuid)') is not null as decline_invite_exists;
