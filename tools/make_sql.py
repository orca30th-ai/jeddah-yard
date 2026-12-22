#!/usr/bin/env python3
"""One database file for a new copy:  python3 tools/make_sql.py [demo] > file.sql   (with "demo": invented cars too)"""
import sys, pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
R = lambda p: (root / p).read_text(encoding='utf8')
demo = 'demo' in sys.argv[1:]
owner = re.sub(r"-- f\).*?drop table if exists public\.pw_vault;\n", '', R('supabase/owner.sql'), flags=re.S)
assert 'pw_vault;' not in owner
strip = lambda s: re.sub(r"\nnotify pgrst.*", '\n', s, flags=re.S)
print(f"""-- AZONES: the whole database of a NEW copy{' WITH DEMO DATA' if demo else ''}, in one file.
-- Before: Authentication -> Users -> Add user -> Create new user (you, the owner), with "Auto Confirm User" on.
-- Then: SQL Editor -> New query -> paste ALL of this file -> Run. If anything is wrong nothing is changed.
begin;
do $$ declare c int; begin
  if to_regclass('public.docs') is not null{" and to_regclass('public.demo_copy') is null" if demo else ''} then
    raise exception 'STOP: this project already has an Azones database. Open the NEW project and run the file there.'; end if;
  select count(*) into c from auth.users;
  if c = 0 then raise exception 'STOP: first add your user: Authentication -> Users -> Add user -> Create new user.'; end if;
  if c > 1 and to_regclass('public.profiles') is null then raise exception 'STOP: there must be exactly one user (the owner) before this file is run.'; end if;
end $$;
""")
print(strip(R('schema.sql')))
print("""-- the first user is the owner
insert into public.profiles (id, username, role)
select id, upper(split_part(email, '@', 1)), 'admin' from auth.users where not exists (select 1 from public.profiles) order by created_at limit 1;

-- the photos: private, only people who have an account in this copy
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('photos', 'photos', false, 5242880, array['image/jpeg','image/png','image/webp']) on conflict (id) do nothing;
drop policy if exists photos_read on storage.objects;
drop policy if exists photos_add on storage.objects;
drop policy if exists photos_del on storage.objects;
create policy photos_read on storage.objects for select to authenticated using (bucket_id = 'photos' and public.has_access());
create policy photos_add on storage.objects for insert to authenticated with check (bucket_id = 'photos' and public.has_access());
create policy photos_del on storage.objects for delete to authenticated using (bucket_id = 'photos' and public.is_admin());
grant all on public.docs, public.profiles to service_role;
""")
print(strip(R('supabase/signup-otp.sql'))); print(strip(owner)); print(strip(R('supabase/subscription.sql')))
if demo: print(R('tools/demo-data.sql'))
print("""commit;
notify pgrst, 'reload schema';
select username as owner, public.sub_state() as subscription, (select count(*) from public.docs where id like 'yard/b_%') as car_files from public.profiles where owner;""")
