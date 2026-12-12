-- Test du lot 3 RLS : profils et mandats_bureau.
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
-- C = membre en attente, D = membre valide, E = President ZOU suspendu,
-- F = utilisateur sans profil, G = membre valide ZOU sans mandat.
do $$
declare
  d_atl smallint; c_atl smallint; d_zou smallint; c_zou smallint; p_pres smallint;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  uc constant uuid := '00000000-0000-0000-0000-0000000000c1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  ue constant uuid := '00000000-0000-0000-0000-0000000000e1';
  uf constant uuid := '00000000-0000-0000-0000-0000000000f1';
  ug constant uuid := '00000000-0000-0000-0000-0000000000a7';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (ua, 'authenticated', 'authenticated', 'a@test.local'),
    (ub, 'authenticated', 'authenticated', 'b@test.local'),
    (uc, 'authenticated', 'authenticated', 'c@test.local'),
    (ud, 'authenticated', 'authenticated', 'd@test.local'),
    (ue, 'authenticated', 'authenticated', 'e@test.local'),
    (uf, 'authenticated', 'authenticated', 'f@test.local'),
    (ug, 'authenticated', 'authenticated', 'g@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (ua, 'Test', 'A', 'a@test.local', '0100000001', d_atl, c_atl),
    (ub, 'Test', 'B', 'b@test.local', '0100000002', d_atl, c_atl),
    (uc, 'Test', 'C', 'c@test.local', '0100000003', d_atl, c_atl),
    (ud, 'Test', 'D', 'd@test.local', '0100000004', d_atl, c_atl),
    (ue, 'Test', 'E', 'e@test.local', '0100000005', d_zou, c_zou),
    (ug, 'Test', 'G', 'g@test.local', '0100000007', d_zou, c_zou);

  update public.profils set statut = 'valide' where id in (ua, ub, ud, ue, ug);

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    (ua, p_pres, 'national', null, current_date),
    (ub, p_pres, 'departemental', d_atl, current_date),
    (ue, p_pres, 'departemental', d_zou, current_date);

  update public.profils set statut = 'suspendu' where id = ue;
end $$;

-- Paiement d'inscription confirme pour C : depuis la migration 21,
-- une validation par l'API exige un paiement d'inscription confirme (test 3f).
insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
select 'inscription',
       (select (p.valeur #>> '{}')::integer from public.parametres p where p.cle = 'montant_inscription_fcfa'),
       '00000000-0000-0000-0000-0000000000c1'::uuid, 'SIM-TEST-C1';

update public.paiements set statut = 'confirme'
 where reference_fedapay = 'SIM-TEST-C1';

-- ===== 1 : LECTURE DES PROFILS =====
do $$
declare
  r record;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  uc constant uuid := '00000000-0000-0000-0000-0000000000c1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  ue constant uuid := '00000000-0000-0000-0000-0000000000e1';
begin
  select * into r from pg_temp.essai(null, 'anon', $q$select id from public.profils$q$);
  perform pg_temp.verifie('1a anon : profils ferme', r.etat = '42501');
  perform pg_temp.verifie('1b membre valide ne voit que son profil',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.profils$q$) = 1);
  select * into r from pg_temp.essai(ud, 'authenticated', $q$select notes_admin from public.profils$q$);
  perform pg_temp.verifie('1c membre ne lit pas notes_admin', r.etat = '42501');
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$select id, nom, prenom, statut, matricule, motif_rejet from public.profils$q$);
  perform pg_temp.verifie('1d membre lit les colonnes autorisees', r.etat = 'OK');
  perform pg_temp.verifie('1e admin national voit les 6 profils',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.profils$q$) = 6);
  perform pg_temp.verifie('1f admin ATL voit les 4 profils de son departement',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.profils$q$) = 4);
  perform pg_temp.verifie('1g president suspendu ne voit que son profil',
    pg_temp.compte(ue, 'authenticated', $q$select count(*) from public.profils$q$) = 1);
  perform pg_temp.verifie('1h membre en attente ne voit que son profil',
    pg_temp.compte(uc, 'authenticated', $q$select count(*) from public.profils$q$) = 1);
end $$;

-- ===== 2 : CREATION DES PROFILS =====
do $$
declare
  r record;
  d_atl smallint; c_atl smallint;
  uf constant uuid := '00000000-0000-0000-0000-0000000000f1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;

  select * into r from pg_temp.essai(null, 'anon', format(
    $q$insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
       values (%L, 'Test', 'F', 'f@test.local', '0100000006', %s, %s)$q$, uf, d_atl, c_atl));
  perform pg_temp.verifie('2a anon ne peut pas creer de profil', r.etat = '42501');

  select * into r from pg_temp.essai(uf, 'authenticated', format(
    $q$insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
       values (%L, 'Test', 'F', 'f@test.local', '0100000006', %s, %s)$q$, uf, d_atl, c_atl));
  perform pg_temp.verifie('2b utilisateur cree son profil (etat=' || r.etat || ' n=' || r.n || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);

  select * into r from pg_temp.essai(ud, 'authenticated', format(
    $q$insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
       values (%L, 'Pirate', 'X', 'x@test.local', '0100000008', %s, %s)$q$, uf, d_atl, c_atl));
  perform pg_temp.verifie('2c usurpation d''identifiant refusee (etat=' || r.etat || ')', r.etat <> 'OK');

  select * into r from pg_temp.essai(uf, 'authenticated', format(
    $q$insert into public.profils (id, nom, prenom, email, telephone, role)
       values (%L, 'Test', 'F', 'f2@test.local', '0100000009', 'admin_national')$q$, uf));
  perform pg_temp.verifie('2d role non insertable', r.etat = '42501');

  select * into r from pg_temp.essai(uf, 'authenticated', format(
    $q$insert into public.profils (id, nom, prenom, email, telephone, statut)
       values (%L, 'Test', 'F', 'f2@test.local', '0100000009', 'valide')$q$, uf));
  perform pg_temp.verifie('2e statut non insertable', r.etat = '42501');

  perform pg_temp.verifie('2f profil cree en attente avec role membre',
    coalesce((select statut = 'en_attente' and role = 'membre' from public.profils where id = uf), false));
end $$;

-- ===== 3 : MODIFICATION DES PROFILS =====
do $$
declare
  r record;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  uc constant uuid := '00000000-0000-0000-0000-0000000000c1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  ue constant uuid := '00000000-0000-0000-0000-0000000000e1';
begin
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$update public.profils set prenom = 'D2' where id = %L$q$, ud));
  perform pg_temp.verifie('3a membre modifie son prenom (etat=' || r.etat || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$update public.profils set role = 'admin_national' where id = %L$q$, ud));
  perform pg_temp.verifie('3b membre ne modifie pas son role', r.etat = '42501');
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$update public.profils set statut = 'suspendu' where id = %L$q$, ud));
  perform pg_temp.verifie('3c membre ne modifie pas son statut (etat=' || r.etat || ')', r.etat <> 'OK');
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$update public.profils set prenom = 'X' where id = %L$q$, uc));
  perform pg_temp.verifie('3d membre ne modifie aucun autre profil', r.etat = 'OK' and r.n = 0);
  select * into r from pg_temp.essai(ud, 'authenticated',
    format($q$update public.profils set notes_admin = 'x' where id = %L$q$, ud));
  perform pg_temp.verifie('3e membre ne modifie pas notes_admin (etat=' || r.etat || ')', r.etat <> 'OK');

  select * into r from pg_temp.essai(ub, 'authenticated',
    format($q$update public.profils set statut = 'valide' where id = %L$q$, uc));
  perform pg_temp.verifie('3f admin ATL ne valide plus une inscription (etat=' || r.etat || ')', r.etat = '42501');
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$update public.profils set statut = 'valide' where id = %L$q$, uc));
  perform pg_temp.verifie('3f2 admin national valide un membre (etat=' || r.etat || ' n=' || r.n || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);
  perform pg_temp.verifie('3g membre valide avec matricule',
    coalesce((select statut = 'valide' and matricule is not null from public.profils where id = uc), false));
  select * into r from pg_temp.essai(ub, 'authenticated',
    format($q$update public.profils set statut = 'valide' where id = %L$q$, ue));
  perform pg_temp.verifie('3h admin ATL ne touche pas un profil ZOU', r.etat = 'OK' and r.n = 0);
  perform pg_temp.verifie('3i profil ZOU reste suspendu',
    coalesce((select statut = 'suspendu' from public.profils where id = ue), false));
  select * into r from pg_temp.essai(ub, 'authenticated',
    format($q$update public.profils set statut = 'suspendu' where id = %L$q$, ub));
  perform pg_temp.verifie('3j admin ne change pas son propre statut (etat=' || r.etat || ')', r.etat <> 'OK');

  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$update public.profils set statut = 'valide' where id = %L$q$, ue));
  perform pg_temp.verifie('3k admin national reactive un president suspendu (etat=' || r.etat || ' n=' || r.n || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);
  perform pg_temp.verifie('3l profil ZOU valide',
    coalesce((select statut = 'valide' from public.profils where id = ue), false));
  select * into r from pg_temp.essai(ua, 'authenticated',
    format($q$update public.profils set role = 'membre' where id = %L$q$, ud));
  perform pg_temp.verifie('3m admin national ne modifie pas un role a la main', r.etat = '42501');
  select * into r from pg_temp.essai(null, 'anon',
    format($q$update public.profils set prenom = 'x' where id = %L$q$, ud));
  perform pg_temp.verifie('3n anon ne modifie rien', r.etat = '42501');
end $$;

-- ===== 4 : MANDATS =====
do $$
declare
  r record;
  d_atl smallint; d_zou smallint; p_pres smallint; p_vp smallint; p_sg smallint;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  uc constant uuid := '00000000-0000-0000-0000-0000000000c1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  ug constant uuid := '00000000-0000-0000-0000-0000000000a7';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into d_zou from public.departements where code = 'ZOU';
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;
  select id into p_vp from public.postes where not confere_pouvoir order by ordre, id limit 1;
  select id into p_sg from public.postes where not confere_pouvoir order by ordre, id offset 1 limit 1;

  select * into r from pg_temp.essai(null, 'anon', $q$select id from public.mandats_bureau$q$);
  perform pg_temp.verifie('4a anon : mandats fermes', r.etat = '42501');
  perform pg_temp.verifie('4b membre sans mandat en voit 0',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.mandats_bureau$q$) = 0);
  perform pg_temp.verifie('4c admin ATL voit les mandats de son departement',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.mandats_bureau$q$) = 1);
  perform pg_temp.verifie('4d admin national voit les 3 mandats',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.mandats_bureau$q$) = 3);

  select * into r from pg_temp.essai(ud, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'departemental', %s, current_date, %L)$q$, ud, p_vp, d_atl, ud));
  perform pg_temp.verifie('4e membre ne se nomme pas (etat=' || r.etat || ')', r.etat = '42501');

  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'departemental', %s, current_date, %L)$q$, ud, p_vp, d_atl, ub));
  perform pg_temp.verifie('4f admin ATL nomme un membre de son bureau (etat=' || r.etat || ' n=' || r.n || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);
  perform pg_temp.verifie('4g membre voit son propre mandat',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.mandats_bureau$q$) = 1);

  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'departemental', %s, current_date, %L)$q$, ug, p_vp, d_zou, ub));
  perform pg_temp.verifie('4h admin ATL ne nomme pas dans ZOU (etat=' || r.etat || ' ' || coalesce(r.msg, '') || ')', r.etat = '42501');
  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'departemental', %s, current_date, %L)$q$, uc, p_sg, d_atl, ua));
  perform pg_temp.verifie('4i cree_par usurpe refuse (etat=' || r.etat || ' ' || coalesce(r.msg, '') || ')', r.etat = '42501');
  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'departemental', %s, current_date, %L)$q$, uc, p_pres, d_atl, ub));
  perform pg_temp.verifie('4j admin ATL ne nomme pas un President (etat=' || r.etat || ')', r.etat <> 'OK');
  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'national', null, current_date, %L)$q$, ud, p_vp, ub));
  perform pg_temp.verifie('4k admin ATL ne nomme pas au niveau national (etat=' || r.etat || ')', r.etat <> 'OK');
  select * into r from pg_temp.essai(ua, 'authenticated', format(
    $q$insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut, cree_par)
       values (%L, %s, 'departemental', %s, current_date, %L)$q$, ug, p_vp, d_zou, ua));
  perform pg_temp.verifie('4l admin national nomme dans ZOU (etat=' || r.etat || ' n=' || r.n || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);

  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$update public.mandats_bureau set date_fin = current_date where profil_id = %L and niveau = 'departemental'$q$, ud));
  perform pg_temp.verifie('4m admin ATL termine un mandat de son bureau (etat=' || r.etat || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);
  select * into r from pg_temp.essai(ub, 'authenticated', format(
    $q$update public.mandats_bureau set date_fin = current_date where profil_id = %L and niveau = 'departemental'$q$, ub));
  perform pg_temp.verifie('4n admin ATL ne touche pas son mandat de President', r.etat = 'OK' and r.n = 0);
  perform pg_temp.verifie('4o mandat de President ATL toujours en cours',
    coalesce((select date_fin is null from public.mandats_bureau where profil_id = ub and niveau = 'departemental'), false));
  select * into r from pg_temp.essai(ua, 'authenticated', format(
    $q$update public.mandats_bureau set date_fin = current_date where profil_id = %L$q$, ug));
  perform pg_temp.verifie('4p admin national termine un mandat (etat=' || r.etat || ' ' || coalesce(r.msg, '') || ')',
    r.etat = 'OK' and r.n = 1);

  select * into r from pg_temp.essai(ud, 'authenticated', format(
    $q$delete from public.mandats_bureau where profil_id = %L$q$, ud));
  perform pg_temp.verifie('4q membre ne supprime pas de mandat', r.etat = '42501');
  select * into r from pg_temp.essai(ua, 'authenticated', format(
    $q$delete from public.mandats_bureau where profil_id = %L$q$, ug));
  perform pg_temp.verifie('4r admin national ne supprime pas de mandat', r.etat = '42501');
end $$;

-- ===== 5 : STRUCTURE =====
do $$
begin
  perform pg_temp.verifie('5a huit policies sur profils et mandats_bureau',
    (select count(*) from pg_policies
     where schemaname = 'public' and tablename in ('profils', 'mandats_bureau')) = 8);
  perform pg_temp.verifie('5b droits : notes_admin, anon et suppression de mandat fermes',
    not has_column_privilege('authenticated', 'public.profils', 'notes_admin', 'SELECT')
    and not has_table_privilege('anon', 'public.profils', 'SELECT')
    and not has_table_privilege('authenticated', 'public.mandats_bureau', 'DELETE'));
end $$;

rollback;