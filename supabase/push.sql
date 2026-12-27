-- Push reminders: run once in the Supabase SQL Editor.
-- Keys and the cron secret are created inside the database; nobody types or copies them.
create table if not exists public.push_config(
  id int primary key default 1 check (id = 1),
  vapid_public text,
  vapid_private text,
  cron_secret text not null default (gen_random_uuid()::text || gen_random_uuid()::text)
);
alter table public.push_config enable row level security;   -- no policies: only the server can read it
revoke all on public.push_config from anon, authenticated;
insert into public.push_config default values on conflict do nothing;

create table if not exists public.push_subs(
  endpoint text primary key,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now(),
  last_sent timestamptz
);
alter table public.push_subs enable row level security;
drop policy if exists "own subs select" on public.push_subs;
drop policy if exists "own subs insert" on public.push_subs;
drop policy if exists "own subs update" on public.push_subs;
drop policy if exists "own subs delete" on public.push_subs;
create policy "own subs select" on public.push_subs for select to authenticated using (user_id = auth.uid());
create policy "own subs insert" on public.push_subs for insert to authenticated with check (user_id = auth.uid());
create policy "own subs update" on public.push_subs for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own subs delete" on public.push_subs for delete to authenticated using (user_id = auth.uid());
revoke all on public.push_subs from anon;
grant select, insert, update, delete on public.push_subs to authenticated;

-- every hour on the hour; the function only sends at 8, 10, 12, 2, 4, 6 and 8 pm Hobart time
create extension if not exists pg_cron;
create extension if not exists pg_net;
select cron.unschedule('water-reminders') where exists (select 1 from cron.job where jobname = 'water-reminders');
select cron.schedule('water-reminders', '0 * * * *', $$
  select net.http_post(
    url := 'https://vdvljjemmdrwmlzxbyms.supabase.co/functions/v1/water-reminder',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', (select cron_secret from public.push_config where id = 1)),
    body := '{}'::jsonb)
$$);

-- the server function runs as service_role; this project doesn't auto-grant, so grant explicitly
grant usage on schema public to service_role;
grant select, insert, update, delete on public.push_config, public.push_subs to service_role;
grant select on public.docs, public.profiles to service_role;
