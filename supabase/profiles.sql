-- ============================================================================
--  NC Fishing Tracker — user profiles (username, email, phone)
--  Run in the Supabase SQL Editor. Safe to run more than once.
-- ============================================================================

-- 1. One profile row per user. Email & password live in Supabase Auth already;
--    this table holds the extra info we collect at signup.
create table if not exists public.profiles (
  id         uuid        primary key references auth.users (id) on delete cascade,
  username   text,
  email      text,
  phone      text,
  created_at timestamptz not null default now()
);

-- 2. Usernames are unique, case-insensitive ("Bob" == "bob").
create unique index if not exists profiles_username_lower_idx
  on public.profiles (lower(username))
  where username is not null;

-- 3. Row Level Security: you can only see/edit your OWN profile.
alter table public.profiles enable row level security;

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile" on public.profiles for select
  using (auth.uid() = id);

drop policy if exists "insert own profile" on public.profiles;
create policy "insert own profile" on public.profiles for insert
  with check (auth.uid() = id);

drop policy if exists "update own profile" on public.profiles;
create policy "update own profile" on public.profiles for update
  using (auth.uid() = id) with check (auth.uid() = id);

-- 4. A safe way for the signup screen to check "is this username free?"
--    Returns only true/false — it never exposes anyone's data.
create or replace function public.username_available(name text)
returns boolean
language sql
security definer
set search_path = public
as $func$
  select not exists (
    select 1 from public.profiles where lower(username) = lower(name)
  );
$func$;

grant execute on function public.username_available(text) to anon, authenticated;

-- 5. When someone signs up, auto-create their profile + tracker from the info
--    they entered (Supabase stores signup extras in raw_user_meta_data).
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
begin
  insert into public.profiles (id, username, email, phone)
  values (
    new.id,
    new.raw_user_meta_data->>'username',
    new.email,
    new.raw_user_meta_data->>'phone'
  )
  on conflict (id) do nothing;

  insert into public.trackers (user_id, display_name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))
  )
  on conflict (user_id) do nothing;

  return new;
end;
$func$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();
