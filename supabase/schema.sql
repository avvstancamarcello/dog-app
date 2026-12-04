-- Schema DogApp per Supabase (PostgreSQL).
-- Prerequisito: Authentication > Providers > abilitare "Anonymous sign-ins".
create extension if not exists pgcrypto;

create table public.pets (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  name text not null check (char_length(name) between 1 and 80),
  notes text check (char_length(notes) <= 300),
  street text check (char_length(street) <= 120),
  city text check (char_length(city) <= 80),
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  photo text check (char_length(photo) <= 150000),
  consent boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Dati riservati: mai leggibili dai client.
create table public.pet_private (
  pet_id uuid primary key references public.pets(id) on delete cascade,
  pin_hash text not null,
  microchip text,
  email text,
  failed_attempts int not null default 0,
  locked_until timestamptz
);

alter table public.pets enable row level security;
alter table public.pet_private enable row level security;

-- Lettura pubblica solo dei record con consenso alla pubblicazione.
create policy pets_public_read on public.pets for select using (consent);
create policy pets_owner_read on public.pets for select using (owner_id = auth.uid());

-- Nessun insert/delete diretto; update diretto solo ai campi non legati alla residenza.
revoke insert, update, delete on public.pets from anon, authenticated;
grant update (name, notes, photo, consent) on public.pets to authenticated;
create policy pets_owner_update on public.pets for update
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy pets_owner_delete on public.pets for delete using (owner_id = auth.uid());
grant delete on public.pets to authenticated;

revoke all on public.pet_private from anon, authenticated;

-- Registrazione: restituisce l'id e il PIN (mostrato una sola volta).
create or replace function public.register_pet(
  p_name text, p_notes text, p_street text, p_city text,
  p_lat double precision, p_lng double precision,
  p_photo text, p_consent boolean, p_microchip text, p_email text
) returns table (id uuid, pin text)
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_pin text := lpad((floor(random() * 1000000))::int::text, 6, '0');
  v_id uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  insert into pets (owner_id, name, notes, street, city, lat, lng, photo, consent)
  values (auth.uid(), p_name, p_notes, p_street, p_city, p_lat, p_lng, p_photo, p_consent)
  returning pets.id into v_id;
  insert into pet_private (pet_id, pin_hash, microchip, email)
  values (v_id, crypt(v_pin, gen_salt('bf')), nullif(p_microchip, ''), nullif(p_email, ''));
  return query select v_id, v_pin;
end $$;

-- Modifica della residenza: solo il registrante (stesso utente) oppure chi conosce il PIN.
-- Con PIN corretto la proprietà passa all'utente corrente (nuovo dispositivo).
create or replace function public.update_pet_residence(
  p_id uuid, p_pin text, p_street text, p_city text,
  p_lat double precision, p_lng double precision
) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner uuid;
  v_priv pet_private%rowtype;
begin
  if auth.uid() is null then return false; end if;
  select owner_id into v_owner from pets where id = p_id;
  if v_owner is null then return false; end if;

  if v_owner <> auth.uid() then
    select * into v_priv from pet_private where pet_id = p_id for update;
    if v_priv.locked_until is not null and v_priv.locked_until > now() then return false; end if;
    if p_pin is null or crypt(p_pin, v_priv.pin_hash) <> v_priv.pin_hash then
      update pet_private set
        failed_attempts = failed_attempts + 1,
        locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' end
      where pet_id = p_id;
      return false;
    end if;
    update pet_private set failed_attempts = 0, locked_until = null where pet_id = p_id;
    update pets set owner_id = auth.uid() where id = p_id;
  end if;

  update pets set street = p_street, city = p_city, lat = p_lat, lng = p_lng, updated_at = now()
  where id = p_id;
  return true;
end $$;

-- Cani più vicini al punto indicato (solo record pubblici). Non espone la via.
create or replace function public.nearby_pets(
  p_lat double precision, p_lng double precision, p_limit int default 8
) returns table (id uuid, name text, photo text, city text, lat double precision, lng double precision)
language sql stable set search_path = public as $$
  select id, name, photo, city, lat, lng from pets
  where consent
  order by (lat - p_lat) ^ 2 + ((lng - p_lng) * cos(radians(p_lat))) ^ 2
  limit least(greatest(p_limit, 1), 50)
$$;

grant execute on function public.register_pet, public.update_pet_residence, public.nearby_pets
  to anon, authenticated;
