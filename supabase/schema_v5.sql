-- Migrazione DogApp v5: quartiere e condominio/edificio + ricerca per luogo.
-- Eseguire DOPO schema_v2.sql, nel SQL Editor di Supabase. Può essere rieseguita.
-- Privacy: la via e il nome del proprietario non sono mai restituiti dalla ricerca pubblica.

alter table public.pets add column if not exists neighborhood text check (char_length(neighborhood) <= 80);
alter table public.pets add column if not exists building text check (char_length(building) <= 120);
create index if not exists pets_city_idx on public.pets (lower(city));

-- Registrazione con quartiere e condominio (facoltativi).
drop function if exists public.register_pet(text, text, text, text, double precision, double precision, text, boolean, text, text, boolean);
create or replace function public.register_pet(
  p_name text, p_notes text, p_street text, p_city text,
  p_lat double precision, p_lng double precision,
  p_photo text, p_consent boolean, p_microchip text, p_email text,
  p_verify boolean default false,
  p_neighborhood text default null, p_building text default null
) returns table (id uuid, pin text)
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_pin text := lpad((floor(random() * 1000000))::int::text, 6, '0');
  v_id uuid;
  v_chip text := nullif(regexp_replace(coalesce(p_microchip, ''), '\s', '', 'g'), '');
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if p_verify and (v_chip is null or v_chip !~ '^[0-9]{15}$' or coalesce(p_email, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
    raise exception 'Per il profilo verificato servono microchip di 15 cifre ed email valida';
  end if;
  insert into pets (owner_id, name, notes, street, city, neighborhood, building, lat, lng, photo, consent, verify_requested)
  values (auth.uid(), p_name, p_notes, p_street, p_city, nullif(btrim(p_neighborhood), ''), nullif(btrim(p_building), ''),
          p_lat, p_lng, p_photo, p_consent, coalesce(p_verify, false))
  returning pets.id into v_id;
  begin
    insert into pet_private (pet_id, pin_hash, microchip, email)
    values (v_id, crypt(v_pin, gen_salt('bf')), v_chip, nullif(p_email, ''));
  exception when unique_violation then
    raise exception 'Questo microchip risulta già registrato';
  end;
  return query select v_id, v_pin;
end $$;

-- Modifica della residenza (stessa logica di PIN/proprietario di prima) con quartiere e condominio.
drop function if exists public.update_pet_residence(uuid, text, text, text, double precision, double precision);
create or replace function public.update_pet_residence(
  p_id uuid, p_pin text, p_street text, p_city text,
  p_lat double precision, p_lng double precision,
  p_neighborhood text default null, p_building text default null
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

  update pets set street = p_street, city = p_city,
    neighborhood = nullif(btrim(p_neighborhood), ''), building = nullif(btrim(p_building), ''),
    lat = p_lat, lng = p_lng, updated_at = now()
  where id = p_id;
  return true;
end $$;

-- Ricerca pubblica per città/Comune, quartiere, condominio (corrispondenza parziale, senza maiuscole).
create or replace function public.search_pets(
  p_city text default null, p_neighborhood text default null, p_building text default null,
  p_limit int default 8
) returns table (id uuid, name text, photo text, city text, neighborhood text, building text,
                 lat double precision, lng double precision, verified boolean, verify_requested boolean)
language sql stable set search_path = public as $$
  select id, name, photo, city, neighborhood, building, lat, lng, verified, verify_requested from pets
  where consent
    and (nullif(btrim(p_city), '') is null or city ilike '%' || replace(replace(replace(btrim(p_city), '\', '\\'), '%', '\%'), '_', '\_') || '%')
    and (nullif(btrim(p_neighborhood), '') is null or neighborhood ilike '%' || replace(replace(replace(btrim(p_neighborhood), '\', '\\'), '%', '\%'), '_', '\_') || '%')
    and (nullif(btrim(p_building), '') is null or building ilike '%' || replace(replace(replace(btrim(p_building), '\', '\\'), '%', '\%'), '_', '\_') || '%')
  order by created_at desc
  limit least(greatest(p_limit, 1), 50)
$$;

grant execute on function public.register_pet, public.update_pet_residence, public.search_pets
  to authenticated;
grant execute on function public.search_pets to anon;
