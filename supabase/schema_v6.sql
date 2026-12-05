-- Schema v6: ricerca anche per Via/Piazza (la colonna pets.street esiste già).
-- Eseguire dopo schema_v5.sql. La via viene usata solo come filtro e non è restituita nei risultati.

drop function if exists public.search_pets(text, text, text, int);
create or replace function public.search_pets(
  p_city text default null, p_neighborhood text default null, p_building text default null,
  p_limit int default 8, p_street text default null
) returns table (id uuid, name text, photo text, city text, neighborhood text, building text,
                 lat double precision, lng double precision, verified boolean, verify_requested boolean)
language sql stable set search_path = public as $$
  select id, name, photo, city, neighborhood, building, lat, lng, verified, verify_requested from pets
  where consent
    and (nullif(btrim(p_city), '') is null or city ilike '%' || replace(replace(replace(btrim(p_city), '\', '\\'), '%', '\%'), '_', '\_') || '%')
    and (nullif(btrim(p_street), '') is null or street ilike '%' || replace(replace(replace(btrim(p_street), '\', '\\'), '%', '\%'), '_', '\_') || '%')
    and (nullif(btrim(p_neighborhood), '') is null or neighborhood ilike '%' || replace(replace(replace(btrim(p_neighborhood), '\', '\\'), '%', '\%'), '_', '\_') || '%')
    and (nullif(btrim(p_building), '') is null or building ilike '%' || replace(replace(replace(btrim(p_building), '\', '\\'), '%', '\%'), '_', '\_') || '%')
  order by created_at desc
  limit least(greatest(p_limit, 1), 50)
$$;

grant execute on function public.search_pets(text, text, text, int, text) to anon, authenticated;
