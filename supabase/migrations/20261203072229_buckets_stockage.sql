-- Migration 11 : buckets de stockage
-- Quatre buckets : photos et actualites (publics : lecture par URL), signatures et
-- quittances (prives). Taille maximale et types de fichiers imposes par le bucket.
-- Aucune policy sur storage.objects ici : sans policy, l'API ne peut ni ecrire, ni
-- lister, ni supprimer, et les buckets prives restent fermes. Les policies (premier
-- dossier du chemin = identifiant du profil ; ecriture des actualites reservee a
-- l'admin national) viennent dans la migration RLS dediee.
-- Pas de video televersee : une video d'actualite sera un lien vers une plateforme
-- externe (decision du 3 dec.), pour ne pas surcharger le stockage.
-- Convention de chemin : {profil_id}/... pour photos, signatures et quittances.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('photos', 'photos', true, 2097152,
    array['image/jpeg', 'image/png', 'image/webp']),
  ('actualites', 'actualites', true, 10485760,
    array['image/jpeg', 'image/png', 'image/gif', 'image/webp', 'application/pdf']),
  ('signatures', 'signatures', false, 1048576,
    array['image/png', 'image/jpeg', 'image/webp']),
  ('quittances', 'quittances', false, 1048576,
    array['application/pdf'])
on conflict (id) do update
  set name = excluded.name,
      public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;