-- ===== DEMO DATA: invented cars, drivers and companies. Run demo_fill() again at any time to start the demo afresh with today's dates.
create table if not exists public.demo_copy (id int primary key default 1 check (id = 1));
alter table public.demo_copy enable row level security;
revoke all on public.demo_copy from anon, authenticated;
insert into public.demo_copy values (1) on conflict do nothing;

create or replace function public.demo_fill() returns text
language plpgsql security definer set search_path = public as $$
declare
  t date := (now() at time zone 'Asia/Riyadh')::date; ms bigint := (extract(epoch from now()) * 1000)::bigint;
  md text[] := array['2026 TOYOTA CAMRY','2026 TOYOTA HILUX','2026 HYUNDAI ELANTRA','2026 NISSAN PATROL','2026 KIA SPORTAGE','2026 FORD F-150','2026 HYUNDAI TUCSON','2026 TOYOTA LAND CRUISER'];
  cl text[] := array['WHITE','BLACK','SILVER','GREY','BLUE','RED','PEARL WHITE'];
  dr text[] := array['Demo Driver 1','Demo Driver 2','Demo Driver 3','Demo Driver 4','Demo Driver 5','Demo Driver 6','Demo Driver 7','Demo Driver 8'];
  ca text[] := array['Fast Carrier (demo)','North Transport (demo)','Demo Company'];
  ds text[] := array['RIYADH','DAMMAM','QASSIM','TABUK','ABHA','MADINAH'];
  n int := 0; ln text; k int; j int; d1 date; d2 date; ti text; to_ text; id_ text; vin_ text; v jsonb; h bigint; ch text; p1 int; p2 int; cars jsonb := '[]'; mvs jsonb := '[]'; ag int; req jsonb := '[]';
begin
  if not exists (select 1 from public.demo_copy) then raise exception 'not a demo copy'; end if;
  if auth.uid() is not null and not public.is_owner() then raise exception 'owner_protected'; end if;
  for n in 0..329 loop
    -- 0..209 in the yard (lines A1-A30, B1-B25, C1-C15), 210..309 already left, 310..321 at the port, 322..329 came in today
    id_ := 'demo' || n; vin_ := 'DEM' || substr('ABCEFGHJ', n % 8 + 1, 1) || 'ZN26XT' || lpad(((n * 7919 + 1234567) % 10000000)::text, 7, '0');
    v := jsonb_build_object('id', id_, 'vin', vin_, 'desc', md[n % 8 + 1], 'color', cl[(n * 3) % 7 + 1], 'model', '', 'remarks', '', 'upd', ms, 'log', '[]'::jsonb);
    p1 := n % 8; p2 := (n * 5 + 3) % 8; ti := lpad((8 + n % 9)::text, 2, '0') || ':' || lpad(((n * 13) % 60)::text, 2, '0'); to_ := lpad((9 + n % 8)::text, 2, '0') || ':' || lpad(((n * 17) % 60)::text, 2, '0');
    if n between 310 and 321 then
      v := v || jsonb_build_object('port', true, 'zone', '', 'inDate', '', 'outDate', '', 'preBy', 'ALI', 'preAt', ms - n * 60000);
    else
      ag := case when n >= 322 then 0 when n < 210 then (n * 11) % 44 + 1 else (n * 7) % 28 + 2 end; d1 := t - ag;
      if n < 210 then
        -- uneven lines on purpose: some full, some light, some empty
        select i into k from (select i, sum((i * 5 + 3) % 7) over (order by i) c from generate_series(0, 69) i) q where c > n order by i limit 1;
        ln := case when k < 30 then 'A' || (k + 1) when k < 55 then 'B' || (k - 29) else 'C' || (k - 54) end;
      elsif n >= 322 then ln := 'D' || (n - 321);
      else ln := 'B' || (n % 25 + 1); end if;
      v := v || jsonb_build_object('zone', ln, 'inDate', d1, 'inTime', ti, 'inPlate', (1100 + p1 * 111)::text, 'inDriver', dr[p1 + 1], 'inCarrier', ca[p1 % 3 + 1], 'inTruck', 'Trailer', 'inFrom', 'JEDDAH PORT',
             'inNotes', case when n % 17 = 0 then 'Small scratch, front door' else '' end, 'outDate', '', 'inBy', case when n % 2 = 0 then 'ALI' else 'SAMI' end);
      mvs := mvs || jsonb_build_object('id', 'in' || n, 'k', 'in', 'd', d1, 't', ti, 'vid', id_, 'vin', vin_, 'desc', md[n % 8 + 1], 'zone', ln, 'plate', (1100 + p1 * 111)::text, 'drv', dr[p1 + 1], 'car', ca[p1 % 3 + 1],
             'truck', 'Trailer', 'dest', 'JEDDAH PORT', 'notes', '', 'by', case when n % 2 = 0 then 'ALI' else 'SAMI' end, 'at', ms - ag * 86400000::bigint);
      if n between 210 and 309 then
        d2 := case when n < 216 then t else t - 1 - (n % greatest(ag - 1, 1)) end; if d2 < d1 then d2 := d1; end if;
        v := v || jsonb_build_object('outDate', d2, 'outTime', to_, 'outPlate', (1100 + p2 * 111)::text, 'outDriver', dr[p2 + 1], 'outCarrier', ca[p2 % 3 + 1], 'outTruck', 'Trailer', 'dest', ds[n % 6 + 1], 'outBy', 'SAMI');
        mvs := mvs || jsonb_build_object('id', 'out' || n, 'k', 'out', 'd', d2, 't', to_, 'vid', id_, 'vin', vin_, 'desc', md[n % 8 + 1], 'zone', ln, 'plate', (1100 + p2 * 111)::text, 'drv', dr[p2 + 1], 'car', ca[p2 % 3 + 1],
               'truck', 'Trailer', 'dest', ds[n % 6 + 1], 'notes', '', 'by', 'SAMI', 'at', ms - (t - d2) * 86400000::bigint);
      end if;
      if n in (4, 11, 23, 38, 52, 77, 101, 140) then req := req || jsonb_build_object('v', vin_, 'd', ds[n % 6 + 1], 'at', ms); end if;
    end if;
    -- the same bucket number as the app: h = h * 31 + char, 32 bits, then mod 64
    h := 0; foreach ch in array regexp_split_to_array(id_, '') loop h := (h * 31 + ascii(ch)) % 4294967296; end loop;
    cars := cars || jsonb_build_object('b', h % 64, 'v', v);
  end loop;
  delete from public.docs where id like 'yard/%' or id like 'backup/%';
  insert into public.docs (id, data) select 'yard/b_' || lpad(b.b::text, 2, '0'), jsonb_build_object('kind', 'bucket', 'del', '[]'::jsonb, 'v', coalesce((select jsonb_agg(x -> 'v') from jsonb_array_elements(cars) x where (x ->> 'b')::int = b.b), '[]'::jsonb)) from generate_series(0, 63) b(b);
  insert into public.docs (id, data) select 'yard/d_' || (m ->> 'd'), jsonb_build_object('kind', 'day', 'd', m ->> 'd', 'del', '[]'::jsonb, 'm', jsonb_agg(m)) from jsonb_array_elements(mvs) m group by m ->> 'd';
  insert into public.docs (id, data) values ('yard/settings', jsonb_build_object('kind', 'settings', 'L', jsonb_build_object('yard', 'Demo Yard', 'dests', to_jsonb(ds),
      'plates', (select jsonb_agg(jsonb_build_array((1100 + i * 111)::text, dr[i + 1], ca[i % 3 + 1], 'Trailer')) from generate_series(0, 7) i),
      'prefs', jsonb_build_object('entryFrom', 'JEDDAH PORT', 'portU', '[]'::jsonb, 'co', jsonb_build_object('t', ms, 'n', 'Demo Company', 'img', '')))));
  insert into public.docs (id, data) values ('yard/req', jsonb_build_object('kind', 'req', 'at', ms, 'by', 'OWNER', 'hist', '[]'::jsonb, 'lists', jsonb_build_object('ali', jsonb_build_object('at', ms, 'items', req))));
  return 'demo ready: ' || jsonb_array_length(cars) || ' cars';
end $$;
revoke all on function public.demo_fill() from public, anon, authenticated;
select public.demo_fill();
