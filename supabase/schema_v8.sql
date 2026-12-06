-- Cancellazione definitiva della scheda animale tramite PIN. Eseguire dopo schema_v7.sql.
-- Il database elimina anche dati privati, recapito veterinario e messaggi collegati.

revoke delete on public.pets from anon, authenticated;
drop policy if exists pets_owner_delete on public.pets;

create or replace function public.delete_pet_with_pin(p_id uuid, p_pin text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_priv public.pet_private%rowtype;
begin
  if auth.uid() is null then return false; end if;
  select * into v_priv from public.pet_private where pet_id = p_id for update;
  if not found or (v_priv.locked_until is not null and v_priv.locked_until > now()) then
    return false;
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{6}$' or crypt(p_pin, v_priv.pin_hash) <> v_priv.pin_hash then
    update public.pet_private set
      failed_attempts = failed_attempts + 1,
      locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' end
    where pet_id = p_id;
    return false;
  end if;
  delete from public.pets where id = p_id;
  return found;
end $$;

revoke all on function public.delete_pet_with_pin(uuid, text) from public, anon;
grant execute on function public.delete_pet_with_pin(uuid, text) to authenticated;
