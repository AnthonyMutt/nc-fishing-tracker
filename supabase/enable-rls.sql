--  NC Fishing Tracker — turn on Row Level Security everywhere.
--
--  Safe to run any time: `enable row level security` is idempotent, so this
--  won't error if RLS is already on. It does NOT (re)create policies — those
--  live in schema.sql / profiles.sql / crews.sql. This file only guarantees
--  the RLS switch is flipped on every table, then reports the result.
--
--  Run it in the Supabase dashboard → SQL Editor → paste → Run.

alter table public.trackers      enable row level security;
alter table public.profiles      enable row level security;
alter table public.crews         enable row level security;
alter table public.crew_members  enable row level security;

--  ---- verification ----
--  After running the above, this lists every public table and whether RLS is
--  on. `rowsecurity` must be true for all four. It also counts the policies
--  each table has, so you can confirm the policies are present (not just RLS).
select
  t.tablename,
  t.rowsecurity                       as rls_enabled,
  count(p.policyname)                 as policy_count
from pg_tables t
left join pg_policies p
  on p.schemaname = t.schemaname
 and p.tablename  = t.tablename
where t.schemaname = 'public'
group by t.tablename, t.rowsecurity
order by t.tablename;
