-- Recapito veterinario facoltativo. Eseguire dopo schema_v6.sql.
-- Il recapito è visibile solo per schede pubbliche e può essere rimosso dal registrante o con il PIN.

create table if not exists public.pet_vet_contacts (
  pet_id uuid primary key references public.pets(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 100),
  phone text not null check (phone ~ '^[0-9+ ()./-]{6,25}$' and length(regexp_replace(phone, '[^0-9]', '', 'g')) >= 6)
);
alter table public.pet_vet_contacts enable row level security;
revoke all on public.pet_vet_contacts from public, anon, authenticated;

create or replace function public.register_pet_with_vet(
  p_name text, p_notes text, p_street text, p_city text,
  p_lat double precision, p_lng double precision,
  p_photo text, p_consent boolean, p_microchip text, p_email text,
  p_verify boolean, p_neighborhood text, p_building text,
  p_vet_name text, p_vet_phone text, p_vet_consent boolean
) returns table (id uuid, pin text)
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_pet record;
begin
  if not coalesce(p_consent, false) or not coalesce(p_vet_consent, false) then
    raise exception 'Occorrono il consenso alla scheda pubblica e l''accordo del veterinario';
  end if;
  if char_length(btrim(coalesce(p_vet_name, ''))) not between 1 and 100
     or btrim(coalesce(p_vet_phone, '')) !~ '^[0-9+ ()./-]{6,25}$'
     or length(regexp_replace(coalesce(p_vet_phone, ''), '[^0-9]', '', 'g')) < 6 then
    raise exception 'Nome o telefono professionale del veterinario non valido';
  end if;
  select * into v_pet from public.register_pet(
    p_name, p_notes, p_street, p_city, p_lat, p_lng, p_photo, p_consent,
    p_microchip, p_email, p_verify, p_neighborhood, p_building
  );
  insert into public.pet_vet_contacts (pet_id, name, phone)
    values (v_pet.id, btrim(p_vet_name), btrim(p_vet_phone));
  return query select v_pet.id::uuid, v_pet.pin::text;
end $$;

create or replace function public.get_pet_vet_contact(p_id uuid)
returns table (name text, phone text)
language sql stable security definer set search_path = public as $$
  select v.name, v.phone from public.pet_vet_contacts v
  join public.pets p on p.id = v.pet_id
  where p.id = p_id and p.consent
$$;

create or replace function public.remove_pet_vet_contact(p_id uuid, p_pin text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner uuid;
  v_priv public.pet_private%rowtype;
begin
  if auth.uid() is null then return false; end if;
  select owner_id into v_owner from public.pets where id = p_id;
  if v_owner is null then return false; end if;
  if v_owner <> auth.uid() then
    select * into v_priv from public.pet_private where pet_id = p_id for update;
    if not found or (v_priv.locked_until is not null and v_priv.locked_until > now()) then return false; end if;
    if p_pin is null or crypt(p_pin, v_priv.pin_hash) <> v_priv.pin_hash then
      update public.pet_private set
        failed_attempts = failed_attempts + 1,
        locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' end
      where pet_id = p_id;
      return false;
    end if;
    update public.pet_private set failed_attempts = 0, locked_until = null where pet_id = p_id;
  end if;
  delete from public.pet_vet_contacts where pet_id = p_id;
  return true;
end $$;

revoke all on function public.register_pet_with_vet(text, text, text, text, double precision, double precision, text, boolean, text, text, boolean, text, text, text, text, boolean) from public, anon;
revoke all on function public.get_pet_vet_contact(uuid) from public;
revoke all on function public.remove_pet_vet_contact(uuid, text) from public, anon;
grant execute on function public.register_pet_with_vet(text, text, text, text, double precision, double precision, text, boolean, text, text, boolean, text, text, text, text, boolean) to authenticated;
grant execute on function public.get_pet_vet_contact(uuid) to anon, authenticated;
grant execute on function public.remove_pet_vet_contact(uuid, text) to authenticated;
