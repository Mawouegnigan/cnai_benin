-- Test de la migration 33 : photo de profil (contrainte photo_path et policies du bucket photos)
-- Execution : Get-Content supabase\tests\photos_profil.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Attendu : 18 controles (1a a 3e), aucune ligne ECHEC / ERROR, puis ROLLBACK.
-- Tout est annule a la fin (rollback).
--
-- Acteurs : f1 = membre A, f2 = membre B (profils crees par le proprietaire, gardes inactives).
-- Les acteurs API sont simules avec le role authenticated et un JWT factice.
-- Pas de test de suppression par SQL : le stockage refuse les suppressions directes
-- dans ses tables ; les policies update et delete sont verifiees par leur presence.
\set ON_ERROR_STOP on
begin;

create function pg_temp.verifier(p_condition boolean, p_label text)
returns void
language plpgsql
as $$
begin
  if p_condition is not true then
    raise exception 'ECHEC %', p_label;
  end if;
  raise notice 'OK %', p_label;
end;
$$;

-- Execute p_sql en tant qu'utilisateur API p_acteur et compare le SQLSTATE obtenu
-- ('aucune' = pas d'erreur) a celui attendu.
create function pg_temp.essayer(p_acteur uuid, p_sql text, p_attendu text, p_label text)
returns void
language plpgsql
as $$
declare
  v_obtenu text;
  v_msg text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_acteur, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_acteur::text, ''), true);
  set local role authenticated;
  begin
    execute p_sql;
    v_obtenu := 'aucune';
  exception when others then
    v_obtenu := sqlstate;
    v_msg := sqlerrm;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if v_obtenu is distinct from p_attendu then
    raise exception 'ECHEC % : attendu %, obtenu % (%)',
      p_label, p_attendu, v_obtenu, coalesce(v_msg, 'pas d''erreur');
  end if;
  raise notice 'OK %', p_label;
end;
$$;

-- Compte les lignes renvoyees par p_sql (select count(*) ...) vues par l'acteur API.
create function pg_temp.compter(p_acteur uuid, p_sql text)
returns bigint
language plpgsql
as $$
declare
  v_n bigint;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_acteur, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_acteur::text, ''), true);
  set local role authenticated;
  execute p_sql into v_n;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  return v_n;
end;
$$;

-- ---------------------------------------------------------------------------
-- Fixtures (executees par le proprietaire)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1', 'ph1@test.local'),
  ('00000000-0000-0000-0000-0000000000f2', 'ph2@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select v.id, v.nom, 'Test', v.email, v.tel, c.departement_id, c.id
from (values
  ('00000000-0000-0000-0000-0000000000f1'::uuid, 'PhotoA', 'ph1@test.local', '0100003301'),
  ('00000000-0000-0000-0000-0000000000f2'::uuid, 'PhotoB', 'ph2@test.local', '0100003302')
) as v (id, nom, email, tel)
cross join lateral (
  select departement_id, id from public.communes order by id limit 1
) as c;

-- Un objet deja present dans le dossier de B (depose par le proprietaire).
insert into storage.objects (bucket_id, name)
values ('photos', '00000000-0000-0000-0000-0000000000f2/2.jpg');

-- ---------------------------------------------------------------------------
-- 1. Structure
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifier(
    exists (
      select 1 from pg_constraint
      where conrelid = 'public.profils'::regclass
        and conname = 'profils_photo_path_valide'
        and contype = 'c'
    ),
    '1a contrainte profils_photo_path_valide presente');
  perform pg_temp.verifier(
    (select count(*) from pg_policies
     where schemaname = 'storage' and tablename = 'objects'
       and policyname like 'photos\_%\_dossier\_propre') = 4,
    '1b quatre policies photos sur storage.objects');
  perform pg_temp.verifier(
    (select array_agg(cmd order by cmd) from pg_policies
     where schemaname = 'storage' and tablename = 'objects'
       and policyname like 'photos\_%\_dossier\_propre')
      = array['DELETE', 'INSERT', 'SELECT', 'UPDATE'],
    '1c les policies couvrent select, insert, update et delete');
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Contrainte sur profils.photo_path (membre A, sur son propre profil)
-- ---------------------------------------------------------------------------
do $$
declare
  v_a text := '00000000-0000-0000-0000-0000000000f1';
  v_b text := '00000000-0000-0000-0000-0000000000f2';
begin
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/1700000000.jpg', v_a),
    'aucune', '2a chemin jpg dans son dossier accepte');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/photo_2-b.png', v_a),
    'aucune', '2b chemin png accepte');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/1.webp', v_a),
    'aucune', '2c chemin webp accepte');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_b || '/1.jpg', v_a),
    '23514', '2d chemin du dossier d''un autre refuse');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/1.gif', v_a),
    '23514', '2e extension gif refusee');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/sous/1.jpg', v_a),
    '23514', '2f sous-dossier refuse');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/../' || v_b || '/1.jpg', v_a),
    '23514', '2g chemin avec .. refuse');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', v_a || '/photo.v2.jpg', v_a),
    '23514', '2h nom avec point supplementaire refuse');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = %L where id = %L', '', v_a),
    '23514', '2i chaine vide refusee (retirer la photo = null)');
  perform pg_temp.essayer(v_a::uuid,
    format('update public.profils set photo_path = null where id = %L', v_a),
    'aucune', '2j retrait de la photo (null) accepte');
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Policies de stockage (membre A)
-- ---------------------------------------------------------------------------
do $$
declare
  v_a text := '00000000-0000-0000-0000-0000000000f1';
  v_b text := '00000000-0000-0000-0000-0000000000f2';
begin
  perform pg_temp.essayer(v_a::uuid,
    format('insert into storage.objects (bucket_id, name) values (%L, %L)', 'photos', v_a || '/1.jpg'),
    'aucune', '3a depot dans son dossier du bucket photos accepte');
  perform pg_temp.essayer(v_a::uuid,
    format('insert into storage.objects (bucket_id, name) values (%L, %L)', 'photos', v_b || '/1.jpg'),
    '42501', '3b depot dans le dossier d''un autre refuse');
  perform pg_temp.essayer(v_a::uuid,
    format('insert into storage.objects (bucket_id, name) values (%L, %L)', 'actualites', v_a || '/1.jpg'),
    '42501', '3c depot dans un autre bucket refuse');
  perform pg_temp.verifier(
    pg_temp.compter(v_a::uuid,
      format('select count(*) from storage.objects where bucket_id = %L and name = %L', 'photos', v_a || '/1.jpg')) = 1,
    '3d le membre voit son propre fichier');
  perform pg_temp.verifier(
    pg_temp.compter(v_a::uuid,
      format('select count(*) from storage.objects where bucket_id = %L and name = %L', 'photos', v_b || '/2.jpg')) = 0,
    '3e le membre ne voit pas le fichier d''un autre');
end;
$$;

rollback;
