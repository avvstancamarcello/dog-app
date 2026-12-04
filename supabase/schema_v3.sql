-- Migrazione DogApp v3: database delle esposizioni canine (indipendente da v2, richiede solo schema.sql).
create table if not exists public.dog_shows (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  title text not null check (char_length(title) between 3 and 120),
  kind text not null check (kind in ('esposizione', 'raduno', 'prova', 'agility', 'altro')),
  organizer text check (char_length(organizer) <= 100),
  start_date date not null,
  end_date date not null,
  street text check (char_length(street) <= 120),
  city text not null check (char_length(city) between 1 and 80),
  province text check (char_length(province) <= 40),
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  website text check (website ~ '^https?://[^\s]{3,200}$'),
  description text check (char_length(description) <= 400),
  verified boolean not null default false,
  created_at timestamptz not null default now(),
  check (end_date >= start_date and end_date <= start_date + 14)
);
create index if not exists dog_shows_start_idx on public.dog_shows (end_date, start_date);
create index if not exists dog_shows_geo_idx on public.dog_shows (lat, lng);

alter table public.dog_shows enable row level security;
revoke all on public.dog_shows from anon, authenticated;
drop policy if exists dog_shows_public_read on public.dog_shows;
create policy dog_shows_public_read on public.dog_shows for select using (true);
grant select on public.dog_shows to anon, authenticated;

create or replace function public.register_show(
  p_title text, p_kind text, p_organizer text, p_start date, p_end date,
  p_street text, p_city text, p_province text,
  p_lat double precision, p_lng double precision, p_website text, p_description text
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if p_start < current_date or p_start > current_date + 730 then
    raise exception 'La data di inizio deve essere futura e entro 2 anni';
  end if;
  if (select count(*) from dog_shows where owner_id = auth.uid() and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Limite giornaliero raggiunto';
  end if;
  insert into dog_shows (owner_id, title, kind, organizer, start_date, end_date, street, city, province, lat, lng, website, description)
  values (auth.uid(), btrim(p_title), p_kind, nullif(btrim(p_organizer), ''), p_start, p_end, nullif(btrim(p_street), ''),
          btrim(p_city), nullif(btrim(p_province), ''), p_lat, p_lng, nullif(btrim(p_website), ''), nullif(btrim(p_description), ''))
  returning id into v_id;
  return v_id;
end $$;

-- Eventi futuri o in corso, per data, con filtro distanza e paginazione.
create or replace function public.nearby_shows(
  p_lat double precision, p_lng double precision, p_radius_km double precision default 100,
  p_kind text default null, p_limit int default 20, p_offset int default 0
) returns table (id uuid, title text, kind text, organizer text, start_date date, end_date date,
                 street text, city text, province text, lat double precision, lng double precision,
                 website text, description text, verified boolean, distance_km double precision)
language sql stable set search_path = public as $$
  select id, title, kind, organizer, start_date, end_date, street, city, province, lat, lng,
         website, description, verified, d from (
    select s.*, 111.2 * sqrt((lat - p_lat) ^ 2 + ((lng - p_lng) * cos(radians(p_lat))) ^ 2) as d
    from dog_shows s where end_date >= current_date and (p_kind is null or kind = p_kind)
  ) t where d <= least(p_radius_km, 3000)
  order by start_date, d limit least(greatest(p_limit, 1), 50) offset greatest(p_offset, 0)
$$;

grant execute on function public.register_show to authenticated;
grant execute on function public.nearby_shows to anon, authenticated;
