-- Shred tracker – Supabase setup. Paste ALL of this into Supabase → SQL Editor → New query → Run.
-- Safe to run again (it only creates what's missing).

-- 1) Who is who: one row per person who signs up. role = 'owner' (admin) or 'client'.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null default '',
  role text not null default 'client' check (role in ('owner','client')),
  created_at timestamptz not null default now(),
  last_seen timestamptz
);

-- 2) Everyone's saved data (water days, food days, goals, plan), one row per "document".
create table if not exists public.docs (
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  path text not null,              -- e.g. 'water/2027-01-05', 'days/2027-01-05', 'meta/plan'
  data jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, path)
);

-- 3) Helper: is the person asking the owner?
create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'owner');
$$;

-- 4) New sign-ups get a profile automatically (always as 'client').
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, name) values (new.id, coalesce(new.raw_user_meta_data->>'name', ''))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 5) Security rules (Row Level Security): people see only their own data; the owner can also READ clients' data.
alter table public.profiles enable row level security;
alter table public.docs enable row level security;

drop policy if exists "profiles: read own or owner reads all" on public.profiles;
create policy "profiles: read own or owner reads all" on public.profiles
  for select using (id = auth.uid() or public.is_owner());
drop policy if exists "profiles: update own name" on public.profiles;
-- (no direct updates to profiles: role can only be changed here in the SQL Editor)
create or replace function public.touch_seen() returns void
language sql security definer set search_path = public as $$
  update public.profiles set last_seen = now() where id = auth.uid();
$$;

drop policy if exists "docs: read own or owner reads all" on public.docs;
create policy "docs: read own or owner reads all" on public.docs
  for select using (user_id = auth.uid() or public.is_owner());
drop policy if exists "docs: write own" on public.docs;
create policy "docs: write own" on public.docs
  for insert with check (user_id = auth.uid());
drop policy if exists "docs: update own" on public.docs;
create policy "docs: update own" on public.docs
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "docs: delete own" on public.docs;
create policy "docs: delete own" on public.docs
  for delete using (user_id = auth.uid());

-- 5b) Let signed-in users reach these tables through the app (Row Level Security above still limits WHICH rows).
grant usage on schema public to authenticated;
grant select on public.profiles to authenticated;
grant execute on function public.touch_seen() to authenticated;
grant select, insert, update, delete on public.docs to authenticated;
grant execute on function public.is_owner() to authenticated;
revoke all on public.profiles, public.docs from anon;

-- 6) AFTER you have signed up in the app with your own email, make yourself the owner (admin):
--    replace the email below with yours and run just this line.
-- update public.profiles set role = 'owner' where id = (select id from auth.users where email = 'YOUR-EMAIL-HERE');
