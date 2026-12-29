-- Shred tracker – app style (girl/boy) chosen at sign-up, locked unless the owner (admin) changes it.
-- Paste into Supabase → SQL Editor → Run. Safe to run again.
alter table public.profiles add column if not exists style text;
alter table public.profiles drop constraint if exists profiles_style_check;
alter table public.profiles add constraint profiles_style_check check (style is null or style in ('girl','boy'));

-- new sign-ups: take the style picked on the sign-up form (Female = girl, Male = boy)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare s text := new.raw_user_meta_data->>'style';
begin
  insert into public.profiles (id, name, style)
  values (new.id, coalesce(new.raw_user_meta_data->>'name', ''), case when s in ('girl','boy') then s else null end)
  on conflict (id) do nothing;
  return new;
end $$;

-- a person can pick their style ONCE (only while it's empty)
create or replace function public.set_my_style(s text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if s not in ('girl','boy') then raise exception 'bad style'; end if;
  update public.profiles set style = s where id = auth.uid() and style is null;
  return (select style from public.profiles where id = auth.uid());
end $$;

-- only the owner can change anyone's style afterwards
create or replace function public.set_style(uid uuid, s text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_owner() then raise exception 'only the admin can change the app style'; end if;
  if s not in ('girl','boy') then raise exception 'bad style'; end if;
  update public.profiles set style = s where id = uid;
end $$;

revoke all on function public.set_my_style(text), public.set_style(uuid, text) from public, anon;
grant execute on function public.set_my_style(text) to authenticated;
grant execute on function public.set_style(uuid, text) to authenticated;
