-- 12) SUBSCRIPTION OF A RENTED COPY (Azones v209)
--     Run once after owner.sql (SQL Editor → New query → paste this file → Run). Safe to run again; it deletes nothing.
--     With no end date there is no subscription and nothing changes: the system stays open.
--     After the end date the database itself makes the copy read-only, then closes it. The owner always keeps access.

create table if not exists public.subscription (
  id         int primary key default 1 check (id = 1),
  starts_on  date,
  ends_on    date,                                                          -- the last paid day; empty = no subscription
  warn_days  int  not null default 14 check (warn_days between 0 and 90),   -- reminder before the end
  ro_days    int  not null default 14 check (ro_days between 0 and 365),    -- read-only days after the end, then closed
  paused     boolean not null default false,                                -- closed by the owner now
  contact    text not null default '',
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.subscription add column if not exists max_users int check (max_users between 1 and 100000);  -- empty = no limit; the owner is not counted
insert into public.subscription (id) values (1) on conflict (id) do nothing;
alter table public.subscription enable row level security;                  -- no direct access: only through the functions below
revoke all on public.subscription from anon, authenticated;

create or replace function public.sub_state() returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select case
      when s.paused then 'stopped'
      when s.ends_on is null then 'off'
      when d.t > s.ends_on + s.ro_days then 'stopped'
      when d.t > s.ends_on then 'readonly'
      when s.ends_on - d.t <= s.warn_days then 'warn'
      else 'ok' end
    from public.subscription s, (select (now() at time zone 'Asia/Riyadh')::date as t) d where s.id = 1), 'off') $$;
create or replace function public.sub_can_read() returns boolean
language sql stable security definer set search_path = public as $$ select public.sub_state() <> 'stopped' or public.is_owner() $$;
create or replace function public.sub_can_write() returns boolean
language sql stable security definer set search_path = public as $$ select public.sub_state() not in ('stopped', 'readonly') or public.is_owner() $$;

-- what the app shows (only people who have an account here can ask)
create or replace function public.sub_get() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('state', public.sub_state(), 'owner', public.is_owner(), 'starts', s.starts_on, 'ends', s.ends_on,
           'warn', s.warn_days, 'ro', s.ro_days, 'paused', s.paused, 'contact', s.contact,
           'max', s.max_users, 'used', (select count(*) from public.profiles where not disabled and not owner),
           'left', s.ends_on - (now() at time zone 'Asia/Riyadh')::date)
    from public.subscription s where s.id = 1 and exists (select 1 from public.profiles where id = auth.uid()) $$;

-- only the owner can change it
create or replace function public.sub_set(p_start date, p_end date, p_warn int, p_ro int, p_paused boolean, p_contact text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_owner() then raise exception 'owner_protected'; end if;
  if p_start is not null and p_end is not null and p_end < p_start then raise exception 'sub_dates'; end if;
  insert into public.subscription (id) values (1) on conflict (id) do nothing;
  update public.subscription set starts_on = p_start, ends_on = p_end, warn_days = coalesce(p_warn, 14), ro_days = coalesce(p_ro, 14),
         paused = coalesce(p_paused, false), contact = left(trim(coalesce(p_contact, '')), 80), updated_at = now(), updated_by = auth.uid()
   where id = 1;
  return public.sub_get();
end $$;
revoke all on function public.sub_state(), public.sub_can_read(), public.sub_can_write(), public.sub_get(),
  public.sub_set(date, date, int, int, boolean, text) from public, anon;
grant execute on function public.sub_state(), public.sub_can_read(), public.sub_can_write(), public.sub_get(),
  public.sub_set(date, date, int, int, boolean, text) to authenticated;

-- the number of working users in the plan (v210): only the owner can change it
create or replace function public.sub_set_users(p_max int) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_owner() then raise exception 'owner_protected'; end if;
  update public.subscription set max_users = p_max, updated_at = now(), updated_by = auth.uid() where id = 1;
  return public.sub_get();
end $$;
revoke all on function public.sub_set_users(int) from public, anon;
grant execute on function public.sub_set_users(int) to authenticated;

-- adding, approving or activating one user too many is refused. Users who already work are never stopped by this.
create or replace function public.profiles_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare m int;
begin
  if auth.uid() is null or new.disabled or new.owner then return new; end if;
  if tg_op = 'UPDATE' then if not old.disabled then return new; end if; end if;
  select max_users into m from public.subscription where id = 1 for update;      -- one at a time
  if m is not null and (select count(*) from public.profiles where not disabled and not owner and id <> new.id) >= m then raise exception 'sub_users_full'; end if;
  return new;
end $$;
drop trigger if exists profiles_limit on public.profiles;
create trigger profiles_limit before insert or update on public.profiles for each row execute function public.profiles_limit();

-- extra locks on top of the present rules (the present rules are not changed)
drop policy if exists sub_docs_read on public.docs;
drop policy if exists sub_docs_ins  on public.docs;
drop policy if exists sub_docs_upd  on public.docs;
drop policy if exists sub_docs_del  on public.docs;
create policy sub_docs_read on public.docs as restrictive for select to authenticated using ((select public.sub_can_read()));
create policy sub_docs_ins  on public.docs as restrictive for insert to authenticated with check ((select public.sub_can_write()));
create policy sub_docs_upd  on public.docs as restrictive for update to authenticated using ((select public.sub_can_write())) with check ((select public.sub_can_write()));
create policy sub_docs_del  on public.docs as restrictive for delete to authenticated using ((select public.sub_can_write()));
drop policy if exists sub_prof_ins on public.profiles;
drop policy if exists sub_prof_upd on public.profiles;
drop policy if exists sub_prof_del on public.profiles;
create policy sub_prof_ins on public.profiles as restrictive for insert to authenticated with check ((select public.sub_can_write()));
create policy sub_prof_upd on public.profiles as restrictive for update to authenticated using ((select public.sub_can_write()));
create policy sub_prof_del on public.profiles as restrictive for delete to authenticated using ((select public.sub_can_write()));
-- new photos stop too (if this project does not allow it, this part is skipped)
do $$ begin
  drop policy if exists sub_photos_ins on storage.objects;
  create policy sub_photos_ins on storage.objects as restrictive for insert to authenticated
    with check (bucket_id <> 'photos' or (select public.sub_can_write()));
exception when others then raise notice 'photos rule skipped: %', sqlerrm; end $$;

notify pgrst, 'reload schema';

-- the result: "off" means no subscription, everything stays open
select public.sub_state() as subscription_state, (select username from public.profiles where owner) as owner;
