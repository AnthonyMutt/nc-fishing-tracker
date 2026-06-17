-- ============================================================================
--  NC Fishing Tracker — database schema
-- ----------------------------------------------------------------------------
--  Run this in the Supabase SQL Editor (Dashboard → SQL Editor → New query).
--  It is SAFE to run more than once: every statement checks first, so
--  re-running it will not wipe data or error out.
-- ============================================================================


-- ----------------------------------------------------------------------------
--  1. The trackers table
--     One row per signed-in user. Holds that person's caught fish and their
--     "tackle graveyard" stats. We store the lists as JSON so the app can
--     grow (new fish, new states) without changing the database every time.
-- ----------------------------------------------------------------------------
create table if not exists public.trackers (
  user_id      uuid        primary key
                           references auth.users (id) on delete cascade,
  display_name text,
  caught       jsonb       not null default '{}'::jsonb,
  shame        jsonb       not null default '{"lures": 0, "rods": 0}'::jsonb,
  updated_at   timestamptz not null default now()
);

comment on table public.trackers is
  'Per-user fishing progress. One row per auth user; protected by RLS.';


-- ----------------------------------------------------------------------------
--  2. Keep updated_at honest
--     A tiny trigger stamps updated_at automatically on every change, so the
--     app never has to remember to do it.
-- ----------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trackers_touch_updated_at on public.trackers;
create trigger trackers_touch_updated_at
  before update on public.trackers
  for each row execute function public.touch_updated_at();


-- ----------------------------------------------------------------------------
--  3. Row Level Security (THE important part)
--     RLS is off by default, which would let anyone read everything. We turn
--     it ON and then add policies so each person can only ever touch THEIR
--     OWN row. auth.uid() is the id of whoever is logged in right now.
-- ----------------------------------------------------------------------------
alter table public.trackers enable row level security;

-- Read your own row
drop policy if exists "read own tracker" on public.trackers;
create policy "read own tracker"
  on public.trackers for select
  using (auth.uid() = user_id);

-- Create your own row
drop policy if exists "insert own tracker" on public.trackers;
create policy "insert own tracker"
  on public.trackers for insert
  with check (auth.uid() = user_id);

-- Update your own row
drop policy if exists "update own tracker" on public.trackers;
create policy "update own tracker"
  on public.trackers for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Delete your own row
drop policy if exists "delete own tracker" on public.trackers;
create policy "delete own tracker"
  on public.trackers for delete
  using (auth.uid() = user_id);


-- ----------------------------------------------------------------------------
--  4. Auto-create rows for a new signup
--     NOTE: the on_auth_user_created trigger + handle_new_user() function are
--     defined in profiles.sql, which is the single source of truth. That
--     version creates BOTH a profile row (needed so friends can be found by
--     username when inviting) AND a tracker row. Do NOT redefine the trigger
--     here — having two definitions means whichever file runs last wins, and a
--     tracker-only version silently breaks "invite a friend by username".
--     Always run profiles.sql after this file.
-- ----------------------------------------------------------------------------


-- ============================================================================
--  Done. Your data is now private per-user by default.
--  Next: run profiles.sql, then crews.sql (in that order).
-- ============================================================================
