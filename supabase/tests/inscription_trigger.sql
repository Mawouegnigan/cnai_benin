-- Test de la migration 16 : creation automatique du profil a l'inscription.
-- Tout est annule a la fin (ROLLBACK).
begin;

create function pg_temp.verifie(nom text, cond boolean)
returns void language plpgsql as $$
begin
  if cond is true then
    raise notice 'OK %', nom;
  else
    raise exception 'ECHEC %', nom;
  end if;
end $$;

create function pg_temp.exige_erreur(nom text, q text, attendu text)
returns void language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlstate = attendu then
      raise notice 'OK %', nom;
      return;
    end if;
    raise exception 'ECHEC % (sqlstate=% msg=%)', nom, sqlstate, sqlerrm;
  end;
  raise exception 'ECHEC % (aucune erreur)', nom;
end $$;

-- ===== 1 : CREATION DU PROFIL =====
do $$
declare
  d_atl smallint; c_atl smallint;
  u1 constant uuid := '00000000-0000-0000-0000-0000000000a1';
  u2 constant uuid := '00000000-0000-0000-0000-0000000000b1';
  u3 constant uuid := '00000000-0000-0000-0000-0000000000c1';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;

  -- Inscription avec metadonnees.
  -- (insertion executee par le proprietaire de la base)
  insert into auth.users (id, aud, role, email, raw_user_meta_data) values
    (u1, 'authenticated', 'authenticated', 'insc1@test.local',
     jsonb_build_object('inscription', 'true', 'nom', 'Test', 'prenom', 'Un',
       'telephone', '0100000011', 'profession', 'AME Primaire',
       'etablissement', 'EPP Test', 'departement_id', d_atl, 'commune_id', c_atl,
       'statuts_version', '2025-05-24', 'reglement_version', '2025-05-24'));
  -- (fin de l'insertion)

  perform pg_temp.verifie('1a profil cree avec les champs d''identite',
    coalesce((select email = 'insc1@test.local' and nom = 'Test' and prenom = 'Un'
      and telephone = '0100000011' and departement_id = d_atl and commune_id = c_atl
      from public.profils where id = u1), false));
  perform pg_temp.verifie('1b profil en attente, role membre, sans matricule',
    coalesce((select statut = 'en_attente' and role = 'membre' and matricule is null
      from public.profils where id = u1), false));

  insert into auth.users (id, aud, role, email) values
    (u2, 'authenticated', 'authenticated', 'insc2@test.local');
  perform pg_temp.verifie('1c sans marqueur : aucun profil cree',
    not exists (select 1 from public.profils where id = u2));

  insert into auth.users (id, aud, role, email, raw_user_meta_data) values
    (u3, 'authenticated', 'authenticated', 'insc3@test.local',
     jsonb_build_object('inscription', 'true', 'nom', 'Test', 'prenom', 'Trois',
       'telephone', '0100000012', 'profession', 'AME Primaire',
       'etablissement', 'EPP Test', 'departement_id', d_atl, 'commune_id', c_atl,
       'statut', 'valide', 'role', 'admin_national',
       'matricule', 'CNAI-ATL-9999', 'perimetre_departement_id', d_atl,
       'statuts_version', '2025-05-24', 'reglement_version', '2025-05-24'));
  perform pg_temp.verifie('1d statut, role, matricule et perimetre des metadonnees ignores',
    coalesce((select statut = 'en_attente' and role = 'membre' and matricule is null
      and perimetre_departement_id is null
      from public.profils where id = u3), false));
end $$;

-- ===== 2 : REFUS ET ANNULATION DU COMPTE =====
do $$
declare
  d_atl smallint; c_atl smallint; d_zou smallint; c_zou smallint;
  u4 constant uuid := '00000000-0000-0000-0000-0000000000d1';
  u5 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  u6 constant uuid := '00000000-0000-0000-0000-0000000000f1';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;

  perform pg_temp.exige_erreur('2a telephone invalide refuse',
    format($q$insert into auth.users (id, aud, role, email, raw_user_meta_data) values
      (%L, 'authenticated', 'authenticated', 'insc4@test.local',
       jsonb_build_object('inscription', 'true', 'nom', 'Test', 'prenom', 'Quatre',
         'telephone', '12', 'profession', 'AME Primaire', 'etablissement', 'EPP',
         'departement_id', %s, 'commune_id', %s,
         'statuts_version', '2025-05-24', 'reglement_version', '2025-05-24'))$q$, u4, d_atl, c_atl),
    '23514');
  perform pg_temp.verifie('2b aucun compte laisse apres un refus',
    not exists (select 1 from auth.users where id = u4));

  perform pg_temp.exige_erreur('2c commune hors du departement refusee',
    format($q$insert into auth.users (id, aud, role, email, raw_user_meta_data) values
      (%L, 'authenticated', 'authenticated', 'insc5@test.local',
       jsonb_build_object('inscription', 'true', 'nom', 'Test', 'prenom', 'Cinq',
         'telephone', '0100000013', 'profession', 'AME Primaire', 'etablissement', 'EPP',
         'departement_id', %s, 'commune_id', %s,
         'statuts_version', '2025-05-24', 'reglement_version', '2025-05-24'))$q$, u5, d_atl, c_zou),
    '23503');

  perform pg_temp.exige_erreur('2d telephone deja utilise refuse',
    format($q$insert into auth.users (id, aud, role, email, raw_user_meta_data) values
      (%L, 'authenticated', 'authenticated', 'insc6@test.local',
       jsonb_build_object('inscription', 'true', 'nom', 'Test', 'prenom', 'Six',
         'telephone', '0100000011', 'profession', 'AME Primaire', 'etablissement', 'EPP',
         'departement_id', %s, 'commune_id', %s,
         'statuts_version', '2025-05-24', 'reglement_version', '2025-05-24'))$q$, u6, d_atl, c_atl),
    '23505');
end $$;

-- ===== 3 : STRUCTURE =====
do $$
begin
  perform pg_temp.verifie('3a trigger present sur auth.users',
    (select count(*) from pg_trigger
     where tgrelid = 'auth.users'::regclass
       and tgname = 'auth_users_creer_profil' and not tgisinternal) = 1);
  perform pg_temp.verifie('3b fonction SECURITY DEFINER fermee a anon et authenticated',
    (select prosecdef from pg_proc where oid = 'public.creer_profil_inscription()'::regprocedure)
    and not has_function_privilege('anon', 'public.creer_profil_inscription()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.creer_profil_inscription()', 'EXECUTE'));
  perform pg_temp.verifie('3c fonction avec search_path fixe',
    coalesce((select proconfig @> array['search_path=""']
      from pg_proc where oid = 'public.creer_profil_inscription()'::regprocedure), false));
end $$;

rollback;