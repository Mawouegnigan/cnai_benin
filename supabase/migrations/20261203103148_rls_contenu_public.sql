-- Lot 2 RLS : contenu public (annonces et actualites).
-- Lecture publique du contenu actif ou publie ; ecriture et lecture complete
-- reservees a l'admin national (public.est_admin_national()).
-- auteur_id est masque a anon par des droits de lecture colonne par colonne :
-- cote application, anon doit lister ses colonnes (pas de select *).

alter table public.annonces enable row level security;
alter table public.actualites enable row level security;

-- Fonctions de validation appelees par les contraintes CHECK : l'appelant
-- doit pouvoir les executer (elles sont pures, sans acces aux tables).
grant execute on function public.annonce_lien_valide(text) to authenticated;
grant execute on function public.actualite_chemin_valide(public.type_media, text) to authenticated;
grant execute on function public.actualite_video_url_valide(public.type_media, text) to authenticated;

-- ===== annonces =====
grant select (id, texte, lien, ordre, active, created_at, updated_at)
  on public.annonces to anon;
grant select, insert, update, delete on public.annonces to authenticated;

create policy annonces_lecture_publique on public.annonces
  for select to anon, authenticated
  using (active);

create policy annonces_lecture_admin on public.annonces
  for select to authenticated
  using ((select public.est_admin_national()));

create policy annonces_insertion_admin on public.annonces
  for insert to authenticated
  with check ((select public.est_admin_national()) and auteur_id = (select auth.uid()));

create policy annonces_modification_admin on public.annonces
  for update to authenticated
  using ((select public.est_admin_national()))
  with check ((select public.est_admin_national()));

create policy annonces_suppression_admin on public.annonces
  for delete to authenticated
  using ((select public.est_admin_national()));

-- ===== actualites =====
grant select (id, rubrique, type_media, titre, contenu, fichier_path, video_url,
              publiee, publiee_le, created_at, updated_at)
  on public.actualites to anon;
grant select, insert, update, delete on public.actualites to authenticated;

create policy actualites_lecture_publique on public.actualites
  for select to anon, authenticated
  using (publiee);

create policy actualites_lecture_admin on public.actualites
  for select to authenticated
  using ((select public.est_admin_national()));

create policy actualites_insertion_admin on public.actualites
  for insert to authenticated
  with check ((select public.est_admin_national()) and auteur_id = (select auth.uid()));

create policy actualites_modification_admin on public.actualites
  for update to authenticated
  using ((select public.est_admin_national()))
  with check ((select public.est_admin_national()));

create policy actualites_suppression_admin on public.actualites
  for delete to authenticated
  using ((select public.est_admin_national()));