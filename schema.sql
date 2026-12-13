-- Jeddah Yard — database setup for Supabase (run once: SQL Editor → New query → paste → Run)
-- Safe to run again: it only creates what is missing and never deletes data.

-- 1) Tables -------------------------------------------------------------
create table if not exists public.docs (
  id          text primary key,                 -- e.g. yard/b_07, yard/d_2026-12-13, yard/settings
  data        jsonb not null,
  updated_at  timestamptz not null default now()
);

create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  username    text not null unique,
  role        text not null default 'full' check (role in ('admin','full','entry','exit')),
  created_at  timestamptz not null default now()
);

-- 2) Helper checks (run with owner rights so they can read profiles) -------
create or replace function public.has_access() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid()) $$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin') $$;

-- 3) Row level security: nobody gets in without a profile (a role) ---------
alter table public.docs     enable row level security;
alter table public.profiles enable row level security;

drop policy if exists docs_read   on public.docs;
drop policy if exists docs_insert on public.docs;
drop policy if exists docs_update on public.docs;
drop policy if exists docs_delete on public.docs;

-- read: any signed-in user who has a role
create policy docs_read on public.docs for select to authenticated using (public.has_access());
-- write: any user with a role, except the settings document (admin only)
create policy docs_insert on public.docs for insert to authenticated
  with check (public.has_access() and (id <> 'yard/settings' or public.is_admin()));
create policy docs_update on public.docs for update to authenticated
  using (public.has_access())
  with check (public.has_access() and (id <> 'yard/settings' or public.is_admin()));
-- delete: admin only, except rotating the daily backups
create policy docs_delete on public.docs for delete to authenticated
  using (public.is_admin() or (public.has_access() and id like 'backup/%'));

drop policy if exists prof_read   on public.profiles;
drop policy if exists prof_insert on public.profiles;
drop policy if exists prof_update on public.profiles;
drop policy if exists prof_delete on public.profiles;
create policy prof_read   on public.profiles for select to authenticated using (true);
create policy prof_insert on public.profiles for insert to authenticated with check (public.is_admin());
create policy prof_update on public.profiles for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy prof_delete on public.profiles for delete to authenticated using (public.is_admin() and id <> auth.uid());

-- 3b) Let signed-in users reach the tables through the API (row security above still decides what they see)
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.docs, public.profiles to authenticated;
grant execute on function public.has_access(), public.is_admin() to authenticated;
revoke all on public.docs, public.profiles from anon;

-- 4) Live updates between devices ----------------------------------------
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;

-- 5) FIRST ADMIN (run this part AFTER creating your user in Authentication → Users → Add user)
--    Replace the email if you used another one, then run only these lines:
-- insert into public.profiles (id, username, role)
-- select id, 'AMIR', 'admin' from auth.users where email = 'amir@yard.app'
-- on conflict (id) do update set role = 'admin';
