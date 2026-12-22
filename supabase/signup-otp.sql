-- 10) NEW USERS REGISTER THEMSELVES WITH THEIR E-MAIL (Azone v198)
--     Run once (SQL Editor → New query → paste this file → Run). Safe to run again; it deletes nothing.
--     The app sends a code to the e-mail; after the code is confirmed the account is made with the
--     role Auser ('entry') but stays closed (pending) until the admin approves it in the app.
alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists disabled boolean not null default false;
alter table public.profiles add column if not exists pending boolean not null default false;

-- a user the admin removed cannot come back by registering again
create table if not exists public.signup_block (id uuid primary key, username text, removed_at timestamptz not null default now());
alter table public.signup_block enable row level security;
revoke all on public.signup_block from anon, authenticated;

create or replace function public.profiles_removed() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.signup_block (id, username) values (old.id, old.username) on conflict (id) do nothing;
  return old;
end $$;
drop trigger if exists profiles_removed on public.profiles;
create trigger profiles_removed after delete on public.profiles for each row execute function public.profiles_removed();

-- a suspended user is stopped by the database too, not only by the sign-in screen
create or replace function public.has_access() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid() and not coalesce(disabled, false)) $$;

-- a person who is still waiting sees only their own line in the users list, and gets no notifications
drop policy if exists prof_read on public.profiles;
create policy prof_read on public.profiles for select to authenticated using (id = auth.uid() or public.has_access());
do $$ begin
  if to_regclass('public.push_subs') is not null then
    drop policy if exists push_own on public.push_subs;
    create policy push_own on public.push_subs for all to authenticated
      using (user_id = auth.uid() and public.has_access()) with check (user_id = auth.uid() and public.has_access());
  end if;
end $$;

-- called by the app right after the code is confirmed. The role is always Auser: it cannot be chosen.
create or replace function public.register_by_email(dname text) returns text
language plpgsql security definer set search_path = public, auth as $$
declare uid uuid := auth.uid(); e text; un text;
begin
  -- the session must come from the e-mailed code; a plain password sign-up is not enough
  if uid is null or not exists (
       select 1 from jsonb_array_elements(coalesce(auth.jwt() -> 'amr', '[]'::jsonb)) a where a ->> 'method' = 'otp') then
    raise exception 'signup_code_required';
  end if;
  select lower(email) into e from auth.users where id = uid;
  if e is null or e !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' or e like '%@yard.app' then raise exception 'signup_bad_email'; end if;
  if exists (select 1 from public.signup_block where id = uid) then raise exception 'signup_blocked'; end if;
  select username into un from public.profiles where id = uid;
  if un is not null then return un; end if;                      -- already registered: the role stays as it is
  if exists (select 1 from public.profiles where lower(username) = e) then raise exception 'signup_exists'; end if;
  insert into public.profiles (id, username, role, disabled, pending, display_name)
  values (uid, e, 'entry', true, true, nullif(left(trim(regexp_replace(coalesce(dname, ''), '[<>[:cntrl:]]', '', 'g')), 60), ''));
  return e;
end $$;
revoke all on function public.register_by_email(text) from public, anon;
grant execute on function public.register_by_email(text) to authenticated;

-- usernames such as AMIR are kept as amir@yard.app, which is not a real mailbox of ours:
-- never accept an e-mailed code for them, now that the project can send e-mail to anyone
create or replace function public.no_code_for_usernames() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if lower(new.email) like '%@yard.app' and coalesce(new.recovery_token, '') <> ''
     and new.recovery_token is distinct from old.recovery_token then
    raise exception 'no e-mail codes for username accounts';
  end if;
  return new;
end $$;
drop trigger if exists no_code_for_usernames on auth.users;
create trigger no_code_for_usernames before update on auth.users for each row execute function public.no_code_for_usernames();

-- lets the app see the new function at once
notify pgrst, 'reload schema';
