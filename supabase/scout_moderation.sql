-- La policy deve già esistere. Impedisce ai client di autoapprovare i video.
alter policy "Inserimento video solo registrati non anonimi" on public.scout_videos
with check (
  auth.uid() = user_id
  and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  and approvato = false
);
