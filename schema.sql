-- Jeddah Yard — database setup for Supabase (run once: SQL Editor → New query → paste → Run)
-- Safe to run again: it only creates what is missing and never deletes data.
-- New project: run this file, add the first admin (part 5), then supabase/signup-otp.sql, then supabase/owner.sql.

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
alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists disabled boolean not null default false;
alter table public.profiles add column if not exists pending  boolean not null default false;
alter table public.profiles add column if not exists owner    boolean not null default false;
alter table public.profiles add column if not exists must_pw  boolean not null default false;

-- 2) Helper checks (run with owner rights so they can read profiles) -------
create or replace function public.has_access() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid() and not coalesce(disabled, false)) $$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and not coalesce(disabled, false)) $$;

-- 3) Row level security: nobody gets in without a profile (a role) ---------
alter table public.docs     enable row level security;
alter table public.profiles enable row level security;

drop policy if exists docs_read   on public.docs;
drop policy if exists docs_insert on public.docs;
drop policy if exists docs_update on public.docs;
drop policy if exists docs_delete on public.docs;

-- read: any signed-in user who has a role
create policy docs_read on public.docs for select to authenticated using (public.has_access());
-- write: any user with a role, except the settings and the exit requests sent to the apps (admin only)
create policy docs_insert on public.docs for insert to authenticated
  with check (public.has_access() and (id not in ('yard/settings','yard/req') or public.is_admin()));
create policy docs_update on public.docs for update to authenticated
  using (public.has_access())
  with check (public.has_access() and (id not in ('yard/settings','yard/req') or public.is_admin()));
-- delete: admin only, except rotating the daily backups
create policy docs_delete on public.docs for delete to authenticated
  using (public.is_admin() or (public.has_access() and id like 'backup/%'));

drop policy if exists prof_read   on public.profiles;
drop policy if exists prof_insert on public.profiles;
drop policy if exists prof_update on public.profiles;
drop policy if exists prof_delete on public.profiles;
create policy prof_read   on public.profiles for select to authenticated using (id = auth.uid() or public.has_access());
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

-- 6) ADMIN: change a user's login name or password from the Accounts screen
--    Run once (SQL Editor → New query → paste this part → Run). Safe to run again.
create extension if not exists pgcrypto with schema extensions;

create or replace function public.admin_set_password(uid uuid, pw text) returns void
language plpgsql security definer set search_path = public, extensions, auth as $$
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  if uid <> auth.uid() and exists (select 1 from public.profiles where id = uid and owner) then raise exception 'owner_protected'; end if;
  if length(coalesce(pw, '')) < 6 then raise exception 'Use at least 6 characters for the password.'; end if;
  update auth.users
     set encrypted_password = extensions.crypt(pw, extensions.gen_salt('bf')), updated_at = now()
   where id = uid;
  if not found then raise exception 'user not found'; end if;
  if uid <> auth.uid() then update public.profiles set must_pw = true where id = uid; end if;
end $$;

create or replace function public.admin_rename_user(uid uuid, new_name text, new_email text) returns void
language plpgsql security definer set search_path = public, auth as $$
declare n text := trim(coalesce(new_name, '')); e text := lower(trim(coalesce(new_email, '')));
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  if uid <> auth.uid() and exists (select 1 from public.profiles where id = uid and owner) then raise exception 'owner_protected'; end if;
  if n = '' or e = '' or position('@' in e) = 0 then raise exception 'Type a username.'; end if;
  if exists (select 1 from public.profiles where lower(username) = lower(n) and id <> uid) then raise exception 'That username already exists.'; end if;
  if exists (select 1 from auth.users where lower(email) = e and id <> uid) then raise exception 'That username already exists.'; end if;
  update auth.users set email = e, updated_at = now() where id = uid;
  if not found then raise exception 'user not found'; end if;
  update auth.identities
     set identity_data = jsonb_set(coalesce(identity_data, '{}'::jsonb), '{email}', to_jsonb(e)), updated_at = now()
   where user_id = uid and provider = 'email';
  update public.profiles set username = n where id = uid;
end $$;

revoke all on function public.admin_set_password(uuid, text), public.admin_rename_user(uuid, text, text) from public, anon;
grant execute on function public.admin_set_password(uuid, text), public.admin_rename_user(uuid, text, text) to authenticated;

-- 7) FORGOT PASSWORD: the employee asks for a new password on the sign-in screen, the admin approves it
--    Run once after part 6 (SQL Editor → New query → paste this part → Run). Safe to run again.
--    The new password is stored only as a hash; the admin never sees it.
create table if not exists public.pw_requests (
  id          bigserial primary key,
  user_id     uuid not null references auth.users(id) on delete cascade,
  username    text not null,
  pw_hash     text not null,
  status      text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at  timestamptz not null default now(),
  decided_by  uuid,
  decided_at  timestamptz
);
alter table public.pw_requests enable row level security;
drop policy if exists pwreq_read on public.pw_requests;
create policy pwreq_read on public.pw_requests for select to authenticated
  using (public.is_admin() and not exists (select 1 from public.profiles p where p.id = pw_requests.user_id and p.owner and p.id <> auth.uid()));
revoke all on public.pw_requests from anon, authenticated;
grant select (id, username, status, created_at, decided_at) on public.pw_requests to authenticated;

create or replace function public.request_password(uname text, pw text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid; un text;
begin
  if length(coalesce(pw, '')) < 6 then raise exception 'Use at least 6 characters for the password.'; end if;
  select id, username into uid, un from public.profiles where lower(username) = lower(trim(coalesce(uname, '')));
  if uid is null then return; end if;                                         -- unknown names: say nothing
  if (select count(*) from public.pw_requests where created_at > now() - interval '1 hour') >= 30 then return; end if;
  delete from public.pw_requests where user_id = uid and status = 'pending';  -- keep only the latest request
  insert into public.pw_requests (user_id, username, pw_hash) values (uid, un, extensions.crypt(pw, extensions.gen_salt('bf')));
end $$;

create or replace function public.admin_decide_password(req bigint, ok boolean) returns void
language plpgsql security definer set search_path = public, auth as $$
declare r public.pw_requests;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  select * into r from public.pw_requests where id = req and status = 'pending' for update;
  if not found then raise exception 'This request was already handled.'; end if;
  if r.user_id <> auth.uid() and exists (select 1 from public.profiles where id = r.user_id and owner) then raise exception 'owner_protected'; end if;
  if ok then update auth.users set encrypted_password = r.pw_hash, updated_at = now() where id = r.user_id; end if;
  update public.pw_requests set status = case when ok then 'approved' else 'rejected' end, pw_hash = '', decided_by = auth.uid(), decided_at = now() where id = req;
end $$;

revoke all on function public.request_password(text, text), public.admin_decide_password(bigint, boolean) from public;
grant execute on function public.request_password(text, text) to anon, authenticated;
grant execute on function public.admin_decide_password(bigint, boolean) to authenticated;

-- 8) (removed in v208) Passwords are never kept in a readable form. See supabase/owner.sql.

-- 9) EXIT REQUESTS SENT TO THE APPS (Azone v149): only the admin can send, undo or delete them
--    Run once (SQL Editor → New query → paste this part → Run). Safe to run again.
drop policy if exists docs_insert on public.docs;
drop policy if exists docs_update on public.docs;
create policy docs_insert on public.docs for insert to authenticated
  with check (public.has_access() and (id not in ('yard/settings','yard/req') or public.is_admin()));
create policy docs_update on public.docs for update to authenticated
  using (public.has_access())
  with check (public.has_access() and (id not in ('yard/settings','yard/req') or public.is_admin()));

-- 8) PHONE NOTIFICATIONS EVEN WHEN THE APP IS CLOSED (exit requests, updates)
--    Run once (SQL Editor → New query → paste this part → Run). Safe to run again.
--    Each phone/computer that allows notifications is saved here; the function "push" sends to them.
create table if not exists public.push_subs (
  endpoint    text primary key,
  user_id     uuid not null references auth.users(id) on delete cascade,
  username    text not null default '',
  sub         jsonb not null,
  created_at  timestamptz not null default now()
);
alter table public.push_subs enable row level security;
drop policy if exists push_own on public.push_subs;
create policy push_own on public.push_subs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on public.push_subs to authenticated;
revoke all on public.push_subs from anon;

-- the device is always saved under the signed-in user's own name (nobody can receive someone else's notifications)
create or replace function public.push_subs_owner() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.user_id := auth.uid();
  new.username := lower(coalesce((select username from public.profiles where id = auth.uid()), ''));
  return new;
end $$;
drop trigger if exists push_subs_owner on public.push_subs;
create trigger push_subs_owner before insert or update on public.push_subs
  for each row execute function public.push_subs_owner();

-- the function's own settings (notification keys, last announced version) — no user can read them
create table if not exists public.push_cfg (id text primary key, val text not null);
alter table public.push_cfg enable row level security;
revoke all on public.push_cfg from anon, authenticated;
-- the function works with the service role: let it read and write both tables
grant all on public.push_subs, public.push_cfg to service_role;
