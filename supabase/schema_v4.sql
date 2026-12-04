-- Migrazione DogApp v4: elenco link giuridici per l'Angolo della Legge. Rieseguibile.
create table if not exists public.legal_links (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 3 and 200),
  url text not null check (url ~ '^https://[^\s]{3,250}$'),
  source text check (char_length(source) <= 100),
  category text not null default 'news' check (category in ('normativa', 'news', 'amministrazione')),
  scope text check (char_length(scope) <= 60),
  summary text check (char_length(summary) <= 300),
  published_at date not null default current_date,
  created_at timestamptz not null default now()
);
create index if not exists legal_links_pub_idx on public.legal_links (published_at desc);

alter table public.legal_links enable row level security;
revoke all on public.legal_links from anon, authenticated;
grant select on public.legal_links to anon, authenticated;
drop policy if exists legal_links_public_read on public.legal_links;
create policy legal_links_public_read on public.legal_links for select using (true);
-- Nessuna scrittura dai client: i link si aggiungono dal Table Editor o SQL Editor di Supabase.

insert into public.legal_links (title, url, source, category, scope, summary)
select * from (values
  ('Normattiva - Portale della legislazione vigente', 'https://www.normattiva.it', 'Presidenza del Consiglio', 'normativa', 'Italia', 'Testi ufficiali delle leggi (es. Legge 281/1991 sugli animali d''affezione).'),
  ('Ministero della Salute - Cani e animali da compagnia', 'https://www.salute.gov.it', 'Ministero della Salute', 'amministrazione', 'Italia', 'Anagrafe, ordinanze e indicazioni sanitarie.'),
  ('Roma Capitale - Tutela degli animali', 'https://www.comune.roma.it', 'Roma Capitale', 'amministrazione', 'Roma', 'Regolamenti comunali e servizi per i proprietari.')
) v(title, url, source, category, scope, summary)
where not exists (select 1 from public.legal_links);
