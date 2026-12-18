-- Test de la migration 11 : buckets de stockage
-- Execution : Get-Content supabase\tests\buckets.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1 > $env:TEMP\buc_out.txt 2>&1
-- Attendu : 23 lignes "NOTICE:  OK" (22 controles + 1re ligne doublee), 4 lignes DO, ROLLBACK.

begin;

create function pg_temp.verifie(p_nom text, p_ok boolean)
returns void language plpgsql as $$
begin
  if p_ok is true then
    raise notice 'OK %', p_nom;
  else
    raise exception 'ECHEC % : condition fausse', p_nom;
  end if;
end;
$$;

create function pg_temp.memes(a text[], b text[])
returns boolean language sql immutable as $$
  select a @> b and a <@ b;
$$;

-- ---------------------------------------------------------------------------
-- 1 a 4. Buckets : existence, visibilite, limites, types, noms
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('1a les 4 buckets existent',
    (select count(*) = 4 from storage.buckets b
      where b.id in ('photos', 'actualites', 'signatures', 'quittances')));
  perform pg_temp.verifie('1b photos public',
    (select b.public from storage.buckets b where b.id = 'photos'));
  perform pg_temp.verifie('1c actualites public',
    (select b.public from storage.buckets b where b.id = 'actualites'));
  perform pg_temp.verifie('1d signatures prive',
    (select not b.public from storage.buckets b where b.id = 'signatures'));
  perform pg_temp.verifie('1e quittances prive',
    (select not b.public from storage.buckets b where b.id = 'quittances'));

  perform pg_temp.verifie('2a photos limite 2 Mo',
    (select b.file_size_limit = 2097152 from storage.buckets b where b.id = 'photos'));
  perform pg_temp.verifie('2b actualites limite 10 Mo',
    (select b.file_size_limit = 10485760 from storage.buckets b where b.id = 'actualites'));
  perform pg_temp.verifie('2c signatures limite 1 Mo',
    (select b.file_size_limit = 1048576 from storage.buckets b where b.id = 'signatures'));
  perform pg_temp.verifie('2d quittances limite 1 Mo',
    (select b.file_size_limit = 1048576 from storage.buckets b where b.id = 'quittances'));

  perform pg_temp.verifie('3a photos : jpeg, png, webp',
    (select pg_temp.memes(b.allowed_mime_types,
       array['image/jpeg', 'image/png', 'image/webp'])
       from storage.buckets b where b.id = 'photos'));
  perform pg_temp.verifie('3b actualites : images et pdf',
    (select pg_temp.memes(b.allowed_mime_types,
       array['image/jpeg', 'image/png', 'image/gif', 'image/webp', 'application/pdf'])
       from storage.buckets b where b.id = 'actualites'));
  perform pg_temp.verifie('3c signatures : png, jpeg, webp',
    (select pg_temp.memes(b.allowed_mime_types,
       array['image/png', 'image/jpeg', 'image/webp'])
       from storage.buckets b where b.id = 'signatures'));
  perform pg_temp.verifie('3d quittances : pdf seulement',
    (select pg_temp.memes(b.allowed_mime_types, array['application/pdf'])
       from storage.buckets b where b.id = 'quittances'));
  perform pg_temp.verifie('3e aucune video acceptee dans actualites',
    not exists (select 1 from storage.buckets b,
                       unnest(b.allowed_mime_types) m
                 where b.id = 'actualites' and m like 'video/%'));

  perform pg_temp.verifie('4a nom = identifiant pour les 4 buckets',
    (select count(*) = 4 from storage.buckets b
      where b.name = b.id
        and b.id in ('photos', 'actualites', 'signatures', 'quittances')));
end;
$$;

-- ---------------------------------------------------------------------------
-- 5a, 5b, 5g. storage.objects : RLS activee, policies seulement sur photos (migration 33)
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('5a RLS activee sur storage.objects',
    (select c.relrowsecurity from pg_class c
      where c.oid = 'storage.objects'::regclass));
  perform pg_temp.verifie('5b aucune policy ne vise actualites, signatures ni quittances',
    (select count(*) = 0 from pg_policies p
      where p.schemaname = 'storage' and p.tablename = 'objects'
        and (coalesce(p.qual, '') || coalesce(p.with_check, ''))
            ~ '(actualites|signatures|quittances)'));
  perform pg_temp.verifie('5g seules les 4 policies de la migration 33 visent photos',
    (select count(*) = 4 and bool_and(p.policyname like 'photos\_%\_dossier\_propre')
       from pg_policies p
      where p.schemaname = 'storage' and p.tablename = 'objects'
        and (coalesce(p.qual, '') || coalesce(p.with_check, '')) ~ 'photos'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 5c, 5d. L'API ne peut rien ecrire hors de son dossier photos, ni dans les buckets prives
-- ---------------------------------------------------------------------------
do $$
begin
  set local role anon;
  begin
    insert into storage.objects (bucket_id, name) values ('photos', 'p/intrus.png');
    reset role;
    raise exception 'ECHEC 5c : anon ecrit dans storage.objects';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 5c anon n''ecrit pas dans les buckets';
  end;

  set local role authenticated;
  begin
    insert into storage.objects (bucket_id, name) values ('quittances', 'p/intrus.pdf');
    reset role;
    raise exception 'ECHEC 5d : authenticated ecrit dans storage.objects';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 5d authenticated n''ecrit pas dans les buckets';
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5e, 5f. L'API ne liste rien, meme dans un bucket public (listing ferme)
-- ---------------------------------------------------------------------------
do $$
declare
  n integer;
begin
  insert into storage.objects (bucket_id, name)
  values ('quittances', 'p/a.pdf'), ('photos', 'p/a.png');

  set local role anon;
  select count(*) into n from storage.objects
   where bucket_id in ('quittances', 'photos');
  reset role;
  perform pg_temp.verifie('5e anon ne liste aucun objet', n = 0);

  set local role authenticated;
  select count(*) into n from storage.objects
   where bucket_id in ('quittances', 'photos');
  reset role;
  perform pg_temp.verifie('5f authenticated ne liste aucun objet', n = 0);
end;
$$;

rollback;