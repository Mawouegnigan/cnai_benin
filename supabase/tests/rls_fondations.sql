-- Test du lot 1 RLS : fonctions d'aide est_admin_national,
-- perimetre_admin_departement, est_membre_valide.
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

-- Interroge les 3 fonctions en tant que "authenticated" connecte comme uid
-- (uid null = aucun utilisateur connecte), puis revient au role de depart.
create function pg_temp.sonde(uid uuid, out a boolean, out p smallint, out m boolean)
language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when uid is null then ''
         else json_build_object('sub', uid, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), true);
  set local role authenticated;
  a := public.est_admin_national();
  p := public.perimetre_admin_departement();
  m := public.est_membre_valide();
  reset role;
end $$;

-- Jeu de donnees
-- A = President national valide ; B = President departemental ATL valide
-- C = membre en attente ; D = membre valide simple
-- E = President departemental ZOU puis suspendu
do $$
declare
  d_atl smallint; c_atl smallint; d_zou smallint; c_zou smallint; p_pres smallint;
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    ('00000000-0000-0000-0000-0000000000a1', 'authenticated', 'authenticated', 'a@test.local'),
    ('00000000-0000-0000-0000-0000000000b1', 'authenticated', 'authenticated', 'b@test.local'),
    ('00000000-0000-0000-0000-0000000000c1', 'authenticated', 'authenticated', 'c@test.local'),
    ('00000000-0000-0000-0000-0000000000d1', 'authenticated', 'authenticated', 'd@test.local'),
    ('00000000-0000-0000-0000-0000000000e1', 'authenticated', 'authenticated', 'e@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    ('00000000-0000-0000-0000-0000000000a1', 'Test', 'A', 'a@test.local', '0100000001', d_atl, c_atl),
    ('00000000-0000-0000-0000-0000000000b1', 'Test', 'B', 'b@test.local', '0100000002', d_atl, c_atl),
    ('00000000-0000-0000-0000-0000000000c1', 'Test', 'C', 'c@test.local', '0100000003', d_atl, c_atl),
    ('00000000-0000-0000-0000-0000000000d1', 'Test', 'D', 'd@test.local', '0100000004', d_atl, c_atl),
    ('00000000-0000-0000-0000-0000000000e1', 'Test', 'E', 'e@test.local', '0100000005', d_zou, c_zou);

  update public.profils set statut = 'valide'
   where id in ('00000000-0000-0000-0000-0000000000a1',
                '00000000-0000-0000-0000-0000000000b1',
                '00000000-0000-0000-0000-0000000000d1',
                '00000000-0000-0000-0000-0000000000e1');

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    ('00000000-0000-0000-0000-0000000000a1', p_pres, 'national', null, current_date),
    ('00000000-0000-0000-0000-0000000000b1', p_pres, 'departemental', d_atl, current_date),
    ('00000000-0000-0000-0000-0000000000e1', p_pres, 'departemental', d_zou, current_date);

  update public.profils set statut = 'suspendu'
   where id = '00000000-0000-0000-0000-0000000000e1';
end $$;

-- 1 a 6 : resultats selon l'utilisateur connecte
do $$
declare
  r record;
  d_atl smallint;
begin
  select id into d_atl from public.departements where code = 'ATL';

  select * into r from pg_temp.sonde(null);
  perform pg_temp.verifie('1a sans utilisateur : pas admin national', r.a is false);
  perform pg_temp.verifie('1b sans utilisateur : pas de perimetre', r.p is null);
  perform pg_temp.verifie('1c sans utilisateur : pas membre valide', r.m is false);

  select * into r from pg_temp.sonde('00000000-0000-0000-0000-0000000000c1');
  perform pg_temp.verifie('2a membre en attente : pas admin national', r.a is false);
  perform pg_temp.verifie('2b membre en attente : pas de perimetre', r.p is null);
  perform pg_temp.verifie('2c membre en attente : pas membre valide', r.m is false);

  select * into r from pg_temp.sonde('00000000-0000-0000-0000-0000000000d1');
  perform pg_temp.verifie('3a membre valide : pas admin national', r.a is false);
  perform pg_temp.verifie('3b membre valide : pas de perimetre', r.p is null);
  perform pg_temp.verifie('3c membre valide : membre valide', r.m is true);

  select * into r from pg_temp.sonde('00000000-0000-0000-0000-0000000000a1');
  perform pg_temp.verifie('4a admin national : admin national', r.a is true);
  perform pg_temp.verifie('4b admin national : pas de perimetre', r.p is null);
  perform pg_temp.verifie('4c admin national : membre valide', r.m is true);

  select * into r from pg_temp.sonde('00000000-0000-0000-0000-0000000000b1');
  perform pg_temp.verifie('5a admin departement : pas admin national', r.a is false);
  perform pg_temp.verifie('5b admin departement : perimetre = ATL', r.p = d_atl);
  perform pg_temp.verifie('5c admin departement : membre valide', r.m is true);

  select * into r from pg_temp.sonde('00000000-0000-0000-0000-0000000000e1');
  perform pg_temp.verifie('6a admin suspendu : pas admin national', r.a is false);
  perform pg_temp.verifie('6b admin suspendu : pas de perimetre', r.p is null);
  perform pg_temp.verifie('6c admin suspendu : pas membre valide', r.m is false);
end $$;

-- 7 : anon ne peut executer aucune des 3 fonctions (42501)
do $$
declare v text;
begin
  set local role anon;
  begin
    perform public.est_admin_national();
    v := 'aucune erreur';
  exception when others then
    v := sqlstate;
  end;
  reset role;
  perform pg_temp.verifie('7a anon : est_admin_national refuse', v = '42501');

  set local role anon;
  begin
    perform public.perimetre_admin_departement();
    v := 'aucune erreur';
  exception when others then
    v := sqlstate;
  end;
  reset role;
  perform pg_temp.verifie('7b anon : perimetre_admin_departement refuse', v = '42501');

  set local role anon;
  begin
    perform public.est_membre_valide();
    v := 'aucune erreur';
  exception when others then
    v := sqlstate;
  end;
  reset role;
  perform pg_temp.verifie('7c anon : est_membre_valide refuse', v = '42501');
end $$;

-- 8 : les 3 fonctions sont SECURITY DEFINER avec un search_path fixe
do $$
begin
  perform pg_temp.verifie('8a trois fonctions SECURITY DEFINER',
    (select count(*) from pg_proc
      where pronamespace = 'public'::regnamespace
        and proname in ('est_admin_national', 'perimetre_admin_departement', 'est_membre_valide')
        and prosecdef) = 3);
  perform pg_temp.verifie('8b trois fonctions avec search_path fixe',
    (select count(*) from pg_proc p
      where p.pronamespace = 'public'::regnamespace
        and p.proname in ('est_admin_national', 'perimetre_admin_departement', 'est_membre_valide')
        and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')) = 3);
end $$;

rollback;