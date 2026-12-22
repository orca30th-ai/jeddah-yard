-- 11) OWNER ABOVE THE ADMIN, AND PASSWORDS THAT NOBODY CAN READ (Azones v208)
--     Run once (SQL Editor → New query → paste this file → Run). Safe to run again.
--     Cars, movements, users and sign-ins are not touched: everyone keeps the same password.
--     The only thing deleted is the readable copy of the passwords (table pw_vault).
--     Supabase shows a warning about a "destructive operation" because of that line: this is expected.

-- a) new columns: owner = the owner of the system; must_pw = choose your own password at the next sign-in
alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists disabled boolean not null default false;
alter table public.profiles add column if not exists pending boolean not null default false;
alter table public.profiles add column if not exists owner   boolean not null default false;
alter table public.profiles add column if not exists must_pw boolean not null default false;
create unique index if not exists profiles_one_owner on public.profiles (owner) where owner;

-- b) a suspended admin is stopped by the database too
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and not coalesce(disabled, false)) $$;
create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles where id = auth.uid() and owner and not coalesce(disabled, false)) $$;
revoke all on function public.is_owner() from public, anon;
grant execute on function public.is_owner() to authenticated;

-- c) the first owner is the oldest admin (only when there is no owner yet)
update public.profiles set owner = true
 where not exists (select 1 from public.profiles where owner)
   and id = (select id from public.profiles where role = 'admin' and not coalesce(disabled, false) order by created_at, username limit 1);

-- d) nobody can remove, suspend, rename or demote the owner from the app, or make themselves the owner.
--    The owner can only be changed here, in the SQL Editor.
create or replace function public.profiles_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return case when tg_op = 'DELETE' then old else new end; end if;   -- SQL Editor / dashboard
  if tg_op = 'INSERT' then
    if new.owner then raise exception 'owner_protected'; end if;
    return new;
  end if;
  if tg_op = 'DELETE' then
    if old.owner then raise exception 'owner_protected'; end if;
    return old;
  end if;
  if new.owner is distinct from old.owner or new.id <> old.id then raise exception 'owner_protected'; end if;
  if old.owner and (auth.uid() <> old.id or new.role <> 'admin' or new.disabled or new.pending) then raise exception 'owner_protected'; end if;
  return new;
end $$;
drop trigger if exists profiles_guard on public.profiles;
create trigger profiles_guard before insert or update or delete on public.profiles for each row execute function public.profiles_guard();

-- e) reset a password: the admin sets a new one but can never read the present one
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

-- a "forgot password" request in the owner's name is seen and approved only by the owner
drop policy if exists pwreq_read on public.pw_requests;
create policy pwreq_read on public.pw_requests for select to authenticated
  using (public.is_admin() and (public.is_owner() or not exists (select 1 from public.profiles p where p.id = pw_requests.user_id and p.owner)));
create or replace function public.admin_decide_password(req bigint, ok boolean) returns void
language plpgsql security definer set search_path = public, auth as $$
declare r public.pw_requests;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  select * into r from public.pw_requests where id = req and status = 'pending' for update;
  if not found then raise exception 'This request was already handled.'; end if;
  if r.user_id <> auth.uid() and exists (select 1 from public.profiles where id = r.user_id and owner) then raise exception 'owner_protected'; end if;
  if ok then
    update auth.users set encrypted_password = r.pw_hash, updated_at = now() where id = r.user_id;
    update public.profiles set must_pw = false where id = r.user_id and must_pw;
  end if;
  update public.pw_requests set status = case when ok then 'approved' else 'rejected' end, pw_hash = '', decided_by = auth.uid(), decided_at = now() where id = req;
end $$;

-- the app calls this after a user has chosen their own password
create or replace function public.my_password_done() returns void
language sql security definer set search_path = public as
$$ update public.profiles set must_pw = false where id = auth.uid() and must_pw $$;

revoke all on function public.admin_set_password(uuid, text), public.admin_rename_user(uuid, text, text),
  public.admin_decide_password(bigint, boolean), public.my_password_done() from public, anon;
grant execute on function public.admin_set_password(uuid, text), public.admin_rename_user(uuid, text, text),
  public.admin_decide_password(bigint, boolean), public.my_password_done() to authenticated;

-- f) delete the readable copy of the passwords (sign-ins keep working: Supabase keeps its own protected form)
drop table if exists public.pw_vault;

notify pgrst, 'reload schema';

-- the result: check that the owner is you
select username, role, case when owner then 'OWNER' else '' end as owner, disabled as suspended
  from public.profiles order by owner desc, role, username;
