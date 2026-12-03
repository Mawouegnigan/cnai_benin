-- Test du lot 2 RLS : contenu public (annonces, actualites).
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

-- Execute une commande (insert/update/delete/select) avec un role et un
-- utilisateur donnes. Renvoie le code d'etat (OK ou sqlstate) et le nombre de lignes.
create function pg_temp.essai(uid uuid, r text, q text, out etat text, out n bigint, out msg text)
language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when uid is null then ''
         else json_build_object('sub', uid, 'role', r)::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), true);
  execute format('set local role %I', r);
  begin
    execute q;
    get diagnostics n = row_count;
    etat := 'OK';
  exception when others then
    etat := sqlstate;
    msg := sqlerrm;
    n := -1;
  end;
  reset role;
end $$;

-- Execute une requete "select count(*)" avec un role et un utilisateur donnes.
create function pg_temp.compte(uid uuid, r text, q text)
returns bigint language plpgsql as $$
declare v bigint;
begin
  perform set_config('request.jwt.claims',
    case when uid is null then ''
         else json_build_object('sub', uid, 'role', r)::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), true);
  execute format('set local role %I', r);
  begin
    execute q into v;
  exception when others then
    v := -1;
  end;
  reset role;
  return v;
end $$;

-- Jeu de donnees : A = President national valide, B = President ATL valide,
-- D = membre valide simple. Contenu : 1 annonce active + 1 inactive,
-- 1 actualite publiee + 1 brouillon.
do $$
declare
  d_atl smallint; c_atl smallint; p_pres smallint;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (ua, 'authenticated', 'authenticated', 'a@test.local'),
    (ub, 'authenticated', 'authenticated', 'b@test.local'),
    (ud, 'authenticated', 'authenticated', 'd@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (ua, 'Test', 'A', 'a@test.local', '0100000001', d_atl, c_atl),
    (ub, 'Test', 'B', 'b@test.local', '0100000002', d_atl, c_atl),
    (ud, 'Test', 'D', 'd@test.local', '0100000004', d_atl, c_atl);

  update public.profils set statut = 'valide' where id in (ua, ub, ud);

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    (ua, p_pres, 'national', null, current_date),
    (ub, p_pres, 'departemental', d_atl, current_date);

  insert into public.annonces (texte, ordre, active, auteur_id) values
    ('RLSTEST active', 1, true, ua),
    ('RLSTEST inactive', 2, false, ua);

  insert into public.actualites (rubrique, type_media, titre, contenu, publiee, auteur_id) values
    ('actualite', 'texte', 'RLSTEST publiee', 'Contenu publie', true, ua),
    ('actualite', 'texte', 'RLSTEST brouillon', 'Contenu brouillon', false, ua);
end $$;

-- ===== ANNONCES =====
do $$
declare
  r record;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  -- 1 : anon
  perform pg_temp.verifie('1a anon voit annonce active',
    pg_temp.compte(null, 'anon', $q$select count(*) from public.annonces where texte = 'RLSTEST active'$q$) = 1);
  perform pg_temp.verifie('1b anon ne voit pas annonce inactive',
    pg_temp.compte(null, 'anon', $q$select count(*) from public.annonces where texte = 'RLSTEST inactive'$q$) = 0);
  select * into r from pg_temp.essai(null, 'anon', $q$select auteur_id from public.annonces$q$);
  perform pg_temp.verifie('1c anon ne lit pas auteur_id', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    $q$select id, texte, lien, ordre, active, created_at, updated_at from public.annonces$q$);
  perform pg_temp.verifie('1d anon lit les colonnes publiques', r.etat = 'OK');
  select * into r from pg_temp.essai(null, 'anon',
    $q$insert into public.annonces (texte, auteur_id) values ('RLSTEST x', null)$q$);
  perform pg_temp.verifie('1e anon ne peut pas inserer', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    $q$update public.annonces set texte = 'RLSTEST x' where texte = 'RLSTEST active'$q$);
  perform pg_temp.verifie('1f anon ne peut pas modifier', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    $q$delete from public.annonces where texte = 'RLSTEST active'$q$);
  perform pg_temp.verifie('1g anon ne peut pas supprimer', r.etat = '42501');

  -- 2 : membre valide
  perform pg_temp.verifie('2a membre voit annonce active',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.annonces where texte = 'RLSTEST active'$q$) = 1);
  perform pg_temp.verifie('2b membre ne voit pas annonce inactive',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.annonces where texte = 'RLSTEST inactive'$q$) = 0);
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$insert into public.annonces (texte, auteur_id) values ('RLSTEST membre', %L)$q$, ud));
  perform pg_temp.verifie('2c membre ne peut pas inserer', r.etat = '42501');
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$update public.annonces set texte = 'RLSTEST pirate' where texte = 'RLSTEST active'$q$);
  perform pg_temp.verifie('2d membre ne modifie aucune ligne', r.etat = 'OK' and r.n = 0);
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$delete from public.annonces where texte = 'RLSTEST active'$q$);
  perform pg_temp.verifie('2e membre ne supprime aucune ligne', r.etat = 'OK' and r.n = 0);
  select * into r from pg_temp.essai(ud, 'authenticated', $q$select auteur_id from public.annonces$q$);
  perform pg_temp.verifie('2f membre connecte lit auteur_id', r.etat = 'OK');
  perform pg_temp.verifie('2g annonce active intacte',
    (select count(*) from public.annonces where texte = 'RLSTEST active') = 1);

  -- 3 : admin de departement
  perform pg_temp.verifie('3a admin departement ne voit pas annonce inactive',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.annonces where texte = 'RLSTEST inactive'$q$) = 0);
  select * into r from pg_temp.essai(ub, 'authenticated',
    format($q$insert into public.annonces (texte, auteur_id) values ('RLSTEST dept', %L)$q$, ub));
  perform pg_temp.verifie('3b admin departement ne peut pas inserer', r.etat = '42501');

  -- 4 : admin national
  perform pg_temp.verifie('4a admin national voit tout',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.annonces where texte like 'RLSTEST%'$q$) = 2);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$insert into public.annonces (texte, auteur_id) values ('RLSTEST creee', %L)$q$, ua));
  perform pg_temp.verifie('4b admin national insere avec son auteur_id (etat=' || r.etat || ' n=' || r.n || ' ' || coalesce(r.msg, '') || ')', r.etat = 'OK' and r.n = 1);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$insert into public.annonces (texte, auteur_id) values ('RLSTEST usurpee', %L)$q$, ud));
  perform pg_temp.verifie('4c admin national ne peut pas usurper un auteur', r.etat = '42501');
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$update public.annonces set texte = 'RLSTEST inactive modifiee' where texte = 'RLSTEST inactive'$q$);
  perform pg_temp.verifie('4d admin national modifie une annonce', r.etat = 'OK' and r.n = 1);
  perform pg_temp.verifie('4e modification enregistree',
    (select count(*) from public.annonces where texte = 'RLSTEST inactive modifiee') = 1);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$update public.annonces set auteur_id = %L where texte = 'RLSTEST active'$q$, ud));
  perform pg_temp.verifie('4f garde : auteur_id immuable', r.etat = 'P0001');
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$delete from public.annonces where texte = 'RLSTEST creee'$q$);
  perform pg_temp.verifie('4g admin national supprime une annonce', r.etat = 'OK' and r.n = 1);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$insert into public.annonces (texte, lien, auteur_id) values ('RLSTEST lien', 'javascript:alert(1)', %L)$q$, ua));
  perform pg_temp.verifie('4h contrainte : lien javascript refuse', r.etat = '23514');
end $$;

-- ===== ACTUALITES =====
do $$
declare
  r record;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  -- 5 : anon
  perform pg_temp.verifie('5a anon voit actualite publiee',
    pg_temp.compte(null, 'anon', $q$select count(*) from public.actualites where titre = 'RLSTEST publiee'$q$) = 1);
  perform pg_temp.verifie('5b anon ne voit pas le brouillon',
    pg_temp.compte(null, 'anon', $q$select count(*) from public.actualites where titre = 'RLSTEST brouillon'$q$) = 0);
  select * into r from pg_temp.essai(null, 'anon', $q$select auteur_id from public.actualites$q$);
  perform pg_temp.verifie('5c anon ne lit pas auteur_id', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    $q$select id, rubrique, type_media, titre, contenu, fichier_path, video_url, publiee, publiee_le, created_at, updated_at from public.actualites$q$);
  perform pg_temp.verifie('5d anon lit les colonnes publiques', r.etat = 'OK');
  select * into r from pg_temp.essai(null, 'anon',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu) values ('actualite', 'texte', 'RLSTEST x', 'c')$q$);
  perform pg_temp.verifie('5e anon ne peut pas inserer', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    $q$update public.actualites set titre = 'RLSTEST x' where titre = 'RLSTEST publiee'$q$);
  perform pg_temp.verifie('5f anon ne peut pas modifier', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    $q$delete from public.actualites where titre = 'RLSTEST publiee'$q$);
  perform pg_temp.verifie('5g anon ne peut pas supprimer', r.etat = '42501');

  -- 6 : membre valide
  perform pg_temp.verifie('6a membre voit actualite publiee',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.actualites where titre = 'RLSTEST publiee'$q$) = 1);
  perform pg_temp.verifie('6b membre ne voit pas le brouillon',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.actualites where titre = 'RLSTEST brouillon'$q$) = 0);
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$insert into public.actualites (rubrique, type_media, titre, contenu, auteur_id) values ('actualite', 'texte', 'RLSTEST membre', 'c', %L)$q$, ud));
  perform pg_temp.verifie('6c membre ne peut pas inserer', r.etat = '42501');
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$update public.actualites set titre = 'RLSTEST pirate' where titre = 'RLSTEST publiee'$q$);
  perform pg_temp.verifie('6d membre ne modifie aucune ligne', r.etat = 'OK' and r.n = 0);
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$delete from public.actualites where titre = 'RLSTEST publiee'$q$);
  perform pg_temp.verifie('6e membre ne supprime aucune ligne', r.etat = 'OK' and r.n = 0);
  perform pg_temp.verifie('6f actualite publiee intacte',
    (select count(*) from public.actualites where titre = 'RLSTEST publiee') = 1);

  -- 7 : admin de departement
  perform pg_temp.verifie('7a admin departement ne voit pas le brouillon',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.actualites where titre = 'RLSTEST brouillon'$q$) = 0);
  select * into r from pg_temp.essai(ub, 'authenticated',
    format($q$insert into public.actualites (rubrique, type_media, titre, contenu, auteur_id) values ('actualite', 'texte', 'RLSTEST dept', 'c', %L)$q$, ub));
  perform pg_temp.verifie('7b admin departement ne peut pas inserer', r.etat = '42501');

  -- 8 : admin national
  perform pg_temp.verifie('8a admin national voit tout',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.actualites where titre like 'RLSTEST%'$q$) = 2);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$insert into public.actualites (rubrique, type_media, titre, contenu, publiee, auteur_id) values ('actualite', 'texte', 'RLSTEST creee', 'c', false, %L)$q$, ua));
  perform pg_temp.verifie('8b admin national insere avec son auteur_id', r.etat = 'OK' and r.n = 1);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$insert into public.actualites (rubrique, type_media, titre, contenu, publiee, auteur_id) values ('actualite', 'texte', 'RLSTEST usurpee', 'c', false, %L)$q$, ud));
  perform pg_temp.verifie('8c admin national ne peut pas usurper un auteur', r.etat = '42501');
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$update public.actualites set titre = 'RLSTEST brouillon modifie' where titre = 'RLSTEST brouillon'$q$);
  perform pg_temp.verifie('8d admin national modifie un brouillon', r.etat = 'OK' and r.n = 1);
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$update public.actualites set auteur_id = %L where titre = 'RLSTEST publiee'$q$, ud));
  perform pg_temp.verifie('8e garde : auteur_id immuable', r.etat = 'P0001');
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$update public.actualites set rubrique = 'realisation' where titre = 'RLSTEST publiee'$q$);
  perform pg_temp.verifie('8f garde : rubrique immuable', r.etat = 'P0001');
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$update public.actualites set publiee = true where titre = 'RLSTEST brouillon modifie'$q$);
  perform pg_temp.verifie('8g admin national publie un brouillon', r.etat = 'OK' and r.n = 1);
  perform pg_temp.verifie('8h publiee_le fixe par la base',
    (select publiee_le is not null from public.actualites where titre = 'RLSTEST brouillon modifie'));
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$delete from public.actualites where titre = 'RLSTEST creee'$q$);
  perform pg_temp.verifie('8i admin national supprime une actualite', r.etat = 'OK' and r.n = 1);
end $$;

rollback;