-- Migrazione DogApp v2: profili verificati, contatto anonimo tra proprietari, professionisti.
-- Eseguire DOPO schema.sql, una sola volta, nel SQL Editor di Supabase.

-- 1) Profili verificati ------------------------------------------------------
-- verify_requested: l'utente ha fornito microchip (15 cifre) ed email.
-- verified: impostato solo dal gestore (SQL Editor / Comune) dopo il controllo sull'anagrafe canina.
alter table public.pets add column if not exists verify_requested boolean not null default false;
alter table public.pets add column if not exists verified boolean not null default false;
create unique index if not exists pet_private_microchip_uniq
  on public.pet_private (microchip) where microchip is not null;

drop function if exists public.register_pet(text, text, text, text, double precision, double precision, text, boolean, text, text);
create or replace function public.register_pet(
  p_name text, p_notes text, p_street text, p_city text,
  p_lat double precision, p_lng double precision,
  p_photo text, p_consent boolean, p_microchip text, p_email text,
  p_verify boolean default false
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
  insert into pets (owner_id, name, notes, street, city, lat, lng, photo, consent, verify_requested)
  values (auth.uid(), p_name, p_notes, p_street, p_city, p_lat, p_lng, p_photo, p_consent, coalesce(p_verify, false))
  returning pets.id into v_id;
  begin
    insert into pet_private (pet_id, pin_hash, microchip, email)
    values (v_id, crypt(v_pin, gen_salt('bf')), v_chip, nullif(p_email, ''));
  exception when unique_violation then
    raise exception 'Questo microchip risulta già registrato';
  end;
  return query select v_id, v_pin;
end $$;

drop function if exists public.nearby_pets(double precision, double precision, int);
create or replace function public.nearby_pets(
  p_lat double precision, p_lng double precision, p_limit int default 8
) returns table (id uuid, name text, photo text, city text, lat double precision, lng double precision,
                 verified boolean, verify_requested boolean)
language sql stable set search_path = public as $$
  select id, name, photo, city, lat, lng, verified, verify_requested from pets
  where consent
  order by (lat - p_lat) ^ 2 + ((lng - p_lng) * cos(radians(p_lat))) ^ 2
  limit least(greatest(p_limit, 1), 50)
$$;

-- 2) Contatto anonimo tra proprietari ----------------------------------------
-- Nessun dato personale è scambiato: il mittente è un id anonimo, il proprietario risponde nell'app.
create table if not exists public.contact_messages (
  id uuid primary key default gen_random_uuid(),
  pet_id uuid not null references public.pets(id) on delete cascade,
  sender_id uuid not null,
  message text not null check (char_length(message) between 1 and 500),
  reply text check (char_length(reply) between 1 and 500),
  created_at timestamptz not null default now(),
  replied_at timestamptz
);
alter table public.contact_messages enable row level security;
revoke all on public.contact_messages from anon, authenticated;

create or replace function public.send_contact(p_pet_id uuid, p_message text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_msg text := btrim(coalesce(p_message, ''));
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if char_length(v_msg) not between 1 and 500 then raise exception 'Messaggio da 1 a 500 caratteri'; end if;
  if not exists (select 1 from pets where id = p_pet_id and consent and owner_id <> auth.uid()) then
    raise exception 'Animale non contattabile';
  end if;
  if (select count(*) from contact_messages where sender_id = auth.uid() and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Troppi messaggi: riprova più tardi';
  end if;
  insert into contact_messages (pet_id, sender_id, message) values (p_pet_id, auth.uid(), v_msg) returning id into v_id;
  return v_id;
end $$;

-- role = 'owner': messaggi ricevuti per i miei animali; 'sender': messaggi che ho inviato.
create or replace function public.my_contacts()
returns table (id uuid, pet_name text, message text, reply text, created_at timestamptz, role text)
language sql stable security definer set search_path = public as $$
  select m.id, p.name, m.message, m.reply, m.created_at, 'owner'
    from contact_messages m join pets p on p.id = m.pet_id where p.owner_id = auth.uid()
  union all
  select m.id, p.name, m.message, m.reply, m.created_at, 'sender'
    from contact_messages m join pets p on p.id = m.pet_id where m.sender_id = auth.uid()
  order by created_at desc limit 100
$$;

create or replace function public.reply_contact(p_id uuid, p_reply text)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_rep text := btrim(coalesce(p_reply, ''));
begin
  if auth.uid() is null or char_length(v_rep) not between 1 and 500 then return false; end if;
  update contact_messages m set reply = v_rep, replied_at = now()
  from pets p where m.id = p_id and p.id = m.pet_id and p.owner_id = auth.uid();
  return found;
end $$;

-- 3) Professionisti: veterinari, addestratori, tolettatori, dog sitter -------------
-- I dati dell'attività sono pubblici per scelta esplicita (consenso richiesto in registrazione).
create table if not exists public.pros (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  category text not null check (category in ('veterinario', 'addestratore', 'tolettatore', 'dogsitter')),
  name text not null check (char_length(name) between 2 and 100),
  street text check (char_length(street) <= 120),
  city text not null check (char_length(city) between 1 and 80),
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  phone text not null check (phone ~ '^[0-9+ ()./-]{6,25}$'),
  website text check (website ~ '^https?://[^\s]{3,200}$'),
  description text check (char_length(description) <= 300),
  verified boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.pros enable row level security;
revoke all on public.pros from anon, authenticated;
drop policy if exists pros_public_read on public.pros;
create policy pros_public_read on public.pros for select using (true);
grant select on public.pros to anon, authenticated;

create or replace function public.register_pro(
  p_category text, p_name text, p_street text, p_city text,
  p_lat double precision, p_lng double precision,
  p_phone text, p_website text, p_description text, p_consent boolean
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if not coalesce(p_consent, false) then raise exception 'Serve il consenso alla pubblicazione'; end if;
  if (select count(*) from pros where owner_id = auth.uid()) >= 3 then
    raise exception 'Limite di 3 attività per utente';
  end if;
  insert into pros (owner_id, category, name, street, city, lat, lng, phone, website, description)
  values (auth.uid(), p_category, btrim(p_name), nullif(btrim(p_street), ''), btrim(p_city), p_lat, p_lng,
          btrim(p_phone), nullif(btrim(p_website), ''), nullif(btrim(p_description), ''))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.nearby_pros(
  p_category text, p_lat double precision, p_lng double precision,
  p_radius_km double precision default 10, p_limit int default 30
) returns table (id uuid, name text, street text, city text, phone text, website text,
                 description text, verified boolean, distance_km double precision)
language sql stable set search_path = public as $$
  select id, name, street, city, phone, website, description, verified, d from (
    select p.*, 111.2 * sqrt((lat - p_lat) ^ 2 + ((lng - p_lng) * cos(radians(p_lat))) ^ 2) as d
    from pros p where category = p_category
  ) t where d <= least(p_radius_km, 500) order by d limit least(greatest(p_limit, 1), 50)
$$;

grant execute on function public.register_pet, public.nearby_pets, public.send_contact, public.my_contacts,
  public.reply_contact, public.register_pro, public.nearby_pros to authenticated;
grant execute on function public.nearby_pets, public.nearby_pros to anon;
