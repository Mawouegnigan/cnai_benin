-- Migration 33 : photo de profil (facultative)
-- 1. profils.photo_path : jusqu'ici sans aucun controle (ni garde, ni contrainte), un membre
--    pouvait y ecrire n'importe quelle chaine, dont le chemin du dossier d'un autre.
--    Desormais : nul, ou {id du profil}/{nom simple}.{jpg|png|webp}.
-- 2. storage.objects : la migration 11 n'a pose aucune policy, donc aucun membre ne pouvait
--    deposer de photo. Policies limitees au bucket photos : chacun ne lit, depose, remplace
--    et supprime que dans son propre dossier (premier dossier du chemin = auth.uid()).
--    La lecture publique par URL du bucket public ne depend pas de ces policies.
-- Le bucket actualites (ecriture par l'admin national) n'est pas traite ici.

alter table public.profils
  add constraint profils_photo_path_valide
  check (
    photo_path is null
    or photo_path ~ ('^' || id::text || '/[A-Za-z0-9_-]+\.(jpg|png|webp)$')
  );

create policy photos_select_dossier_propre on storage.objects
  for select to authenticated
  using (
    bucket_id = 'photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy photos_insert_dossier_propre on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy photos_update_dossier_propre on storage.objects
  for update to authenticated
  using (
    bucket_id = 'photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy photos_delete_dossier_propre on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
